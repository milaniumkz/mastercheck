# Перенос синтетического staging

Соберите Flutter Web из `apps/mobile` в `build/staging-web`:

```sh
flutter pub get --enforce-lockfile
flutter build web --debug --no-pub --no-web-resources-cdn --base-href=/mobile/ --output=build/staging-web --dart-define=MASTERCHECK_FRONT_MODE=staging
```

Из корня репозитория создайте приватный файл переменных вне checkout. Значение `MASTERCHECK_DB_PASSWORD` должно быть в шестнадцатеричном формате, поскольку оно используется в PostgreSQL URL.

```sh
umask 077
staging_env=$(mktemp)
printf 'MASTERCHECK_DB_PASSWORD=%s\n' "$(openssl rand -hex 32)" > "$staging_env"
docker compose -p mastercheck-staging --env-file "$staging_env" -f deploy/staging/compose.yaml up --build --wait -d
```

Для дальнейших запусков сохраните файл в разрешённом хранилище staging и используйте тот же пароль для существующего тома PostgreSQL. API публикуется на loopback хоста. PostgreSQL доступен приложению через внутреннюю сеть Compose. Маршруты `/health`, `/mobile/` и `/console/?mode=staging` обслуживаются одним приложением. Останавливайте контур командой `docker compose stop`, перед обновлением сохраняйте резервную копию тома через `pg_dump`.

Если Docker строится через HTTPS-прокси компании, укажите его доверенный CA как секрет сборки `npm_ca` в Compose override. Dockerfile передаёт сертификат Node.js только на время установки, сохраняя проверку TLS и lockfile.

## Flutter на Android и iOS

Для тестовой нативной сборки укажите адрес HTTPS-прокси, через который устройство видит приватный staging. Сертификат должен быть доверен устройством. Пример для Android с установленным Android SDK:

```sh
flutter build apk --debug --dart-define=MASTERCHECK_FRONT_MODE=staging --dart-define=MASTERCHECK_API_ORIGIN=https://staging.example.test
```

Для iOS задайте те же параметры в debug-сборке на macOS с Xcode. Сборка Web по умолчанию использует свой origin. Тестовые аккаунты и код предназначены для закрытого контура с синтетическими данными.

## Резервное копирование перед обновлением

Используйте тот же проект Compose и файл конфигурации, с которыми запущена среда. Проверьте восстановление до замены образа. Скрипт создаёт архив с правами владельца и проверяет восстановление во временную базу.

```sh
export COMPOSE_PROJECT_NAME=mastercheck-staging
export COMPOSE_ENV_FILE=/secure/mastercheck-staging.env
deploy/staging/database.sh backup /secure/mastercheck-before-upgrade.dump
deploy/staging/database.sh verify /secure/mastercheck-before-upgrade.dump
docker compose --env-file "$COMPOSE_ENV_FILE" -f deploy/staging/compose.yaml up --build --wait -d
```

Для отката сохраняйте предыдущий образ приложения и архив базы до обновления. Если миграции несовместимы со старым образом, восстанавливайте этот архив в отдельную базу, проверяйте её и переключайте приложение после проверки. Хеш проверяется при повторном запуске уже учтённых миграций. Для существующего реестра без хешей первый запуск фиксирует содержимое файлов из текущего образа.

## Вход через официальный WhatsApp

Подключите бизнес-номер в Meta или у провайдера, поддерживающего официальный Embedded Signup. Возможность сканирования QR зависит от доступного способа подключения номера. QR используется на стороне провайдера, а приложение отправляет код через HTTPS API по утверждённому шаблону аутентификации. [Meta Embedded Signup](https://developers.facebook.com/docs/whatsapp/embedded-signup/)

После настройки укажите в защищённом файле среды `MASTERCHECK_ADMIN_PHONE`, собственный случайный `MASTERCHECK_OTP_SECRET` из 32 байтов в hex-формате, `MASTERCHECK_META_API_VERSION`, `MASTERCHECK_META_PHONE_ID`, `MASTERCHECK_META_TOKEN`, `MASTERCHECK_META_OTP_TEMPLATE` и `MASTERCHECK_META_OTP_LOCALE`. Шаблон должен поддерживать шестизначный код и кнопку копирования. Этому профилю нужны отдельный проект Compose, пустая выделенная база и отдельный локальный порт. Перед сборкой контейнера соберите Web-профиль из каталога `apps/mobile`:

```sh
flutter build web --release --no-pub --no-web-resources-cdn --base-href=/mobile/ --output=build/provider-auth-web --dart-define=MASTERCHECK_FRONT_MODE=provider-auth
```

```sh
docker compose -p mastercheck-provider-auth --env-file /secure/mastercheck-provider-auth.env \
  -f deploy/staging/compose.yaml -f deploy/staging/compose.provider-auth.yaml up --build --wait -d
```

Откройте `/console/provider-auth.html` через доверенный HTTPS-прокси. Для проверки Flutter соберите с `MASTERCHECK_FRONT_MODE=provider-auth` и `MASTERCHECK_API_ORIGIN` с HTTPS-адресом этого сервера. Режим проверяет выдачу кода и подтверждение сессии. Он обслуживает вход и каталог. Заказы и финансовые операции остаются в изолированном синтетическом контуре до отдельных проверок и подключений.

### Что подготовить для передачи Сергею

- **HTTPS-сервер МастерЧека.** Понадобятся домен, доступ для выкладки, доверенный TLS-сертификат и отдельная PostgreSQL для рабочих данных.
- **WhatsApp.** В WhatsApp Manager привяжите номер компании. Если Meta предлагает подключение по QR, его сканирует владелец. Настройте шаблон аутентификации с кнопкой копирования и задайте `MASTERCHECK_META_WABA_ID` в защищённых параметрах. В кабинете после входа нажмите «Проверить номер и шаблон WhatsApp». Проверка обращается к Meta только за сведениями об аккаунте, номере и шаблоне. Разрешения токена должны покрывать просмотр этих ресурсов и отправку сообщения по шаблону. Затем отдельно подтвердите получение кода на устройстве.
- **Kaspi Pay.** Кассир входит в кассу своей организации и подтверждает вход в интерфейсе Kaspi. Для подключения к заказам МастерЧека нужны согласованные с Kaspi правила расчётов, документация создания ссылки и сверки платежа, а также доступ к этим операциям. Код кассира и данные банковской сессии остаются внутри Kaspi.

## Код на экране для владельца тестового контура

Для закрытого staging с отдельной базой задайте локально `MASTERCHECK_SCREEN_OTP_SECRET` как 32 случайных байта в hex. Соберите Web в режиме `staging` с дополнительным `--dart-define=MASTERCHECK_SCREEN_OTP=true`. Предоставляйте доступ к этому экземпляру через аутентифицированный Cloud Preview. В пользовательской форме можно ввести номер в формате `+7XXXXXXXXXX`, получить код на экране и войти в учебный аккаунт. Для проверки полного сценария передайте `--screen-phone +77000000042` в `apps/staging-api/test/browser_smoke.py`.

Код действует пять минут, один раз и максимум пять попыток. База сохраняет привязанный к этому staging псевдоним телефона, а аккаунт получает права клиента. Учебные сотрудники и их вход сохраняют прежние настройки. Профиль `provider-auth` использует отдельную базу и отдельные маршруты WhatsApp.
