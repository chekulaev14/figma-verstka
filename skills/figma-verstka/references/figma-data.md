# Откуда брать данные из Figma (числа, цвета, геометрия)

Два канала. MCP — для обзора и скриншотов. **REST API — для точных данных и ассетов.** Токен в переменной окружения `FIGMA_TOKEN` (заголовок `X-Figma-Token`).

| Нужно | Источник |
|---|---|
| Структура секции, обзор | MCP `get_metadata` (сохранять в файл, парсить) |
| Скриншот для сверки глазами | MCP `get_screenshot` |
| **Ассеты** (картинки, иконки) | REST `GET /v1/images/:key?ids=...&format=png\|svg&scale=2` |
| **Ассет для ТОЧНОГО позиционирования** | то же + `&use_absolute_bounds=true` (см. ниже) |
| **Свойства узлов** (всё ниже) | REST `GET /v1/files/:key/nodes?ids=node1,node2` |

MCP `get_design_context` — только быстрый обзор; на больших узлах обрезается и НЕ отдаёт `rotation`. За точными числами — REST `files/nodes`.

## Что отдаёт `files/:key/nodes` (на каждый узел)

Один запрос на узел секции возвращает всё дерево со свойствами. Бери оттуда, не пипеткой с рендера и не на глаз:

- **Геометрия:** `absoluteBoundingBox` {x,y,width,height}, `rotation` (радианы → градусы `× 180/π`), `relativeTransform`, `constraints`. Центр поворота — из bbox.

> **У ПОВЁРНУТОГО узла `absoluteBoundingBox` ≠ его размеры.** AABB — это габаритная рамка ВОКРУГ наклонённой фигуры, она больше самой фигуры (тем больше, чем сильнее угол). Брать `width/height` из AABB как реальные размеры повёрнутого элемента НЕЛЬЗЯ — получишь раздутый блок (частый прокол: повёрнутая карточка свёрстана по AABB → вышла шире/выше, не той пропорции; особенно если высоту ещё и пустить «по контенту»).
> **Настоящие W×H повёрнутого узла** брать из `size` (если есть) или `relativeTransform` (матрица `[[a,b,tx],[c,d,ty]]`: `W=hypot(a,c)`, `H=hypot(b,d)`). Если только AABB и угол θ — решить обратную задачу: `W=(AABBw·|cosθ| − AABBh·|sinθ|)/cos2θ`, `H=(AABBh·|cosθ| − AABBw·|sinθ|)/cos2θ` (где `cos2θ=cos²θ−sin²θ`). Размеры берём настоящие, угол — через CSS `rotate()`. Высоту задавать явно, а не «по содержимому».
- **Цвета — точные:** `fills[]`:
  - SOLID → `color` RGBA 0–1 → hex (`round(c*255)`).
  - GRADIENT_LINEAR/RADIAL → `gradientStops` + `gradientHandlePositions` → CSS `linear-gradient`/`radial-gradient`.
  - IMAGE → `imageRef` → выгрузить через `/images`.
  - `strokes[]`, `strokeWeight` → border.
- **Форма:** `cornerRadius` или `rectangleCornerRadii` [tl,tr,br,bl]; `opacity`; `blendMode`.
- **Тени/блюр:** `effects[]` — DROP_SHADOW {offset{x,y}, radius, spread, color} → `box-shadow`; LAYER_BLUR/BACKGROUND_BLUR → `filter`/`backdrop-filter`.
- **Авто-лейаут (отступы из макета, не на глаз):** `layoutMode` HORIZONTAL/VERTICAL, `paddingLeft/Top/Right/Bottom`, `itemSpacing` (→ flex `gap`), `primaryAxisAlignItems`/`counterAxisAlignItems` (→ justify/align).
- **Типографика (TEXT):** `characters`, `style` {`fontFamily`, `fontWeight`, `fontSize`, `lineHeightPx`, `letterSpacing`, `textAlignHorizontal`}.
  - **Один текстовый узел может иметь РАЗНЫЕ стили внутри** (часть жирная/другого цвета). Базовый `style` — не вся правда. Проверять `styleOverrideTable` + `characterStyleOverrides`: первый — словарь стилей-исключений {id → {fontWeight, fontSize, fill…}}, второй — массив id-стиля на каждый символ. Собрать «прогоны» (runs) и сверстать смешанные веса/цвета через `<span>`. Прокол: всё предложение сделано одним весом, а в макете часть фразы жирнее/другого цвета.
