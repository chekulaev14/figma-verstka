# Видео-hero и карты

## Видео-hero

Поле файла (или URL). mp4 H.264 5–15 МБ, `autoplay muted playsinline loop`, обязательный `poster` (отдельное поле), `preload="metadata"`, не lazy. Мобила: autoplay только muted, постер всегда. Hero-медиа — `fetchpriority="high"` + eager; остальное lazy.

## Карты (живой виджет, напр. Яндекс Карты)

- **Ключ API — в `wp-config.php`** (`define('MAP_API_KEY', '…')`), НЕ в JS темы строкой, НЕ в репозитории. В шаблон через `wp_localize_script('main', 'mapData', ['key'=>MAP_API_KEY, 'points'=>…])`. На ключ — referrer-ограничения в кабинете API.
- Координаты/точки/зум — поля записи (`text` `lat,lng`, `zoom`, точки — complex `lat,lng,label`).
- **Не грузить API карт, если блока карты нет на странице** (проверка селектора перед инициализацией API, у Яндекс Карт `ymaps.ready`); lazy до попадания в viewport/клика.
- Fallback — статичный скрин-ассет карты (как в вёрстке), если виджет не поднялся.
