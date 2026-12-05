# Carbon Fields — стек полей

Дока в Context7: `/htmlburger/carbon-fields-docs` (509 сниппетов) и `/websites/carbonfields_net` — **при любом незнакомом месте сверяться с ней, не выдумывать**.

## Установка и boot

- `composer require htmlburger/carbon-fields` внутрь темы; в git — `composer.json`+`composer.lock`+`app/fields/*.php`; `vendor/` класть, если на хостинге нет composer/CI. Плагин-версию Carbon Fields как зависимость темы не использовать. Версию фиксировать (3.6.x), перед апдейтом — smoke-test сохранения complex/image/options.
- Boot строго на `after_setup_theme` (`require vendor/autoload.php` + `\Carbon_Fields\Carbon_Fields::boot()`), НЕ на `init`.
- Поля регистрировать только на хуке `carbon_fields_register_fields`. Реестры полей — по доменам: `app/fields/theme-options.php`, `pages.php` (или `home.php`/`company.php`), `cpt.php`. Один домен = один файл = один агент при параллели (см. contracts.md).

## Контейнеры

- Глобалка (логотип, телефоны, CTA…) → `Container::make('theme_options', …)`.
- Страницы → `post_meta`-контейнер с `->where('post_template'|'post_id', …)`.
- CPT → `post_meta` по `->where('post_type', '=', …)`.
- Переключатели секций → `Field::make('checkbox', 'crb_{section}_visible', …)->set_default_value(...)` (явно!).

## Complex (повторяемые списки)

- FAQ, галереи → **complex field** с `set_min`/`set_max`. Хранится отдельными meta-строками, не одним blob; search-replace домена не рвёт ID картинок, но URL-поля может — картинки только ID.
- Глубокие вложенные complex не делать.
- Возвращается массив строк — проверять пустые значения.

## Картинки/файлы

- Поле `image`/`file`, значение = **ID** (не url, `set_value_type('url')` — только внешние/разовые кейсы).
- Вывод: `wp_get_attachment_image($id, $size)` / `wp_get_attachment_image_url($id, $size)`.

## Чтение — только через обёртку

```php
function site_option($key, $default = '') {
    if (!function_exists('carbon_get_theme_option')) return $default;
    $v = carbon_get_theme_option($key);
    return ($v !== '' && $v !== null) ? $v : $default;
}
function site_meta($post_id, $key, $default = '') {
    if (!function_exists('carbon_get_post_meta')) return $default;
    $v = carbon_get_post_meta($post_id, $key);
    return ($v !== '' && $v !== null) ? $v : $default;
}
```
В партиалах Carbon напрямую не читать — данные собрать до `get_template_part`, передать через `$args`.

## Сидирование

- Программно: `carbon_set_theme_option` / `carbon_set_post_meta` (complex: `carbon_set_post_meta($id, 'crb_faq[0]/question', …)` или массивом записей), после boot, **разово под option-флаг** `theme_seeded_v1`. Идемпотентно, клиентский контент не затирает.
- НЕ сырой `update_post_meta` для complex.
- Простые дефолты — `set_default_value()` прямо в поле.

## Грабли для привыкших к ACF

- UI-конструктора полей нет: поля только в PHP. Редактор КОНТЕНТА в админке полноценный — клиент правит тексты/картинки как обычно.
- Никаких `get_field`/`update_field`/field_keys/ручного префикса `_`.
- Checkbox читать через обёртку (значение `true`/`'yes'`).

## Запреты стека

- **ACF не используется.** Ни Free (freemium-ловушка: провоцирует Pro-вызовы типа `acf_add_options_page`, мёртвые на Free), ни Pro/нулленные. Legacy-проекты на ACF Free не переделывать без задачи.
- Не хватает штатного → порядок эскалации: (1) родные средства WP, (2) живой open-source с GitHub (поддерживаемость, GPL-совместимость, сверка с его докой/Context7 ДО внедрения; решение в DECISIONS), (3) платное — никогда.
