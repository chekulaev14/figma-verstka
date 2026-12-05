# Сверка: детерминированный диф, допуски, локальный gate

Дополняет `step7-check.md` техникой: как снимать скриншоты детерминированно, какие допуски, как устроен локальный gate перед коммитом. **Gate локальный (npm перед коммитом), НЕ в CI** — Figma-pull+скриншоты в GitHub Actions тяжело и незачем.

---

## CSS-reset для сверки (обязательно)

Браузерные дефолты дают ложные расхождения в диф. Подключать reset:

```css
*, *::before, *::after { box-sizing: border-box; }
html, body { margin: 0; padding: 0; }
img, svg, video, canvas { display: block; }
button, input, textarea, select { font: inherit; }
body {
  -webkit-font-smoothing: antialiased;
  text-rendering: geometricPrecision;
}
```

## Шрифты 1:1

- Тот же файл шрифта, не только `font-family`. Self-host **woff2** всех весов, подключать каждый вес отдельным `@font-face`.
- `font-weight` — числом из Figma (`style.fontWeight`).
- `line-height` — в px/unitless из `lineHeightUnit` (см. `figma-data.md`), не `normal`.
- `letter-spacing`: Figma px → CSS px; Figma % → `fontSize * percent / 100`.
- `font-feature-settings` / `text-transform` (из `textCase`) / `text-decoration` (из `textDecoration`) — переносить, если заданы.
- **Отключить синтез шрифта:** `font-synthesis: none;` (иначе браузер подделывает bold/italic).
- **Self-host только нужных весов → каждое использование ДОЛЖНО совпасть с захостенным весом.** Частая ошибка: акцент-`em` (Playfair) без явного `font-weight` наследует вес контекста (400/500), а захостен только 700 → браузер синтезирует/фолбэчит. Ставить вес явно на КАЖДЫЙ акцент/`em` под захостенный (обычно 700). Проверять, что нет использования веса, которого нет в `@font-face`.
- **Детектор fallback в gate — `document.fonts.check(font, ТЕКСТ_УЗЛА)` с реальным текстом.** Без текста check() тестит латинское «BESbswy»; при unicode-range сабсетах у кириллического сайта латинский сабсет не загружен → **ложный fallback**. Передавать `n.textContent` + учитывать `font-style: italic` в строке шрифта.
- Сверку делать при `font-display: block` (в проде можно `swap`).
- Проверять: фактический отрендеренный шрифт, ascent/descent drift, число строк, baseline, высоту text-box.

## Допуски числовой сверки

- layout (позиция/размер, padding/gap, ширина — **явные** figma-значения): **≤0.5px**
- **эмерджентная высота секции** (не задаётся руками — копится из line-height/зазоров/картинок): **мягкий допуск, конкретное число задаёт ПРОЕКТ** (в его config + запись в `DECISIONS.md`; ориентир ≈1–1.5 строки текста). Строгие 0.5px по ней = бессмысленная микро-подгонка, ломающая соседние секции; крупный дрейф всё равно ловится. **Принцип:** строго 0.5px — только для ЯВНЫХ figma-значений (padding/gap/ширина/позиция/цвет), мягко — для эмерджентной высоты.
- **Порог pixel-SKIP держать СТРОГИМ (0.5px) НЕЗАВИСИМО от мягкой высоты:** pixel достоверен только на суб-пиксельно выровненных секциях — иначе даже 10px дрейфа сдвигают контент вниз, края фото краснеют, pixel взрывается ложно. Два порога развязаны.
- text bbox: **≤1px**
- raster/image: **≤1px**
- color: exact или **≤1 RGB** (antialiasing)
- Внутри вычислений хранить float; в CSS дробные px допустимы (`12.5px`); координаты не округлять до финального CSS.

