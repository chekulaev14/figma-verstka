// Съёмка пар «эталон Figma | сайт» для vision-сравнения (см. vision-compare.md).
// Использование: node vision-capture.mjs config.json
//   деп-пакеты в папке запуска: npm i playwright sharp && npx playwright install chromium
//   токен: в переменной окружения FIGMA_TOKEN (или FIGMA_ACCESS_TOKEN).
// config.json:
// {
//   "fileKey": "...",
//   "frameId": "2076:5308",                  // фрейм СТРАНИЦЫ нужного брейкпоинта целиком
//   "url": "http://.../", "out": "./pairs",
//   "viewport": { "width": 1440, "height": 900 },  // ширина = ширине фрейма Figma; задаётся ДО загрузки
//   "bodyBg": "#FBF9F3",                      // цвет для флэттинга прозрачных экспортов
//   "sections": [
//     { "name": "hero", "node": "2076:5310", "sel": "section.hero" },
//     // оверлей (гамбургер/попап): узел вне фрейма — экспортируется отдельно; actions перед съёмкой
//     { "name": "menu", "node": "2077:123", "sel": ".menu__body", "actions": [{ "click": ".burger" }, { "wait": 600 }] }
//   ]
// }
// Выход: <out>/<name>-figma.png и <name>-site.png (одинаковый масштаб 1x), capture-notes.json.
// Секции выше 1200px режутся автоматически на фрагменты с перехлёстом 10% (<name>-fragN-*.png),
// целая пара тоже сохраняется (для агента A).
import { chromium } from 'playwright';
import sharp from 'sharp';
import fs from 'fs';
import path from 'path';

const CFG = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const TOKEN = process.env.FIGMA_TOKEN || process.env.FIGMA_ACCESS_TOKEN;
const OUT = path.resolve(CFG.out || './pairs');
fs.mkdirSync(OUT, { recursive: true });
const log = (...a) => console.log(new Date().toISOString().slice(11, 19), ...a);

// Автонарезка высоких пар: фрагменты ~1100px с перехлёстом 10% (мелочь на цельном кадре нечитаема)
async function sliceIfTall(name, suffix) {
  const fp = path.join(OUT, `${name}-${suffix}.png`);
  const m = await sharp(fp).metadata();
  if (m.height <= 1200) return;
  const step = 1000, frag = 1100;
  for (let i = 0, top = 0; top < m.height; i++, top += step) {
    const h = Math.min(frag, m.height - top);
    if (h < 200 && i > 0) break; // хвост-огрызок не нужен, перекрыт предыдущим
    await sharp(fp).extract({ left: 0, top, width: m.width, height: h })
      .toFile(path.join(OUT, `${name}-frag${i}-${suffix}.png`));
  }
  log(`  нарезка ${name}-${suffix}: ${Math.ceil((m.height - 100) / step)} фрагментов`);
}

// Готча: per-section export высокого мобильного фрейма шлёт ~15 image-запросов подряд →
// Figma отдаёт 429. Ретрай с backoff. Транзиентный ConnectTimeout к CDN — тоже лечится повтором.
async function figmaGET(url, tries = 5) {
  for (let i = 0; i < tries; i++) {
    try {
      const r = await fetch(url, { headers: { 'X-Figma-Token': TOKEN } });
      if (r.ok) return r.json();
      if (r.status === 429 && i < tries - 1) { await new Promise(s => setTimeout(s, 2000 * (i + 1))); continue; }
      throw new Error(`Figma ${r.status}: ${url}`);
    } catch (e) {
      if (i < tries - 1) { await new Promise(s => setTimeout(s, 2000 * (i + 1))); continue; } // ConnectTimeout и т.п.
      throw e;
    }
  }
}

