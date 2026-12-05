// Автогенерация конфигов съёмки для vision-capture.mjs (см. vision-mode.md, Фаза 1).
// На вход — реестр брейкпоинтов, на выход — ЧЕРНОВИКИ config-<bp>.json + MAPPING.md
// (таблица «узел Figma ↔ DOM-секция» на глазную проверку оркестратором — автоматчинг
// по Y-порядку ошибается на оверлеях, межсекционных CTA и декоре вне потока; снимать
// только после проверки/правки мапинга).
//
// Использование: node build-configs.mjs seed.json
// seed.json:
// {
//   "fileKey": "...", "url": "http://.../", "out": "./configs", "bodyBg": "#FBF9F3",
//   "breakpoints": { "d": { "frame": "2076:5308", "width": 1440 },
//                    "t": { "frame": "4528:1692", "width": 760 },
//                    "m": { "frame": "4502:1745", "width": 390 } }
// }
// Токен: env FIGMA_TOKEN (или FIGMA_ACCESS_TOKEN).
import { chromium } from 'playwright';
import fs from 'fs';
import path from 'path';

const SEED = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const TOKEN = process.env.FIGMA_TOKEN || process.env.FIGMA_ACCESS_TOKEN;
const OUT = path.resolve(SEED.out || './configs');
fs.mkdirSync(OUT, { recursive: true });
const log = (...a) => console.log(...a);

async function figmaGET(url) {
  const r = await fetch(url, { headers: { 'X-Figma-Token': TOKEN } });
  if (!r.ok) throw new Error(`Figma ${r.status}: ${url}`);
  return r.json();
}
const slug = s => s.toLowerCase().replace(/[^a-zа-яё0-9]+/gi, '-').replace(/^-|-$/g, '').slice(0, 30) || 'sec';

// ---- Figma: прямые дети фрейма страницы, отсортированные по Y ----
async function figmaSections(frameId) {
  const meta = await figmaGET(`https://api.figma.com/v1/files/${SEED.fileKey}/nodes?ids=${frameId}&depth=2`);
  const frame = meta.nodes[frameId].document;
  const fb = frame.absoluteBoundingBox;
  return (frame.children || [])
    .filter(c => c.visible !== false && c.absoluteBoundingBox && c.absoluteBoundingBox.height >= 40)
    .map(c => ({
      node: c.id, name: c.name,
      y: c.absoluteBoundingBox.y - fb.y,
      h: Math.round(c.absoluteBoundingBox.height),
      w: Math.round(c.absoluteBoundingBox.width),
      overlay: c.absoluteBoundingBox.y < fb.y - 1 || c.absoluteBoundingBox.y > fb.y + fb.height + 1,
    }))
    .sort((a, b) => a.y - b.y);
}

// ---- Сайт: probe DOM-секций верхнего уровня + уникальные селекторы ----
async function siteSections(width) {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width, height: 900 }, deviceScaleFactor: 1, isMobile: width < 700, hasTouch: width < 700 });
  await page.goto(SEED.url, { waitUntil: 'networkidle' });
  const secs = await page.evaluate(() => {
    const cand = [...document.querySelectorAll('body > header, main > *, body > main ~ *, body > footer, body > section')];
    const uniq = el => {
      if (el.id) return `#${el.id}`;
      for (const c of el.classList) {
        const s = `${el.tagName.toLowerCase()}.${c}`;
        if (document.querySelectorAll(s).length === 1) return s;
      }
      const same = [...el.parentElement.querySelectorAll(`:scope > ${el.tagName.toLowerCase()}`)];
      return `${el.tagName.toLowerCase()}:nth-of-type(${same.indexOf(el) + 1})`;
    };
    return cand.map(el => {
      const b = el.getBoundingClientRect();
      return { sel: uniq(el), tag: el.tagName.toLowerCase(), cls: el.className, y: b.top + scrollY, h: Math.round(b.height) };
    }).filter(s => s.h >= 40).sort((a, b) => a.y - b.y);
  });
  await browser.close();
  return secs;
}

// ---- Матчинг по порядку + генерация артефактов ----
let mapping = `# MAPPING — черновик мапинга Figma ↔ DOM (${SEED.url})\n\nПроверить глазами и поправить конфиги ДО съёмки. Оверлеи и попапы добавить руками (actions).\n`;
for (const [bp, { frame, width }] of Object.entries(SEED.breakpoints)) {
  const [fig, site] = await Promise.all([figmaSections(frame), siteSections(width)]);
  const inflow = fig.filter(f => !f.overlay);
  const sections = inflow.map((f, i) => {
    const s = site[i];
    return { name: slug(f.name), node: f.node, sel: s ? s.sel : 'FIXME', _figmaH: f.h, _siteH: s ? s.h : null };
  });
  const cfg = { fileKey: SEED.fileKey, frameId: frame, url: SEED.url, out: `./pairs-${bp}`,
    viewport: { width, height: 900 }, bodyBg: SEED.bodyBg || '#ffffff', sections };
  fs.writeFileSync(path.join(OUT, `config-${bp}.json`), JSON.stringify(cfg, null, 2));
  mapping += `\n## ${bp} (${width}px, фрейм ${frame}) — figma ${inflow.length} секций, сайт ${site.length}\n`;
  mapping += `| # | Figma-узел | h | DOM | h | Δh |\n|---|---|---|---|---|---|\n`;
  inflow.forEach((f, i) => {
    const s = site[i];
    const dh = s ? s.h - f.h : '—';
    mapping += `| ${i} | ${f.name} (${f.node}) | ${f.h} | ${s ? s.sel : '⚠️ НЕТ'} | ${s ? s.h : '—'} | ${dh} |\n`;
  });
  site.slice(inflow.length).forEach(s => { mapping += `| + | ⚠️ лишняя DOM-секция | — | ${s.sel} | ${s.h} | — |\n`; });
  const ov = fig.filter(f => f.overlay);
  if (ov.length) mapping += `\nОверлеи вне фрейма (добавить в конфиг руками с actions): ${ov.map(o => `${o.name} (${o.node})`).join(', ')}\n`;
  log(`${bp}: figma ${inflow.length} / site ${site.length} секций → config-${bp}.json`);
}
fs.writeFileSync(path.join(OUT, 'MAPPING.md'), mapping);
log(`DONE → ${OUT} (проверить MAPPING.md перед съёмкой!)`);