### Уроки реализации (набитые шишки)
- **Высоту секции мерить как SPAN (низ последней − верх первой), НЕ сумму высот.** При перекрытии секций (`margin-top: -60` — золотая зона наезжает на hero) сумма высот двоит перекрытие; span даёт реальный занятый размер = как в figma-ноде.
- **Чинить высоту СТРУКТУРОЙ, не `min-height`.** `min-height` на панель/карточку даёт numeric-зелёный, но РАСТЯГИВАЕТ → контент перераспределяется (flex space-between) → текст съезжает → pixel-красный. Правильно: набрать высоту фигма-контентом (иконка сверху + значение снизу, правильные отступы/кегли), тогда сходятся И высота, И позиция. Если контента реально не хватает — значит в вёрстке потеряли элемент макета (иконку, поле) — см. Non-Negotiable 3a.
- **Остаток pixel после совпадения раскладки = font-render floor.** Если ширины/позиции элементов совпали с figma (замерено `getBoundingClientRect`, ±1–5px), а `text-masked` диф всё ещё >0.05% — это антиалиасинг глифов, кросс-браузерно недостижимо до 0.1%. НЕ форсить font-size. Зафиксировать в DECISIONS как font-metric floor, не гнать бесконечно.
- **Ширина элемента шапки/кнопки двигает соседей через `space-between`.** Кнопка шире макета на N → навигация (средний flex-элемент) уезжает на ~N/2. Сначала подогнать ширины по figma (padding/gap кнопки, разделители), потом смотреть остаток.

## Детерминированный скриншот (Playwright)

**Lazy-load контент (карты, IntersectionObserver-анимации):** `networkidle` НЕ достаточно — тайлы карт грузятся после скролла к ним. Перед fullPage: проскроллить страницу ступенями вниз и обратно, дождаться контейнеров карт (размер/селектор), либо стабить карту локальной заглушкой того же bbox + `data-test-ready`. Пустой прямоугольник на месте `[data-map]` = переснять, не репортить. Параллельным скрин-джобам/аудиторам — изолированные browser-контексты (общий Playwright-инстанс перехватывает вкладки → недетерминированные снимки).

Перед скриншотом дождаться шрифтов/картинок и погасить анимации:

```js
async function prepareForScreenshot(page) {
  await page.addStyleTag({ content: `
    *, *::before, *::after {
      animation: none !important;
      transition: none !important;
      caret-color: transparent !important;
      scroll-behavior: auto !important;
    }
    html, body { margin: 0 !important; padding: 0 !important; }
  `});
  await page.waitForLoadState('domcontentloaded');
  await page.waitForLoadState('networkidle');
  await page.evaluate(async () => {
    if (document.fonts?.ready) await document.fonts.ready;
    await Promise.all(Array.from(document.images).map(async img => {
      if (img.complete && img.naturalWidth > 0) return;
      try { await img.decode(); }
      catch { await new Promise(r => { img.onload = r; img.onerror = r; }); }
    }));
    document.querySelectorAll('video').forEach(v => { v.pause(); v.currentTime = 0; });
    window.scrollTo(0, 0);
  });
  await page.waitForTimeout(100);
}
// viewport = { width: 1440, height: 1200 }, deviceScaleFactor: 1 (основной diff)
// retina проверять отдельно deviceScaleFactor: 2
```

## Диф в двух режимах

- **full** — весь рендер против узла Figma.
- **text-masked** — с замаскированными текстовыми зонами.
- Логика: если **full горит на тексте, а text-masked чист** — проблема в МЕТРИКАХ шрифта (файл/вес/line-height/letter-spacing), а не в раскладке. `font-size` ради совпадения ширины НЕ менять — чинить: font file → weight → line-height → letter-spacing → ширину контейнера → white-space/wrap → smoothing.
- **Маскировать** можно: антиалиасинг текста, видео/карты/динамические картинки, каретку, анимированные состояния.
- **НЕ маскировать:** отступы, размеры блоков, цвета, тени, радиусы, изображения, z-order.
- Пороги: идеал `<0.1%` mismatch; после text-mask `<0.05%`; любой diff-bbox `>4px` — расследовать.
- **text-mask с padding 2px** вокруг bbox текст-нод (снижает шум субпиксельной растеризации; per-glyph НЕ делать — дорого/нестабильно).

