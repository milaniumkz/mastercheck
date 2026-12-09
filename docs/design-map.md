# Карта интерфейсов

Павлодар · МастерЧек · Frontend handoff. Исходное [ТЗ 1.1](technical-spec.md) определяет продуктовые правила; приложения ниже демонстрируют их на синтетических данных.

| Блок | Сценарии макета | Передано разработчику |
| --- | --- | --- |
| Общий вход | [Роли](https://milaniumkz.github.io/mastercheck/prototype/?screen=roles), [номер и код](https://milaniumkz.github.io/mastercheck/prototype/?screen=login) | Flutter: выбор роли и одноразовый демо-код, сохранение клиентского режима; проверка серверных ролей ещё не подключена |
| Регистрация мастера | [Документ](https://milaniumkz.github.io/mastercheck/prototype/?screen=masterid), [работы](https://milaniumkz.github.io/mastercheck/prototype/?screen=masterwork), [портфолио](https://milaniumkz.github.io/mastercheck/prototype/?screen=masterportfolio), [сводка](https://milaniumkz.github.io/mastercheck/prototype/?screen=masterreview), [модерация](https://milaniumkz.github.io/mastercheck/prototype/?screen=masterstatus) | Flutter: демонстрационная анкета; кабинет: очередь, замечания, допуск. Настоящий документ не собирается |
| Клиентский заказ | [Поиск](https://milaniumkz.github.io/mastercheck/prototype/?screen=home), [смета и Kaspi](https://milaniumkz.github.io/mastercheck/prototype/?screen=estimate), [приёмка](https://milaniumkz.github.io/mastercheck/prototype/?screen=handover) | Flutter: синтетический заказ с понятной суммой, оплата и явное принятие. Реальный статус подтверждается только сервером |
| Выезд качества | [Запись](https://milaniumkz.github.io/mastercheck/prototype/?screen=inspection), [отчёт или акт](https://milaniumkz.github.io/mastercheck/prototype/?screen=report) | Flutter: заказ отдельной услуги; кабинет: результаты проверки |
| Претензия и деньги | [Возврат](https://milaniumkz.github.io/mastercheck/prototype/?screen=dispute), [выплата мастеру](https://milaniumkz.github.io/mastercheck/prototype/?screen=payout) | Flutter и кабинет: демонстрация состояний, спор блокирует выплату, подтверждённая приёмка нужна до запроса |
| Администрирование | [Комиссия](https://milaniumkz.github.io/mastercheck/prototype/?screen=admin), [WhatsApp](https://milaniumkz.github.io/mastercheck/prototype/?screen=whatsapp) | Кабинет: тестовое изменение ставки и визуализация подключения; ни токенов, ни реальных QR или отправок |

Подробные макеты: [Основной сценарий](design-preview.pdf), [анкета мастера](onboarding-preview.pdf); [выбранный знак](../assets/mastercheck-icon.svg). Весь интерактивный [макет из 16 экранов](https://milaniumkz.github.io/mastercheck/prototype/) остаётся доступен.

## Правила визуальной реализации

- Мягкая светлая подложка и зелёный акцент: основное действие на экране одно. Опасное действие подтверждается через отдельный экран или диалог с точной суммой.
- Сначала показывается факт, который знает клиент: «Оплачено» / «Работа принята» / «Выплата на проверке» / «Зачислено». Не заменять промежуточные статусы словами «Успешно».
- Нет анкеты или спор — дать понятное объяснение, что исправить или где посмотреть детали. Сохранять заполненные этапы мастера. Не требовать фотографии документов на клиентском входе.
- 44 px и более для основных мобильных целей, клавиатурная доступность для админки, контрастные подписи, ошибки у нужного поля, поддержка системного масштабирования и русский/казахский при production-реализации.

## Границы дизайна и фронта

Это проектная документация, демонстрационные приложения и согласованные контуры. Реальный бэкенд, внешние интеграции, юридические и финансовые согласования, обновления через магазины и нагрузочные проверки ещё не выполнены. См. [порядок разработки в Codex](CODEX-START.md) и [ворота выпуска](release-checklist.md).