- **Прочее:** `visible`, `locked`. **`visible:false` / скрытый узел — НЕ верстать и НЕ выводить** (даже если он несёт контент — в макете он спрятан намеренно). Скилл требует «не терять visible-узлы» — обратная ошибка тоже реальна: вывести спрятанное. Прокол на одном из проектов — карточки преимуществ с `visible:false` попали в шаблон и рисовались на живом сайте. При NODE_AUDIT помечать скрытые как «не рендерить»; в CMS-шаблоне — гейт видимости на такие блоки.

## Полный добор — что ещё влияет на пиксель (проверено, REST отдаёт)

Проверено на рабочем макете: `files/nodes` реально возвращает все поля ниже. `textCase`/`textDecoration`/`paragraphSpacing`/`leadingTrim` приходят ТОЛЬКО когда заданы (не дефолт) — отсутствие = дефолт (см. таблицу дефолтов).

- **opacity на КАЖДОМ уровне** — не путать: `node.opacity` (весь слой), `fill.opacity`, `stroke.opacity`, `effect.color.a` (альфа тени). Потерянная opacity родителя — частый прокол.
- **blendMode** — `NORMAL`/`MULTIPLY`/`SCREEN`/`OVERLAY`/`DARKEN`/`LIGHTEN`/`PLUS_DARKER`/`PLUS_LIGHTER`; у групп `PASS_THROUGH`. → CSS `mix-blend-mode`.
- **fills[]** — `visible:false` пропускать; несколько fill — переносить СЛОЯМИ (не только верхний); `gradientHandlePositions` не упрощать в `linear-gradient` без проверки направления.
- **strokes[]** — `strokeAlign` (INSIDE/OUTSIDE/CENTER), `strokeWeight`, индивидуальные веса сторон если есть, `strokeDashes` (dashed), `strokeCap`/`strokeJoin`.
- **effects[]** — НЕСКОЛЬКО теней одновременно (все в `box-shadow` через запятую), `INNER_SHADOW` (`inset`), `LAYER_BLUR`→`filter:blur`, `BACKGROUND_BLUR`→`backdrop-filter`; у каждой: `offset{x,y}`, `radius`, `spread`, `color` с альфой.
- **masks** — `isMask`, `maskType`, обрезанные дети, `clipsContent` на фрейме.
- **layout (auto-layout, полный):** `layoutMode`, `layoutSizingHorizontal`/`Vertical` (FIXED/HUG/FILL), `primaryAxisSizingMode`/`counterAxisSizingMode`, `itemSpacing`, `counterAxisSpacing`, `layoutWrap`, `paddingTop/Right/Bottom/Left`, `layoutAlign`, `constraints`.
- **text (полный):** `fontFamily`, `fontPostScriptName`, `fontWeight`, `italic`, `fontSize`, `lineHeightPx`, `lineHeightPercent`/`lineHeightUnit`, `letterSpacing`, `paragraphSpacing`, `paragraphIndent`, `textCase`, `textDecoration`, `textAlignHorizontal`, `textAlignVertical`, `leadingTrim` (если есть), `styleOverrideTable` + `characterStyleOverrides`, openType-фичи если есть.
- **image fill:** `imageRef`, `scaleMode` (FILL/FIT/CROP/TILE), `imageTransform`, `rotation`, фильтры (exposure/contrast/saturation) если есть.
- **export/variables:** `exportSettings`; `boundVariables` (какие переменные привязаны к свойствам), `styles` (ссылки на published-стили).

