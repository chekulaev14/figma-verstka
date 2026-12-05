// Детерминированный чекер vision-находок + verify-after-fix (см. vision-compare.md «Роли»).
// Механику меряет код, агент-чекер остаётся только на спорное (переносы строк,
// зеркалка фото, направление градиента) и на пункты type:"manual".
//
// Использование: node check.mjs items.json [--out verdicts.json]
// items.json:
// {
//   "fileKey": "...", "url": "http://.../",
//   "viewport": { "width": 1440 },                    // брейкпоинт замера
//   "contentFields": [".footer__mail", ".contacts__addr"],  // CMS-поля: расхождение → content-flag, не баг
//   "items": [
//     // expected из Figma-узла:  {id, sel, node, prop}
//     // expected литералом (verify-after-fix): {id, sel, prop, expected}
//     { "id": "B1", "sel": ".header__burger", "prop": "background-color", "expected": "rgb(42, 43, 28)" },
//     { "id": "A1", "sel": "h1.hero__title", "node": "2076:5321", "prop": "font-size" },
//     { "id": "T1", "sel": ".cta__mail", "node": "2076:5400", "prop": "text" },
//     { "id": "N1", "sel": ".pay__card", "prop": "count", "expected": 4 },
//     { "id": "X1", "sel": ".hero__video", "prop": "exists", "expected": true }
//   ]
// }
// prop: text | count | exists | width | любое CSS-свойство (font-size, color, background-color,
//       text-align, border-radius, font-weight, ...). Из Figma-узла умеет: text (characters),
//       font-size, font-weight, color (fills), text-align, width/height (bbox). Остальное — expected литералом.
// Вердикты: match / diff / content-flag (diff в contentFields) / unverified (не смог замерить).
// В режиме чекера match = false-positive vision, diff = confirmed; в verify: match = fixed, diff = not-fixed.
import { chromium } from 'playwright';
import fs from 'fs';

const CFG = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const outIdx = process.argv.indexOf('--out');
const OUTFILE = outIdx > 0 ? process.argv[outIdx + 1] : 'verdicts.json';
const TOKEN = process.env.FIGMA_TOKEN || process.env.FIGMA_ACCESS_TOKEN;

async function figmaGET(url) {
  const r = await fetch(url, { headers: { 'X-Figma-Token': TOKEN } });
  if (!r.ok) throw new Error(`Figma ${r.status}`);
  return r.json();
}
const rgb = c => `rgb(${Math.round(c.r * 255)}, ${Math.round(c.g * 255)}, ${Math.round(c.b * 255)})`;
const norm = s => String(s ?? '').replace(/\s+/g, ' ').trim();

// ---- эталон из Figma-узла ----
function figmaExpected(doc, prop) {
  const st = doc.style || {};
  switch (prop) {
    case 'text': return norm(doc.characters);
    case 'font-size': return `${st.fontSize}px`;
    case 'font-weight': return String(st.fontWeight);
    case 'text-align': return (st.textAlignHorizontal || 'LEFT').toLowerCase();
    case 'color': case 'background-color': {
      const f = (doc.fills || []).find(f => f.type === 'SOLID' && f.visible !== false);
      return f ? rgb(f.color) : undefined;
    }
    case 'width': return Math.round(doc.absoluteBoundingBox?.width);
    case 'height': return Math.round(doc.absoluteBoundingBox?.height);
    default: return undefined;
  }
}

// ---- замер на сайте ----
async function measure(page, it) {
  const el = page.locator(it.sel).first();
  switch (it.prop) {
    case 'count': return page.locator(it.sel).count();
    case 'exists': return (await page.locator(it.sel).count()) > 0;
    case 'text': return norm(await el.textContent());
    case 'width': return Math.round((await el.boundingBox())?.width);
    case 'height': return Math.round((await el.boundingBox())?.height);
    default: return el.evaluate((e, p) => getComputedStyle(e).getPropertyValue(p).trim(), it.prop);
  }
}

const eq = (a, b, prop) => {
  if (a == null || b == null) return null;
  if (['width', 'height'].includes(prop)) return Math.abs(a - b) <= Math.max(2, b * 0.01); // допуск 1%/2px
  if (prop === 'font-size') return Math.abs(parseFloat(a) - parseFloat(b)) <= 0.5;
  return norm(a).toLowerCase() === norm(b).toLowerCase();
};

// ---- прогон ----
const nodeIds = CFG.items.filter(i => i.node && i.expected === undefined).map(i => i.node);
const figDocs = {};
if (nodeIds.length) {
  const meta = await figmaGET(`https://api.figma.com/v1/files/${CFG.fileKey}/nodes?ids=${[...new Set(nodeIds)].join(',')}`);
  for (const [id, n] of Object.entries(meta.nodes)) figDocs[id] = n.document;
}
const browser = await chromium.launch();
const vw = CFG.viewport || { width: 1440 };
const page = await browser.newPage({ viewport: { width: vw.width, height: vw.height || 900 }, deviceScaleFactor: 1, isMobile: vw.width < 700, hasTouch: vw.width < 700 });
await page.goto(CFG.url, { waitUntil: 'networkidle' });
await page.addStyleTag({ content: '*,*::before,*::after{animation:none!important;transition:none!important}' });

const verdicts = [];
for (const it of CFG.items) {
  let expected = it.expected, actual = null, verdict, error = null;
  try {
    if (expected === undefined && it.node) expected = figmaExpected(figDocs[it.node] || {}, it.prop);
    actual = await measure(page, it);
    const same = eq(actual, expected, it.prop);
    if (expected === undefined || same === null) verdict = 'unverified';
    else if (same) verdict = 'match';
    else verdict = (CFG.contentFields || []).some(cf => it.sel.includes(cf)) ? 'content-flag' : 'diff';
  } catch (e) { verdict = 'unverified'; error = e.message.split('\n')[0]; }
  verdicts.push({ id: it.id, sel: it.sel, prop: it.prop, expected, actual, verdict, ...(error && { error }) });
  console.log(`${it.id} [${verdict}] ${it.prop}: ожидалось ${JSON.stringify(expected)} / факт ${JSON.stringify(actual)}${error ? ' !! ' + error : ''}`);
}
await browser.close();
fs.writeFileSync(OUTFILE, JSON.stringify(verdicts, null, 2));
const c = v => verdicts.filter(x => x.verdict === v).length;
console.log(`DONE → ${OUTFILE}: match ${c('match')} / diff ${c('diff')} / content-flag ${c('content-flag')} / unverified ${c('unverified')}`);
