# Этап 0.5 — LAYOUT_PLAN.md и COMPONENTS.md: план вёрстки

До первой строки кода агент показывает, КАК строит страницу — **дерево будущего DOM/компонентов** (не дерево Figma!). Сразу видно: потерян ли блок, не слиты ли два разных, нет ли лишнего компонента, верна ли вложенность. Файлы: `verstka/<проект>/LAYOUT_PLAN.md` и `COMPONENTS.md`. Подтверждаются пользователем вместе с MODEL.md.

## LAYOUT_PLAN.md

### Дерево страницы (DOM/компоненты, с ×N для повторов)

```
Page
 ├─ Header (Logo, Navigation, CTA)
 ├─ Hero (Background, Pattern, Text, Buttons, Illustration)
 ├─ Benefits (Card ×3)
 ├─ Pricing (PlanCard ×4)
 ├─ FAQ
 └─ Footer
```

### Карточка на каждую секцию

```
Section: Hero
Purpose:      Первый экран.
Parent:       Page
Children:     Background, Pattern, Container, Left, Right
Layout:       Horizontal Auto Layout
Desktop:      60 / 40
Tablet:       Vertical
Mobile:       Vertical
Assets:       hero.png, pattern.svg
Text:         Heading, Paragraph, Button
Absolute:     badge, blur, circle
Z-order:      background → pattern → photo → badge → text
Animation:    fade-up
```

### Порядок сборки (build order)

Строка в конце плана: какие компоненты строим раньше (листья → контейнеры), чтобы не переделывать. Пример: `Icon → Button → Badge → Card → Hero → Page`. Ловит «начал Hero, потом переделал Button, Hero сломался».

## COMPONENTS.md — инвентарь компонентов

Список переиспользуемых компонентов + счётчик использований по всему сайту. Мешает плодить одинаковый JSX.

```markdown
| Компонент | Использований | Где |
|---|---|---|
| ButtonPrimary | 14 | Header, Hero, CTA ×2, формы |
| CardFeature   | 6  | Benefits, Poselki |
| SectionTitle  | 9  | все секции |
| Input         | 5  | формы, поп-апы |
```

Правило: элемент встречается ≥2 раз → компонент в инвентарь, верстается ОДИН раз. Новый повтор в ходе вёрстки → дописать в инвентарь, не копипастить.

## Сводка полноты секции (перед сдачей)

Быстрая галочная сводка в `NODE_AUDIT` (не отдельный файл) — читается глазами быстрее counts:

```
SECTION COMPLETENESS — Hero
✓ text  ✓ image  ✓ blur  ✓ badge  ✓ button  ✓ pattern  ✓ decoration
```

Каждый пункт из MODEL/декор-чеклиста. Незакрытая галочка = секция не сдаётся.