## Auto-layout → CSS без дрейфа

| Figma | CSS |
|---|---|
| `layoutMode: HORIZONTAL` | `display:flex; flex-direction:row` |
| `layoutMode: VERTICAL` | `display:flex; flex-direction:column` |
| `itemSpacing` | `gap` (НЕ margin) |
| `paddingT/R/B/L` | `padding` |
| `primaryAxisAlignItems: MIN/CENTER/MAX/SPACE_BETWEEN` | `justify-start/center/end/between` |
| `counterAxisAlignItems: MIN/CENTER/MAX/BASELINE` | `items-start/center/end/baseline` |
| `primaryAxisSizingMode: FIXED/AUTO` | фикс размер / `fit-content` |
| `layoutSizingHorizontal: FIXED/HUG/FILL` | `width:px` / `w-max-content` / `flex:1 1 0` |
| `layoutSizingVertical: FIXED/HUG/FILL` | `height:px` / `height:auto` / `flex:1 1 0` |

Правила:
- **Абсолютные дети внутри auto-layout** не участвуют во flex-потоке — сначала собрать flex-дерево, потом наложить absolute-слои.
- **Не заменять `gap` на `margin`.** Не центрировать через `transform`, если в Figma auto-layout.
- **Sum-check** (обязательно): `parentW = padL + Σ childrenW + Σ gaps + padR`; `parentH = padT + Σ childrenH + Σ gaps + padB`. Не сходится → ошибка переноса.
- **Grid — только для реальной сеточной логики** (списки карточек, повторяющиеся колонки, Figma layout grids, wrap). Для `layoutWrap: WRAP` — `display:flex; flex-wrap:wrap; gap: rowGap columnGap`, НЕ CSS grid.

## strokeAlign → CSS (border не должен менять размер, `box-sizing: border-box`)

- **INSIDE:** `box-shadow: inset 0 0 0 Wpx color;`
- **OUTSIDE:** `box-shadow: 0 0 0 Wpx color;`
- **CENTER** (прямого CSS нет) — псевдоэлементом:
  ```css
  .el { position: relative; }
  .el::after {
    content: ""; position: absolute;
    inset: calc(-1 * W / 2);
    border: Wpx solid color;
    border-radius: calc(R + W / 2);
    pointer-events: none;
  }
  ```
  Для сложных векторов с CENTER-обводкой — не пересобирать border, экспортировать SVG из Figma (stroke-alignment сохранится в SVG).

## lineHeightUnit → CSS (приоритет источника)

1. `lineHeightPx` есть → `line-height: {lineHeightPx}px` (самый надёжный).
2. `FONT_SIZE_%` → `line-height: {lineHeightPercentFontSize / 100}` (unitless).
3. `PIXELS` → `line-height: {lineHeightPx}px`.
4. `INTRINSIC_%` → `line-height: normal` (1:1 не гарантируется; если есть `lineHeightPx` — брать px, иначе пометить риск в DECISIONS).

## Дефолты текстовых полей (отсутствует в REST = дефолт)

| Поле | Дефолт |
|---|---|
| `textCase` | ORIGINAL |
| `textDecoration` | NONE |
| `paragraphSpacing` | 0 |
| `paragraphIndent` | 0 |
| `leadingTrim` | NONE |
| `letterSpacing` | 0 |
| `textAlignHorizontal` | LEFT |
| `textAlignVertical` | TOP |
| `fontWeight` | 400 |
| `italic` | false |
| `lineHeight` | отсутствует → `normal` (для pixel-perfect нежелателен; брать resolved px) |

## Переменные/токены (план ниже Enterprise)

