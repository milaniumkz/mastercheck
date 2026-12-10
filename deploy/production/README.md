# Публикация МастерЧека на сервере 89.126.192.185

- Клиентское приложение · `https://mastercxhek.89.126.192.185.sslip.io/`
- Кабинет · `https://mastercheck-admin.89.126.192.185.sslip.io/`

Выделенные ресурсы · каталог `/opt/mastercheck`, Compose-проект `mastercheck-prod`, его собственная сеть и том PostgreSQL, порт приложения `127.0.0.1:18790`. PostgreSQL доступен внутри проекта. Существующие приложения и их ресурсы обслуживаются отдельно.

## Контейнеры

Убедитесь, что каталог, имя Compose-проекта, порт и имена хостов свободны. Соберите Flutter Web в профиль `provider-auth` по [инструкции](../staging/README.md). Храните параметры базы и Meta, номер администратора и ключ OTP в отдельном файле `/etc/mastercheck/provider.env` с правами `0600`. Установите в нём `MASTERCHECK_HOST_PORT=18790`. В каталоге репозитория выполните:

```sh
docker compose -p mastercheck-prod --env-file /etc/mastercheck/provider.env \
  -f deploy/staging/compose.yaml -f deploy/staging/compose.provider-auth.yaml \
  up -d --build --wait
curl --fail http://127.0.0.1:18790/health
```

Профиль обслуживает вход WhatsApp и каталог. Для отправки требуется подключённый официальный номер Meta и утверждённый шаблон OTP. Боевые операции с заказами и деньгами остаются открытыми в [реестре готовности](../../docs/production-readiness.md).

## Маршрутизация и сертификат

Конфигурация рассчитана на установленный Nginx с доступом к loopback хоста. Сначала проверьте фактическую топологию прокси командой `nginx -T`. Для Nginx в контейнере или другого прокси потребуется адаптация сети и способа выпуска сертификата к существующей конфигурации.

1. Создайте `/var/www/mastercheck-acme`. Подключите только первый, HTTP-блок из `mastercheck-nginx.conf` как отдельный виртуальный хост. Проверьте `nginx -t` и перечитайте конфигурацию через `systemctl reload nginx`. Проверьте выдачу временного файла по пути `/.well-known/acme-challenge/` с обоих адресов.
2. Выпустите сертификат для двух имён через `certbot certonly --webroot -w /var/www/mastercheck-acme --cert-name mastercheck-sslip -d mastercxhek.89.126.192.185.sslip.io -d mastercheck-admin.89.126.192.185.sslip.io`.
3. Подключите полную конфигурацию, снова выполните `nginx -t` и reload. Проверьте оба адреса по HTTPS с обычной проверкой сертификата, выдачу каталога и закрытые маршруты. Проверьте действующие хосты после reload.
4. Проверьте таймер продления Certbot и перечитывание Nginx после продления. Проверьте пробное продление только для этого сертификата командой `certbot renew --cert-name mastercheck-sslip --dry-run`.

Для отката отключите отдельный виртуальный хост МастерЧека, проверьте конфигурацию и перечитайте Nginx. Остановите только Compose-проект `mastercheck-prod` командой `stop` с теми же параметрами. Том базы сохраняется.

## Запуск через GitHub Actions

Откройте среду [mastercheck-production](https://github.com/milaniumkz/mastercheck/settings/environments). Создайте её, если GitHub ещё не показал эту среду. Добавьте в **Environment secrets**:

| Имя | Значение |
| --- | --- |
| `MASTERCHECK_SSH_PASSWORD` | Актуальный SSH-пароль администратора сервера. |
| `MASTERCHECK_SSH_HOST_KEY` | Полная строка формата `89.126.192.185 ssh-ed25519 <публичный-ключ>` для SSH known_hosts. Получите ключ в панели хостинга или в доверенной консоли VPS из `/etc/ssh/ssh_host_ed25519_key.pub`. Сверьте его отпечаток по `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub -E sha256`. |
| `MASTERCHECK_PROVIDER_ENV` | Многострочный файл с переменными из примера ниже. Сохраняйте пароль базы между выпусками. |

В **Environment variables** добавьте `MASTERCHECK_ACME_EMAIL` с рабочим email владельца сертификата.

```dotenv
MASTERCHECK_DB_PASSWORD=<случайные 32 байта в hex>
MASTERCHECK_ADMIN_PHONE=+7XXXXXXXXXX
MASTERCHECK_OTP_SECRET=<другие случайные 32 байта в hex>
MASTERCHECK_META_API_VERSION=<версия Graph API>
MASTERCHECK_META_PHONE_ID=<ID телефонного номера>
MASTERCHECK_META_TOKEN=<токен Meta>
MASTERCHECK_META_OTP_TEMPLATE=<имя утвержденного шаблона>
MASTERCHECK_META_OTP_LOCALE=<локаль шаблона>
MASTERCHECK_META_WABA_ID=<ID аккаунта WhatsApp Business>
```

На сервере должны быть доступны SSH на порту 22, Docker Compose, работающий Nginx на хосте с подключением `/etc/nginx/conf.d/*.conf` и Certbot. Порты 80 и 443 должны быть доступны для запрошенных имён. Если прокси работает в контейнере или GitHub-hosted runner не допускается к SSH, потребуется адаптация подключения до запуска. Workflow останавливается, если не может проверить SSH, ключ или маршрут ACME.

Откройте [Deploy MasterCheck](https://github.com/milaniumkz/mastercheck/actions/workflows/deploy-mastercheck.yml) → **Run workflow** → `main`. Workflow собирает приложение из ветки `codex/staging-first-slice`, запускает отдельный Compose-проект, выпускает сертификат на оба имени и проверяет ответ снаружи. Развернутый выпуск и приватный файл среды находятся по пути `/opt/mastercheck/current` после успешной выкладки.
