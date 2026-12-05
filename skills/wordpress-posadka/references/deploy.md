# Выкат (VPS nginx+php-fpm / shared-хостинг) и rollback

## Чек-лист

□ ЧПУ `/%postname%/` □ HTTPS + 301 http→https и www↔non-www □ `WP_DEBUG` off + `WP_ENVIRONMENT_TYPE=production`
□ page cache + OPcache (REST формы мимо page cache; **purge-hook** на save_post/update_option/меню — правка в админке не ждёт истечения кеша) □ WebP □ gzip/brotli
□ robots.txt (не закрывает прод!), sitemap.xml, favicon □ SMTP + SPF/DKIM/DMARC □ бэкапы файлов+БД **и тест восстановления**
□ **Харднинг WP:** `DISALLOW_FILE_EDIT=true`, уникальные AUTH/SALT, права dirs 750/755 files 640/644 (wp-config строже), xmlrpc выключить если не нужен, readme/license убрать
□ **Харднинг nginx:** deny на `.git`/`composer.*`/`package.*`/`*.log`/`wp-config.php`; **запрет исполнения PHP в uploads и cache**; security headers (HSTS после проверки, X-Frame-Options, Referrer-Policy); client_max_body_size под медиа
□ **Uploads:** whitelist MIME/расширений/размера; SVG от пользователей — запрет или строгая очистка
□ cron: system cron + `DISABLE_WP_CRON=true` □ мониторинг: uptime, 500-е, диск, срок сертификата
□ **Stage/dev закрыты от индексации** (blog_public=0 + basic auth или заголовок) — проверить curl-ом; прод открыт
□ **Redirect map при смене URL-структуры:** старые URL (если сайт жил раньше) → 301 на новые; 404 по бывшим страницам — не молча
□ **Query Monitor на dev/stage** (на прод не ставить): перед сдачей глянуть тяжёлые страницы — нет N+1 по мете/запросов сотнями из шаблона
□ финальный smoke по прод-домену: Playwright-прогон модулей + отправка формы снаружи + curl лога (403/404) + обход 404/500-шаблонов.

Правка nginx: показать текущий блок → править точечно → `nginx -t` → reload. Deny — префиксный `location ^~`, не exact-match.

## Миграция домена

Сначала **`wp search-replace --all-tables --dry-run`**, затем боевой (WP-CLI — не ломает сериализацию; НЕ ручной SQL-replace) → `wp rewrite flush --hard` → `wp cache flush`. Проверить: медиа-ссылки переписались, сериализованные поля целы, права `uploads` (755/644). Сайт обойти глазами по всем страницам.

## Rollback (заложить ДО деплоя)

- git-тег перед деплоем; бэкап БД перед миграцией (`wp db export`); заметка о синхронизации uploads.
- Записанные команды отката: восстановление БД, checkout тега, purge кеша.
- Критерий аборта: smoke по прод-домену падает → откат, не «дочиним на живом».