- REST `GET /v1/files/:key/variables/local` → **403** (нужен scope `file_variables:read`, только Enterprise). Не использовать.
- Брать связкой: `node.boundVariables` (id/имя привязанной переменной) + MCP `get_variable_defs(nodeId)` (плоские resolved-значения: цвета hex, шрифты строкой).
- **Modes/темы MCP не отдаёт** (нет `valuesByMode`/`modeId`/`collectionId`) — приходит только default/resolved mode. Если в макете есть light/dark или scoping по брейкпоинтам — фиксировать в `DECISIONS.md`: «variable modes unavailable; used resolved/default mode from MCP». При наличии отдельных фреймов/страниц с разными значениями — читать оба.

## Точное позиционирование наложенного ассета — `use_absolute_bounds=true`

По умолчанию `/v1/images` обрезает экспорт ПО СОДЕРЖИМОМУ (tight crop) — прозрачные поля вокруг фигуры срезаются. Из-за этого теряется привязка «где элемент стоит в секции», и приходится ровнять на глаз (частый промах: фото/иллюстрация выше/левее, чем в макете).

**Решение:** добавить `&use_absolute_bounds=true` к запросу `/images`. Тогда картинка = ПОЛНЫЙ `absoluteBoundingBox` узла (с прозрачными полями), элемент внутри стоит на своём месте. Кладём картинку ровно по координатам bbox в % от секции:
```
left  = bbox.x / sectionW * 100
top   = bbox.y / sectionH * 100   (может быть отрицательным — элемент уходит за кромку, обрезается overflow:hidden)
width = bbox.w / sectionW * 100
```
Встаёт пиксель-в-пиксель как в Figma, без подгонки. Особенно для `Mask group`/обрезанных фото, которые в макете вылезают за секцию. Минус — больше прозрачных полей и вес; фото → `webp`.

Адаптив: точные координаты считаны от десктоп-аспекта секции; на узкой полосе (мобиле) тот же `%`-расклад делает элемент крошечным → дать мобильным брейкпоинтам своё размещение (заполнить блок), десктопу — точные bbox-координаты.

## Правила

- **Цвета — из `fills`, НЕ пипеткой с рендера.** Пипетка ловит сжатый/смешанный пиксель; `fills` даёт исходный hex.
- **Углы — из `rotation`, НЕ на глаз.** Снимает оправдание для запекания (см. `assets-export.md`).
- **Отступы/гэпы — из auto-layout** (`padding*`, `itemSpacing`), а не подбором.
- **Декор, привязанный к тексту** (подчёркивание/росчерк/хайлайт под заголовком) — позиционировать по `y` его узла, НЕ через `top:100%`/`bottom` текстового блока. `line-height` раздувает блок пустым полем, и низ блока ≠ низ глифов → декор уезжает вниз на 10–15px. Брать `decor.y` и `heading.y` из узлов, ставить декор по координате.
- Запрос батчить: `ids=node1,node2,...` за один вызов. Большой ответ — сохранить в файл и парсить, как метаданные.

## Чтение макета глубже (согласовано 3 эксперта: frontend/WP/figma)

- **Сравнивать похожие страницы/секции — по componentId, НЕ по имени слоя.** У разных фреймов node-id свои; имя «Frame 12345» ненадёжно. Приоритет ключей: `componentId`/`mainComponent.id` → `variantProperties`/`componentProperties` → naming-convention → **structuralHash** → текстовая сигнатура (первый TEXT) только как последний fallback.
- **Структура vs контент — считать двумя хэшами.** `structuralHash` БЕЗ `characters`/`fills.imageRef`/`imageHash` (типы узлов, auto-layout, constraints, порядок и число children, component-refs, text-style refs, variants) отдельно от `contentHash` (тексты/картинки). Совпал structuralHash, различается contentHash → «та же секция, другой контент» = уйдёт в CMS-поля, НЕ верстать заново. Различается structuralHash → структурно другая секция.
- **Состояния (hover/focus/error/success/loading/disabled) и адаптив — только из макета, не домысливать.** Искать в component variants (`State=...`), `variantProperties`/`componentProperties`, отдельных фреймах (naming-contract `Button / Hover`), variables modes, Dev Mode annotations. Нет variant/frame/annotation → состояние/брейкпоинт НЕ задан (зафиксировать в DECISIONS, спросить дизайнера — не выдумывать).
- **Переменные/токены системно:** `/v1/files/:key/variables/local` (collections, modes, variableId, name, resolvedType, valuesByMode) + `boundVariables` на узлах. Есть boundVariables → писать token-reference. Нет → матчить value к ближайшей переменной с допуском. Modes (light/dark, desktop/mobile, brand) — учитывать. Не хардкодить value, если найден токен.
- **exportSettings узла — читать и УВАЖАТЬ** (format/scale/suffix/constraint). Свой SVG/PNG-policy применять только если exportSettings нет.
- **Версионировать сверку:** `fileVersion` + `lastModified` (recalled-данные о макете могли протухнуть — перепроверять живьём).
- **Батч-экспорт `v1/images`:** чанки 3–6 узлов + exponential backoff на 400 «Render timeout»; scale 1 для diff-preview, 2/3 финально; SVG и PNG раздельными вызовами; не мешать большие фреймы с мелкими иконками.
- **Для набора похожих страниц строить 5 дифов:** sequence (порядок секций) / structural / content / asset / token.


