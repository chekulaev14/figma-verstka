# figma-verstka

Плагин Claude Code: вёрстка сайта из макета Figma 1:1, независимый аудит вёрстки, посадка принятой вёрстки на WordPress. Текст скилов на русском.

## Скилы

| Скил | Когда | Вход |
|---|---|---|
| `figma-verstka` | сверстать макет, продолжить вёрстку | ссылка `figma.com/design/...`, «сверстай макет», «продолжи вёрстку <проект>» |
| `verstka-audit` | проверить готовую вёрстку против макета, ручной обход сайта с замечаниями | «проверь вёрстку», «аудит вёрстки», «ручной обход» |
| `wordpress-posadka` | натянуть принятую вёрстку на WordPress, выкатить | «посади на вордпресс», «сделай тему» |

Порядок: `figma-verstka` → `verstka-audit` (отдельной сессией, не там, где верстали) → `wordpress-posadka`.

## Что нужно

- Figma: место **Full или Dev** на платном плане (Professional, Organization, Enterprise) или план **Education**. Лимит MCP: Professional и Education 200 вызовов в день, Enterprise 600. Starter и места View/Collab дают 20 вызовов в месяц, для вёрстки этого мало. Лимит считается на команду, которой принадлежит файл: чужой макет сначала дублировать к себе. Актуальные лимиты: [developers.figma.com](https://developers.figma.com/docs/figma-mcp-server/rate-limits-access/).
- Figma MCP: официальный плагин Figma для Claude Code (удалённый сервер `https://mcp.figma.com/mcp`, вход через OAuth). Даёт структуру, скриншоты, переменные макета.
- Figma REST API: личный токен в переменной окружения `FIGMA_TOKEN`. Через него точная геометрия узлов и выгрузка картинок с настоящей прозрачностью (выгрузка через MCP подкладывает серый фон).
- Node.js 18+ с npm (Playwright, sharp, pixelmatch ставятся в проект), Python 3 с Pillow, git, curl.
- Для посадки на WordPress: PHP, Composer, WP-CLI, локальный или dev WordPress.

## Установка

```
/plugin install figma@claude-plugins-official
/plugin marketplace add chekulaev14/figma-verstka
/plugin install figma-verstka@figma-verstka-market
```

После установки: `/mcp` → figma → войти в аккаунт Figma. Перезапустить сессию.

Токен REST: Figma → Settings → Security → Personal access tokens, права `file_content:read`. Положить в профиль оболочки:

```
export FIGMA_TOKEN="..."
```

Проверка токена: `curl -s -H "X-Figma-Token: $FIGMA_TOKEN" https://api.figma.com/v1/me` отдаёт email аккаунта.

## Как работает (для агента)

- Точка входа всегда `SKILL.md` скила. Он маршрутизатор: этапы и ссылки на `references/` по темам. Справочники читать по мере этапа, не все сразу.
- Проект вёрстки живёт в репозитории пользователя в `verstka/<проект>/` (латиница, kebab-case). Туда же ложатся документы этапов: `BRIEF.md`, `MODEL.md`, `LAYOUT_PLAN.md`, `COMPONENTS.md`, `assets-map.md`, `DECISIONS.md`, при нескольких страницах `PAGES.md`.
- До кода два подтверждения пользователя: модель макета (`MODEL.md`) и план вёрстки (`LAYOUT_PLAN.md`).
- Стек спросить до кода: статика (React+Tailwind) или под WordPress (HTML/CSS и ванильный JS по правилам `references/wp-ready.md`).
- Режим контроля пишется в `BRIEF.md`: `pilot` (остановка на каждой границе: слияние, тег, следующий этап) или `autonomous` (границы проходит скрипт `scripts/green-package.sh`).
- Продолжение в новой сессии: начинать с `verstka/<проект>/PAGES.md` и последнего чекпоинта, конвейер заново не запускать.
- Скрипты проверок лежат в `skills/figma-verstka/scripts/`, путь к ним `${CLAUDE_PLUGIN_ROOT}/skills/figma-verstka/scripts/`. Первый аргумент: папка проекта.
- При расхождении с инструкциями официального плагина Figma действуют правила этого плагина.

## Готчи

- Скрипты написаны под macOS (`/bin/realpath`, `md5`). На Linux поправить пути к утилитам.
- Расшаренный файл с правами view MCP не читает: дублировать макет в свой аккаунт.
- `get_screenshot` только для сверки глазами, боевые картинки только через REST `scale=2`.