// ---- Figma: фрейм целиком scale=1 (узлы по одному — прозрачный фон; scale=2 на высоких фреймах бьётся) ----
async function fetchFigma() {
  const ids = [CFG.frameId, ...CFG.sections.map(s => s.node)].join(',');
  const meta = await figmaGET(`https://api.figma.com/v1/files/${CFG.fileKey}/nodes?ids=${ids}&depth=1`);
  const frameBB = meta.nodes[CFG.frameId].document.absoluteBoundingBox;
  const img = await figmaGET(`https://api.figma.com/v1/images/${CFG.fileKey}?ids=${CFG.frameId}&format=png&scale=1`);
  const frameBuf = Buffer.from(await (await fetch(img.images[CFG.frameId])).arrayBuffer());
  const fm = await sharp(frameBuf).metadata();
  const effW = fm.width / frameBB.width, effH = fm.height / frameBB.height;
  const eff = effW; // фактический масштаб (API мог ужать)
  // Готча высоких мобильных фреймов: Figma отдаёт PNG с НЕРАВНОМЕРНЫМ масштабом
  // (ширина раздута, высота истинная) → одиночный eff ломает extract. Детект по effW!=effH →
  // фолбэк: каждую секцию экспортируем отдельным узлом (как оверлей). Можно форсить perSectionExport:true.
  const aspectBroken = Math.abs(effW - effH) / Math.max(effW, effH) > 0.02;
  const perSection = CFG.perSectionExport || aspectBroken;
  log(`figma фрейм ${fm.width}x${fm.height}, effW=${effW.toFixed(3)} effH=${effH.toFixed(3)}${perSection ? ' → per-section export' : ''}`);
  const sizes = {};
  for (const s of CFG.sections) {
    const bb = meta.nodes[s.node]?.document?.absoluteBoundingBox;
    if (!bb) { log(`!! нет bbox ${s.name}`); continue; }
    sizes[s.name] = { w: Math.round(bb.width), h: Math.round(bb.height) };
    const inside = bb.x >= frameBB.x - 1 && bb.y >= frameBB.y - 1
      && bb.x + bb.width <= frameBB.x + frameBB.width + 1 && bb.y + bb.height <= frameBB.y + frameBB.height + 1;
    if (!inside || perSection) { // оверлей ИЛИ битый аспект фрейма: отдельный экспорт + флэттинг
      const own = await figmaGET(`https://api.figma.com/v1/images/${CFG.fileKey}?ids=${s.node}&format=png&scale=1`);
      const buf = Buffer.from(await (await fetch(own.images[s.node])).arrayBuffer());
      // Готча: отдельные узлы Figma тоже иногда отдаёт с раздутой шириной (×N) при истинной высоте.
      // Нормализуем к bbox узла (fit:fill un-stretch) → гарантированный масштаб 1x, совпадающий с сайтом.
      const nm = await sharp(buf).metadata();
      let pipe = sharp(buf);
      if (Math.abs(nm.width - Math.round(bb.width)) > 2 || Math.abs(nm.height - Math.round(bb.height)) > 2)
        pipe = pipe.resize(Math.round(bb.width), Math.round(bb.height), { fit: 'fill' });
      await pipe.flatten({ background: CFG.bodyBg || '#ffffff' }).png().toFile(path.join(OUT, `${s.name}-figma.png`));
      log(`figma ${s.name}: отдельный экспорт${nm.width !== Math.round(bb.width) ? ` (нормализовано ${nm.width}→${Math.round(bb.width)})` : ''}`);
      await sliceIfTall(s.name, 'figma');
      continue;
    }
    // вырезка из фрейма; декор-оверфлоу шире вьюпорта кропится границами фрейма
    const left = Math.max(0, Math.round((bb.x - frameBB.x) * eff));
    const top = Math.max(0, Math.round((bb.y - frameBB.y) * eff));
    const w = Math.max(1, Math.min(fm.width - left, Math.round(bb.width * eff)));
    const h = Math.max(1, Math.min(fm.height - top, Math.round(bb.height * eff)));
    await sharp(frameBuf).extract({ left, top, width: w, height: h })
      .flatten({ background: CFG.bodyBg || '#ffffff' }).png().toFile(path.join(OUT, `${s.name}-figma.png`));
    log(`figma ${s.name} ${w}x${h}`);
    await sliceIfTall(s.name, 'figma');
  }
  return sizes;
}

