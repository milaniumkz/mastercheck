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

В среде [mastercheck-production](https://github.com/milaniumkz/mastercheck/settings/environments) используется секрет `MASTERCHECK_SSH_PASSWORD`. При наличии `MASTERCHECK_SSH_HOST_KEY` workflow сверяет ключ с этим значением. При первом подключении без сохранённого ключа workflow получает публичный ключ по сети и использует его для этого запуска. Текущий публичный ключ, наблюдавшийся при первой успешной аутентификации, закреплён в `deploy/production/known_hosts` для последующих запусков. При смене ключа сверяйте новый отпечаток через консоль хостинга. Контакт Let’s Encrypt можно указать в переменной `MASTERCHECK_ACME_EMAIL`.

Откройте [Deploy MasterCheck](https://github.com/milaniumkz/mastercheck/actions/workflows/deploy-mastercheck.yml) → **Run workflow** → `main`. Workflow собирает приложение из ветки `codex/staging-first-slice`, запускает отдельный Compose-проект, выпускает сертификат на оба имени и проверяет ответ снаружи. Развернутый выпуск находится по пути `/opt/mastercheck/current`.

При первом запуске пароль отдельной базы генерируется на VPS. Серверный файл `/etc/mastercheck/provider.env` имеет права `0600` и сохраняется между запусками. Вход изначально отключен через `MASTERCHECK_AUTH_ENABLED=false`. Параметры WhatsApp при подключении действующего адаптера вносятся на VPS по [инструкции](../staging/README.md), затем вход можно включить через `MASTERCHECK_AUTH_ENABLED=true` и повторную выкладку. Активация WhatsApp Web с QR в кабинете пока отсутствует.