## Порядок гейта: numeric ПЕРВЫМ, pixel — только на выровненной высоте

**Урок (проверено A/B на боевом проекте).** Pixel-диф достоверен ТОЛЬКО когда высота секции уже совпала с макетом (ΔH ≤ layout-допуск). При рассинхроне высоты число pixel-дифа шумовое — и «resize figma→render», и «align top-left + clip» врут, просто по-разному:

- **resize** искажает масштаб (сжимает/растягивает контент).
- **align+clip** искажает позицию: при РАСПРЕДЕЛЁННОМ дрейфе (зазоры растут по всей секции, а не хвостом) всё ниже точки склейки разъезжается → диф раздувается.

A/B-замер: на секциях с ΔH≈0 оба режима дают идентичное число; где дрейф в хвосте — align чуть лучше; где дрейф распределён (+130..+165px) — align заметно хуже (средний full% resize 17.5 vs align 20.0). Вывод:

1. **numeric-гейт (высота/структура) — первым.** Пройдено → тогда pixel.
2. Если `|ΔH| > layout-допуск` → pixel = **`SKIP_HEIGHT_MISMATCH`**, НЕ метрика (секция всё равно красная по numeric). Убирает ложный нарратив «секция на 30% не совпала», когда причина — одна высота.
3. **resize оставить только как нормализацию дельты экспорта** (когда высоты уже равны), НЕ как логику сравнения. align — только debug-overlay, не метрика.
4. Распределённый дрейф лечит numeric (сумма `gap`, spacing-статистика), а не pixel. Точечную локализацию сдвигов — component-level anchors по `data-figma-id` на повторяющихся блоках (карточки, media/text-пары), не полный anchor-diff.

## Авто-цикл исправления (на секцию)

1. Export figma reference PNG.
2. Render local PNG (детерминированно, см. выше).
3. Numeric audit (getBoundingClientRect/getComputedStyle vs REST).
4. Pixel diff (full + text-masked).
5. Сформировать `DIFF_REPORT.md`: координаты горячих зон, тип расхождения, suspected node-id, expected CSS, actual CSS.
6. Исправить ТОЛЬКО по данным отчёта.
7. Повтор до прохождения порогов.

## NODE_AUDIT (до вёрстки)

По каждой секции посчитать и сверить с планом перед кодом:

```
visible nodes, text nodes, image fills, svg/vector nodes, masks,
effects, gradients, blend modes, auto-layout containers,
absolute-positioned nodes, component instances,
variable-bound properties, exported assets
```

**Свойства узла для сверки (расширенный чеклист, согласовано 3 эксперта):** opacity/blendMode/effects/clipsContent/masks; constraints/layoutSizing/layoutWrap/min-max; strokeAlign (inside/outside/center); cornerRadius по-угловой; text: autoResize, paragraphSpacing, textCase, textDecoration, lineHeight-unit (px/percent/auto); imageScaleMode/crop/rotation; порядок и множественность `fills`; instance overrides; detach/remote-компоненты. Невидимое в CSS не тащить, но проверить, что не потеряно видимое.

Вёрстку секции начинать, только когда counts совпадают с заложенным в `LAYOUT_PLAN.md`.

## Доступность, CLS/perf, кросс-браузер (гейт-чеклист, согласовано 3 эксперта)

Помимо пиксель/числовой сверки — проверять на сдаче (частично автоматизируемо в gate):