## Чтение REST без самообмана (согласовано с внешним Figma-агентом)

**Геометрия:**
- `absoluteBoundingBox` — bbox ПОСЛЕ поворота: для повёрнутых узлов ширина/высота ЛГУТ (стикер 244×68 при rotation −4° отдаёт 248×85). Неповёрнутый размер — `size.x/size.y`; угол — из `relativeTransform [[a,c,tx],[b,d,ty]]`: angle = atan2(b,a); scale = hypot(a,b). Для вложенных — перемножать матрицы, НЕ вычитать bbox родителя.
- `absoluteRenderBounds` — фактические пиксели со stroke/тенями/blur: для кропов, скриншот-диффов и проверки переполнений.
- `geometry=paths` не включать (раздувает ответ), нужен только для векторных path.

**Тексты:**
- `textAutoResize`: NONE/HEIGHT → ширина фиксирована, перенос по ней (`size.x` = CSS-ширина); WIDTH_AND_HEIGHT → hug, обычно ОДНА строка (если нет \n и maxLines>1) → в CSS white-space:nowrap или max-content; TRUNCATE → читать textTruncation/maxLines. bbox текста НЕ определяет контейнер переноса (кейс: подпись нотифа с hug-боксом шире карточки — в браузере переносилась, в WebKit вылезала).
- `letterSpacing` — проверять unit (PIXELS → px; PERCENT → fontSize×n/100).
- Смешанные стили: `characterStyleOverrides` (id на каждый UTF-16 code unit!) + `styleOverrideTable` → сегментировать по одинаковым id → span-ы; surrogate pairs (эмодзи) сдвигают индексы.

**Дерево:**
- Отсутствие узла в дереве с depth=N — НЕ доказательство отсутствия элемента (кейс: «mail нет в футере» при depth=3 — был глубже). Полнота: file?depth=1 → корни → /nodes чанками без depth или BFS с проверкой children; узел полон, только когда все children присутствуют. 429 → Retry-After + backoff; кэшировать по version.

**Auto-layout → CSS:**
- Источник CSS — layout-поля (layoutMode→flex/grid, itemSpacing→gap, padding*, layoutGrow→flex-grow, layoutAlign STRETCH→align-self, layoutWrap→wrap, sizingMode AUTO=hug/FIXED, layoutPositioning ABSOLUTE→absolute+constraints). Координаты absoluteBoundingBox детей auto-layout — результат ТЕКУЩЕГО контента, не правило; по ним только проверять, не верстать.
- Constraints (LEFT/RIGHT/CENTER/SCALE) читать для absolute-детей и обычных фреймов — это подсказка дизайнера про адаптив между фреймами.
- Instance: componentProperties + overrides читать на КАЖДОМ брейкпоинт-фрейме отдельно; размер desktop-узла не наследовать на mobile.