// ---- Сайт: viewport до загрузки, стабилизация, ТОЛЬКО element-screenshot, валидация ширины ----
async function captureSite(sizes) {
  const browser = await chromium.launch();
  const vw = CFG.viewport || { width: 1440, height: 900 };
  const mobile = vw.width < 700;
  const page = await browser.newPage({
    viewport: vw, deviceScaleFactor: 1, // 1x: единый масштаб с Figma scale=1 (разный масштаб = ложные «мельче/крупнее»)
    isMobile: mobile, hasTouch: mobile,
  });
  await page.goto(CFG.url, { waitUntil: 'networkidle' });
  await page.addStyleTag({ content: `*,*::before,*::after{animation:none!important;transition:none!important}` });
  await page.evaluate(async () => { // прокатка: reveal-on-scroll обязаны отыграть
    const h = document.body.scrollHeight;
    for (let y = 0; y <= h; y += 400) { window.scrollTo(0, y); await new Promise(r => setTimeout(r, 120)); }
    window.scrollTo(0, 0);
  });
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(1000);

  const notes = [];
  for (const s of CFG.sections) {
    try {
      for (const a of s.actions || []) {
        if (a.click) await page.locator(a.click).first().click();
        if (a.wait) await page.waitForTimeout(a.wait);
      }
      const el = page.locator(s.sel).first();
      await el.scrollIntoViewIfNeeded();
      await page.waitForTimeout(400);
      const box = await el.boundingBox();
      const fp = path.join(OUT, `${s.name}-site.png`);
      await el.screenshot({ path: fp });
      let m = await sharp(fp).metadata();
      // Готча: element.screenshot мис-клипит нижние секции сверхдлинных (>10k px) мобильных страниц.
      // Детект по битой ширине ИЛИ высоте → фолбэк: fullPage-кадр + вырезка по absolute-координатам bbox.
      const badW = Math.abs(m.width - Math.min(box.width, vw.width)) > 4;
      const badH = Math.abs(m.height - box.height) > Math.max(8, box.height * 0.03);
      if (badW || badH) {
        log(`!! ${s.name}: element-скрин ${m.width}x${m.height} != bbox ${Math.round(box.width)}x${Math.round(box.height)} → fullPage-фолбэк`);
        const absBox = await el.evaluate(e => { const b = e.getBoundingClientRect(); return { x: b.left + scrollX, y: b.top + scrollY, w: b.width, h: b.height }; });
        const full = path.join(OUT, `_full-tmp.png`);
        await page.screenshot({ path: full, fullPage: true });
        const fmm = await sharp(full).metadata();
        await sharp(full).extract({
          left: Math.max(0, Math.round(absBox.x)), top: Math.max(0, Math.round(absBox.y)),
          width: Math.min(fmm.width, Math.round(absBox.w)), height: Math.min(fmm.height - Math.round(absBox.y), Math.round(absBox.h)),
        }).toFile(fp);
        fs.rmSync(full);
        m = await sharp(fp).metadata();
        if (Math.abs(m.width - Math.round(absBox.w)) > 4)
          log(`!! ${s.name}: фолбэк тоже битый (${m.width} != ${Math.round(absBox.w)}) — пару не использовать`);
      }
      await sliceIfTall(s.name, 'site');
      const fig = sizes[s.name];
      const note = fig && Math.abs(box.height - fig.h) > fig.h * 0.03
        ? `bbox ${Math.round(box.width)}x${Math.round(box.height)} vs figma ${fig.w}x${fig.h}` : '';
      notes.push({ sec: s.name, note });
      log(`site ${s.name} ${m.width}x${m.height} ${note ? '⚠️ ' + note : ''}`);
    } catch (e) {
      notes.push({ sec: s.name, error: e.message.split('\n')[0] });
      log(`!! ${s.name}: ${e.message.split('\n')[0]}`);
    }
  }
  await browser.close();
  fs.writeFileSync(path.join(OUT, 'capture-notes.json'), JSON.stringify(notes, null, 2));
}

const sizes = await fetchFigma();
await captureSite(sizes);
log('DONE');