- **Доступность (a11y):** `aria-label` для icon-only кнопок; `alt` для контентных картинок, пустой `alt=""` для декора; клавиатурный фокус и видимый focus-ring; skip-link; корректный порядок заголовков (h1→h2…); `label`↔`input` связь; focus-trap в модалках/попапах; `aria-expanded` на меню/аккордеоне.
- **CLS/производительность:** у КАЖДОЙ картинки/видео `width`+`height` или `aspect-ratio` (анти-прыжок); ниже фолда `loading="lazy"`, hero — `eager` + `fetchpriority="high"` осознанно; AVIF/WebP + fallback, responsive `srcset/sizes`; preload критичных шрифтов; `font-display` выбран и зафиксирован; секции/карточки/формы при загрузке не прыгают.
- **Состояния:** у каждой секции и формы предусмотреть empty / loading / error / success; формы — `required`/`type`/`autocomplete` + видимые состояния ошибки/успеха/загрузки.
- **Кросс-браузер/устройства:** проверять на РЕАЛЬНОМ мобильном вьюпорте, не только resize десктопа; Safari/iOS отдельно (video autoplay muted playsinline, `vh`/`svh`, sticky, рендер шрифта); аудит брейкпоинтов desktop/tablet/mobile + промежуточные ширины; touch-таргеты ≥44px; горизонтального скролла нет ни на одном брейкпоинте.
- **Мотив/контраст:** `prefers-reduced-motion` (гасить анимации); sanity-check `forced-colors`/high-contrast.
- **Прогрессивное улучшение:** базовый контент доступен без JS; JS-инициализация безопасна (нашёл root-элемент секции → иначе не запускать; по `data-`атрибутам, не document-wide, не по URL/странице).
- **Responsive-решение фиксировать** (clamp/fluid/fixed) per-section в `DECISIONS.md`.

## ASSET_AUDIT (в assets-map.md)

По каждому ассету: node-id, name, type, original bbox, export format, scale, alpha corners, intrinsic size, rendered CSS size, object-fit/position, reuse count, checksum/hash, **required/optional**. Required-ассет, не подключённый ни в одном html/css, = FAIL гейта (не warning): выгруженная иконка, заменённая библиотечной, — дефект (урок пилота: залитые иконки статов лежали в src/assets, агент подключил lucide-обводку). Optional-сирота = warning. Проверяет `scripts/assets-check.sh`.

**Отступление в DECISIONS НЕ даёт зелёный гейт, если правильный ассет уже лежит в `src/assets/`** — «подключу потом» это не отступление, а невыполненная работа: строка в OBLIGATIONS.md с дедлайном-фазой, гейт падает при просрочке.

## Green-package (источник добра в MODE=autonomous)

Стык проходит, когда `scripts/green-package.sh` напечатал PASS: per-page гейты PASS + assets-check PASS + ДВА независимых аудит-отчёта PASS (unresolved=0) + invariant-check PASS + AUDIT_CRITERIA.lock.json не менялся. **Approval-файл для тега генерит только этот скрипт** (в pilot — контролёр), никогда LLM-координатор или аудитор. Протокол режима — `references/autonomous.md`.

## Конфиг гейта — карта ВСЕХ страниц (обязательный артефакт)

Гейт сверяет не «один экран», а **каждую страницу проекта**. Центральный `scripts/config.mjs` (или `gate.config.*`) — единый источник: `fileKey`, и на КАЖДУЮ страницу список её секций.

- **Покрытие полное и динамическое.** Страниц может быть сколько угодно и разное число между проектами — конфиг перечисляет все, что есть в `src/pages/` (главная, о компании, шаблон×N экземпляров, поп-апы и т.п.). Правило: **новая страница/секция в вёрстке → строка в конфиге.** Гейт падает, если в `pages/` есть страница, которой нет в конфиге (незакрытое покрытие = молчаливый пропуск).
- **Формат:** `page (url + Figma-фрейм) → section (человекочит. имя → Figma node-id → CSS-селектор [+ nth-index, если селектор повторяется] → маскировать?)`. Повторяющиеся секции (`.section`, слайдер-стрелки, два CTA) различать индексом или уникальным `data-section="…"` в вёрстке.
- **Шаблонные страницы** (один макет × N экземпляров: посёлки, карточки товара) — reference-ноды берутся с ОДНОГО эталонного фрейма Figma, а рендерятся против каждого экземпляра; в конфиге эталон-фрейм + список url-экземпляров.
- Пример строки: `{ page:'index.html', figma:'2076:5308', sections:[{ name:'hero', node:'2076:5310', sel:'.hero' }, { name:'about', node:'2076:5310', sel:'.about' }, …] }`.

Скрипты (`figma-pull`, `render`, `audit-*`) итерируются ПО КОНФИГУ — добавление страницы не требует правок кода, только конфига.

## Локальный gate — npm-скрипты (без CI)

```json
{
  "scripts": {
    "figma:pull":    "node scripts/figma-pull.mjs",
    "assets:pull":   "node scripts/assets-pull.mjs",
    "render":        "node scripts/render-screenshots.mjs",
    "audit:numeric": "node scripts/audit-numeric.mjs",
    "audit:pixel":   "node scripts/audit-pixel.mjs",
    "report:diff":   "node scripts/report-diff.mjs",
    "verify":        "npm run render && npm run audit:numeric && npm run audit:pixel && npm run report:diff",
    "verify:full":   "npm run figma:pull && npm run assets:pull && npm run verify",
    "precommit":     "npm run verify"
  }
}
```

Артефакты:

```
artifacts/
  figma/{section}.png
  render/{section}.png
  diff/{section}.png
  DIFF_REPORT.md
  NODE_AUDIT.md
  ASSET_AUDIT.md
  NUMERIC_AUDIT.json
  PIXEL_AUDIT.json
```

Gate падает с `exit(1)`, если:

- pixelDiffPercent > 0.1
- diffBBox.width > 4 или diffBBox.height > 4
- numeric layout delta > 0.5px
- text bbox delta > 1px
- color delta > 1 RGB
- asset count mismatch
- text mismatch
- missing font
- console errors
- scrollWidth > clientWidth
- страница в `src/pages/` отсутствует в конфиге (незакрытое покрытие)
- секция в конфиге без reference-ноды или без совпавшего селектора на странице

## Журнал прогонов гейта (согласовано с DevOps-экспертом)

Каждый запуск гейта = прогон с `run_id` формата `YYYYMMDD-HHMMSS-<page>-<shortSHA>` и каталогом:

```
logs/runs/<run_id>/
  manifest.json   { run_id, git_commit, git_branch, page, started_at, finished_at, status }
  gate.jsonl      строка-событие на проверку
```

`status` в manifest: `RUNNING | PASS | FAIL | ABORTED`. Одна структура для всех прогонов — упавшие не в отдельной папке, отличаются статусом. Git-тег на каждый прогон НЕ ставить (помойка тегов) — связь commit↔прогон через `git_commit` в manifest, ищется grep-ом по `logs/runs/`.

**Обязательные поля записи gate.jsonl** (иначе PASS «ни к чему не привязан»):
`ts` (Europe/Moscow, НЕ UTC), `run_id`, `status`, `page`, `git_commit`, `git_branch`, `shared_layer_version`, `figma_version`, `figma_node`, `script_version` (commit скриптов гейта — сам гейт тоже меняется), `viewport`, `browser`, метрики (`pixel_diff`, `changed_pixels`, `max_delta`), пути к артефактам (baseline/actual/diff png), `reason` при FAIL, `duration_ms`.

**Одно событие — одно место (в JSONL НЕ дублировать):** промпты/ответы агентов → транскрипты Claude Code; отчёты агентов → `artifacts/reports/`; диффы и история файлов → git; статусы страниц → PAGES.md. В JSONL только: запуск/результат гейта и сборки, метрики, версии входов, пути артефактов, ошибки скриптов.

**Ретеншн (локальный Mac):** вечно — manifest.json, gate.jsonl, финальные baseline/actual/diff ПРИНЯТЫХ прогонов; ~30 дней — промежуточные скриншоты/traces; ~7 дней — артефакты брошенных FAIL-прогонов.

**Redaction:** не логировать env, заголовки, полные URL с query, команды с секретами; значения `FIGMA_TOKEN`/`Authorization`/`Bearer`/`Cookie` → `********`.

**НЕ строить** (наш масштаб — одна машина, 3-6 агентов): OpenTelemetry, Loki/Grafana/ELK, отдельную БД логов, event bus, пошаговое логирование агентов. Достаточно: git + PAGES.md + транскрипты + reports/ + logs/runs/.
