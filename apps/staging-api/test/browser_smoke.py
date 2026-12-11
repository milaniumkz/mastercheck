"""Exercise both staging frontends against a freshly migrated synthetic database."""

import argparse
import json
import re
import struct
import zlib
import time
from uuid import uuid4
from pathlib import Path

from playwright.sync_api import expect, sync_playwright


def button(page, label):
    page.bring_to_front()
    target = page.get_by_role("button", name=label, exact=True)
    if page.url.endswith("/mobile/"):
        scroll_flutter_action(page, target)
    target.click()


def scroll_flutter_action(page, target):
    viewport = page.viewport_size
    page.mouse.move(viewport["width"] // 2, viewport["height"] // 2)
    if target.count() == 0:
        page.mouse.wheel(0, -3000)
        page.wait_for_timeout(100)
    for _ in range(12):
        bounds = target.bounding_box() if target.count() else None
        if bounds and 65 <= bounds["y"] and bounds["y"] + bounds["height"] < viewport["height"]:
            return
        page.mouse.wheel(0, -300 if bounds and bounds["y"] < 65 else 300)
        page.wait_for_timeout(100)


def order_page(page, label):
    page.bring_to_front()
    target = page.get_by_role("checkbox", name=label, exact=True)
    scroll_flutter_action(page, target)
    target.click()


def textbox(page, label):
    return page.get_by_role("textbox", name=label, exact=True)


def type_flutter(page, label, value):
    page.bring_to_front()
    field = textbox(page, label)
    field.click()
    focused_input = field.and_(page.locator("input:focus, textarea:focus"))
    expect(focused_input).to_be_focused()
    focused_input.fill(value)
    expect(focused_input).to_have_value(value)


def login_mobile(page, base, specialist=False, screen_phone=None):
    page.bring_to_front()
    assert page.goto(base + "/mobile/").ok
    page.get_by_role("button", name="Enable accessibility").dispatch_event("click", timeout=30_000)
    if specialist:
        button(page, "Учебная учётная запись Заказчик")
        page.get_by_role("menuitem", name="Мастер", exact=True).click()
    if screen_phone:
        type_flutter(page, re.compile(r"^Мобильный номер"), screen_phone)
    button(page, "Получить учебный код")
    if screen_phone:
        (code,) = details(page, r"Код на экране: (\d{6})")
    else:
        assert "246810" not in page.locator("body").aria_snapshot()
        code = "246810"
    type_flutter(page, "Одноразовый код", code)
    button(page, "Войти")
    expect(page.get_by_role("button", name="Выйти", exact=True)).to_be_attached()


def login_staff(page, base, role):
    page.bring_to_front()
    assert page.goto(base + "/console/?mode=staging").ok
    page.get_by_role("combobox", name="Учётная запись").select_option(role)
    assert "246810" not in page.locator("body").inner_text()
    textbox(page, "Одноразовый код").fill("246810")
    button(page, "Войти")


def details(page, pattern):
    # Flutter may merge selectable status text into a containing group.
    deadline = time.monotonic() + 8
    while True:
        snapshot = page.locator("body").aria_snapshot()
        result = re.search(pattern, snapshot)
        if result:
            return result.groups()
        if time.monotonic() >= deadline:
            raise AssertionError(snapshot)
        time.sleep(0.1)


def staff_action(page, title, action, fields):
    page.bring_to_front()
    form = page.locator("form").filter(has=page.get_by_role("heading", name=title, exact=True))
    for label, value in fields.items():
        form.get_by_label(label, exact=True).fill(value)
    form.get_by_role("button", name=action, exact=True).click()
    output = form.get_by_role("status")
    expect(output).to_contain_text("{")
    return json.loads(output.text_content())


def choose_service(page, purpose, service):
    button(page, purpose)
    type_flutter(page, "Поиск услуг", service)
    page.get_by_text(service, exact=False).last.click()


def capture(page, folder, name, anchor=None):
    if not folder:
        return
    page.bring_to_front()
    if anchor:
        target = page.get_by_text(anchor, exact=False).first
        if page.url.endswith("/mobile/"):
            scroll_flutter_action(page, target)
        target.scroll_into_view_if_needed()
    page.screenshot(path=str(folder / (name + ".png")), animations="disabled")


def deliver_order(customer, specialist, sender, reviewer, specialist_id, screens=None):
    if customer.get_by_role("button", name="Новая заявка", exact=True).count():
        button(customer, "Новая заявка")
    choose_service(customer, "Выбрать услугу для заявки", "Сборка мебели")
    capture(customer, screens, "04-brief", "Расскажите о задаче")
    button(customer, "Создать учебную заявку")
    (job_id,) = details(customer, r"Заявка: ([a-f0-9-]+) · draft")
    type_flutter(customer, "ID одобренного мастера", specialist_id)
    button(customer, "Назначить мастера")
    details(customer, r"Заявка: ([a-f0-9-]+) · assigned")
    if screens:
        button(customer, "Профиль мастера")
        details(customer, r"Допуск к услуге подтверждён")
        capture(customer, screens, "03-specialist")
        customer.get_by_role("button", name="Back").click()
    type_flutter(specialist, "ID заявки", job_id)
    button(specialist, "Открыть заявку")
    capture(specialist, screens, "26-masterhome")
    button(specialist, "Составить смету")
    type_flutter(specialist, "Критерий приёмки 1", "Корпус закреплён")
    type_flutter(specialist, "Стоимость 1, ₸", "25000")
    button(specialist, "Добавить работу")
    type_flutter(specialist, "Работа 2", "Установка дверей")
    type_flutter(specialist, "Критерий приёмки 2", "Двери открываются свободно")
    type_flutter(specialist, "Стоимость 2, ₸", "15000")
    for label, value in [
        (re.compile(r"^Дата выполнения"), "2027-06-15"),
        (re.compile(r"^Время в Павлодаре"), "15:00"),
        ("Условия по материалам", "Материалы предоставляет заказчик"),
    ]:
        scroll_flutter_action(specialist, textbox(specialist, label))
        type_flutter(specialist, label, value)
    button(specialist, "Передать клиенту смету")
    if screens:
        button(specialist, "К деталям заказа")
        details(specialist, r"Расчёт выплаты")
        capture(specialist, screens, "27-masterestimate", "Смета для клиента")
        button(specialist, "Назад к заказам")
    button(specialist, "Согласовать смету")
    button(customer, "Открыть заявку")
    button(customer, "К деталям заказа")
    details(customer, r"Смета на работы")
    details(customer, r"Установка дверей")
    scroll_flutter_action(customer, customer.get_by_text("Материалы предоставляет заказчик", exact=False).first)
    details(customer, r"15\.06\.2027 · 15:00")
    details(customer, r"Материалы предоставляет заказчик")
    assert textbox(customer, "ID заявки").count() == 0
    capture(customer, screens, "05-estimate", "Смета на работы")
    button(customer, "Согласовать смету")
    details(customer, r"Оплата заказа")
    button(customer, "Назад к заказам")
    button(customer, "Посмотреть смету")
    details(customer, r"Согласованная смета")
    details(customer, r"Корпус закреплён")
    assert customer.get_by_role("button", name="Согласовать смету", exact=True).count() == 0
    customer.get_by_role("button", name="Back", exact=True).click()
    button(customer, "Выставить учебный счёт")
    (payment_id,) = details(customer, r"Счёт: ([a-f0-9-]+) · pending")
    button(customer, "Проверить статус оплаты")
    details(customer, r"Ожидается подтверждение по выписке")
    capture(customer, screens, "06-payment", "Оплата заказа")

    operation = "DEMO-" + uuid4().hex[:12].upper()
    organization = "DEMO-MASTERCHECK"
    staff_action(sender, "Привязка банковской операции", "Привязать операцию", {
        "ID счёта": payment_id, "ID операции банка": operation, "ID организации": organization,
    })
    paid = staff_action(reviewer, "Подтверждение поступления", "Подтвердить оплату", {
        "ID счёта": payment_id,
        "ID события выписки": str(uuid4()),
        "Сумма в тиынах": "4000000",
        "ID операции банка": operation, "ID организации": organization, "Статус по выписке": "Processed",
    })
    assert paid["status"] == "paid"
    button(specialist, "Открыть заявку")
    button(specialist, "Начать работу")
    button(customer, "Открыть заявку")
    capture(customer, screens, "07-progress", "Заказ в работе")
    capture(specialist, screens, "28-mastersubmit", "Сдать работу")
    with specialist.expect_file_chooser() as delivery_photo:
        button(specialist, "Добавить фото работы")
    delivery_photo.value.set_files({"name": "work.png", "mimeType": "image/png", "buffer": photo_fixture()})
    expect(specialist.get_by_role("button", name="Заменить фото работы")).to_be_visible()
    button(specialist, "Сдать работу")
    return job_id, payment_id


def photo_fixture():
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    header = struct.pack(">IIBBBBB", 16, 16, 8, 2, 0, 0, 0)
    pixels = (b"\x00" + bytes([53, 103, 132]) * 16) * 16
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(pixels)) + chunk(b"IEND", b"")


def scenario(browser, base, screen_phone=None, screens=None, width=540):
    context = browser.new_context(viewport={"width": width, "height": 844 if width == 390 else 1500})
    errors = []
    context.set_default_timeout(8000)
    pages = [context.new_page() for _ in range(7)]
    for page in pages:
        page.on("pageerror", lambda error: errors.append(str(error)))

    customer, specialist, moderator, sender, reviewer, inspector, support = pages
    if screens:
        for staff in (moderator, sender, reviewer, inspector, support):
            staff.set_viewport_size({"width": 1280, "height": 820})
    login_mobile(specialist, base, specialist=True)
    button(specialist, "Режим клиента")
    expect(specialist.get_by_role("button", name="Выбрать услугу для заявки")).to_be_attached()
    button(specialist, "Режим мастера")
    button(specialist, "Подтвердить учебный документ")
    choose_service(specialist, "Выбрать услугу для анкеты", "Сборка мебели")
    button(specialist, "Добавить услугу в анкету")
    button(specialist, "Добавить учебное портфолио")
    button(specialist, "Отправить анкету")
    application_id, application_version = details(specialist, r"Анкета: ([a-f0-9-]+) · версия (\d+) · review")
    login_staff(moderator, base, "03")
    capture(moderator, screens, "30-ops")
    textbox(moderator, "ID анкеты").fill(application_id)
    button(moderator, "Открыть анкету")
    moderator.get_by_label("Что исправить в анкете").fill("Уточните описание примера")
    button(moderator, "Вернуть на доработку")
    expect(moderator.get_by_text("Замечание модератора: Уточните описание примера", exact=True)).to_be_visible()
    button(specialist, "Обновить анкету")
    details(specialist, r"Замечание модератора: (Уточните описание примера)")
    type_flutter(specialist, "Описание примера работы", "Сборка шкафа по чертежу")
    button(specialist, "Добавить учебное портфолио")
    button(specialist, "Отправить анкету")
    details(specialist, r"Анкета: ([a-f0-9-]+) · версия (\d+) · review")
    button(moderator, "Открыть анкету")
    button(moderator, "Одобрить выбранную услугу")
    expect(moderator.get_by_text(re.compile(r"Сборка мебели.*Одобрено"))).to_be_visible()
    id_text = moderator.get_by_text(re.compile(r"^ID мастера:")).text_content()
    approval = {"specialistId": id_text.split(": ", 1)[1]}

    login_mobile(customer, base, screen_phone=screen_phone)
    login_staff(sender, base, "04")
    login_staff(reviewer, base, "05")
    job_id, _ = deliver_order(customer, specialist, sender, reviewer, approval["specialistId"], screens)
    details(specialist, r"Заявка: ([a-f0-9-]+) · handover")
    button(customer, "Открыть заявку")
    assert customer.locator('img[alt="Фото результата работы"]').evaluate("(image) => image.decode().then(() => image.naturalWidth)") > 0
    capture(customer, screens, "09-handover", "Проверьте результат")
    button(customer, "Чат заказа")
    type_flutter(customer, re.compile(r"^Сообщение"), "Синтетическое сообщение по заказу")
    button(customer, "Отправить сообщение")
    details(customer, r"Синтетическое сообщение по заказу")
    capture(customer, screens, "08-chat")
    button(specialist, "Чат заказа")
    details(specialist, r"Синтетическое сообщение по заказу")
    details(specialist, r"Заказчик")
    details(specialist, r"[0-9]{2}:[0-9]{2} · Павлодар")
    type_flutter(specialist, re.compile(r"^Сообщение"), "Ответ мастера в открытом чате")
    button(specialist, "Отправить сообщение")
    details(specialist, r"Ответ мастера в открытом чате")
    specialist.get_by_role("button", name="Back").click()
    customer.bring_to_front()
    details(customer, r"Ответ мастера в открытом чате")
    details(customer, r"Мастер")
    customer.get_by_role("button", name="Back").click()
    order_page(customer, "Проверка качества")
    button(customer, "Узнать цену выезда")
    details(customer, r"Цена выезда: (500000) тиын")
    capture(customer, screens, "14-inspection", "Цена выезда:")
    button(customer, "Забронировать выезд")
    details(customer, r"Выезд: ([a-f0-9-]+) · версия (\d+) · reserved")
    button(customer, "Выбрать другое время выезда")
    button(customer, "Перенести выезд")
    details(customer, r"Выезд: ([a-f0-9-]+) · версия (2) · reserved")
    button(customer, "Отменить неоплаченный выезд")
    button(customer, "Узнать цену выезда")
    button(customer, "Забронировать выезд")
    visit_id, _ = details(customer, r"Выезд: ([a-f0-9-]+) · версия (\d+) · reserved")
    (invoice_id,) = details(customer, r"Счёт выезда: ([a-f0-9-]+)")
    funded = staff_action(reviewer, "Оплата выезда", "Подтвердить оплату выезда", {
        "ID выезда": visit_id, "ID счёта выезда": invoice_id,
        "ID события выезда": str(uuid4()), "Сумма выезда в тиынах": "500000",
    })
    button(customer, "Открыть заявку")
    order_page(customer, "Проверка качества")
    button(customer, "Отменить выезд и запросить возврат")
    (visit_refund,) = details(customer, r"Возврат за выезд: ([a-f0-9-]+) · requested")
    registered_visit_refund = {
        "ID возврата выезда": visit_refund, "ID исходного счёта выезда": invoice_id,
        "Сумма возврата выезда в тиынах": "500000",
    }
    staff_action(sender, "Возврат за выезд", "Зарегистрировать возврат за выезд", registered_visit_refund)
    settled_visit_refund = staff_action(reviewer, "Сверка возврата за выезд", "Подтвердить возврат за выезд", {
        **registered_visit_refund, "ID события возврата выезда": str(uuid4()),
    })
    assert settled_visit_refund["status"] == "confirmed"
    button(customer, "Открыть заявку")
    order_page(customer, "Проверка качества")
    details(customer, r"Возврат за выезд подтверждён: (5000) ₸")
    button(customer, "Узнать цену выезда")
    button(customer, "Забронировать выезд")
    visit_id, _ = details(customer, r"Выезд: ([a-f0-9-]+) · версия (\d+) · reserved")
    (invoice_id,) = details(customer, r"Счёт выезда: ([a-f0-9-]+)")
    funded = staff_action(reviewer, "Оплата выезда", "Подтвердить оплату выезда", {
        "ID выезда": visit_id, "ID счёта выезда": invoice_id,
        "ID события выезда": str(uuid4()), "Сумма выезда в тиынах": "500000",
    })
    login_staff(inspector, base, "06")
    capture(inspector, screens, "31-quality")
    assignment = staff_action(inspector, "Назначение выезда", "Взять выезд", {
        "ID выезда": visit_id, "Версия выезда": str(funded["version"]),
    })
    inspector.get_by_label("Фотография выезда").set_input_files(
        {"name": "visit.png", "mimeType": "image/png", "buffer": photo_fixture()}
    )
    report = staff_action(inspector, "Отчёт выезда", "Сохранить отчёт", {
        "ID выезда": visit_id, "Версия выезда": str(assignment["version"]),
        "Результат (pass, fail, not_tested)": "pass", "Вывод": "Учебная проверка завершена <контроль> & результат",
    })
    assert report["result"] == "report"
    assert report["photoId"]
    assert inspector.request.get(base + "/staging/order-photos/" + report["photoId"]).status == 401
    button(customer, "Открыть заявку")
    order_page(customer, "Отчёт о качестве")
    assert customer.locator('img[alt="Фото выезда"]').evaluate("(image) => image.decode().then(() => image.naturalWidth)") > 0
    details(customer, r"Учебная проверка завершена")
    details(customer, r"Критерий выполнен")
    with customer.expect_download() as exported:
        button(customer, "Скачать отчёт")
    downloaded = exported.value
    assert downloaded.suggested_filename == f"MasterCheck-report-{report['id']}.html"
    document = downloaded.path().read_text(encoding="utf-8")
    assert "Учебная проверка завершена &lt;контроль&gt; &amp; результат" in document
    assert "Критерий выполнен" in document
    capture(customer, screens, "15-report", "Отчёт о качестве")
    details(customer, r"Заявка: ([a-f0-9-]+) · handover")
    button(customer, "К приёмке")
    details(customer, r"Проверьте результат")
    button(customer, "Есть замечания")
    type_flutter(customer, "Причина претензии", "Исправить крепление")
    button(customer, "Подать претензию")
    (work_dispute_id,) = details(customer, r"Претензия: Исправить крепление · open · ([a-f0-9-]+)")
    capture(customer, screens, "16-dispute", "Есть замечания")
    with customer.expect_file_chooser() as chooser:
        button(customer, "Добавить фото к претензии")
    chooser.value.set_files({"name": "test-evidence.png", "mimeType": "image/png", "buffer": photo_fixture()})
    expect(customer.get_by_role("button", name="Открыть фото 1")).to_be_visible()
    login_staff(support, base, "07")
    evidence_form = support.locator("form").filter(has=support.get_by_role("heading", name="Фотографии к претензии", exact=True))
    evidence_form.get_by_label("ID претензии", exact=True).fill(work_dispute_id)
    evidence_form.get_by_role("button", name="Найти фотографии", exact=True).click()
    button(support, "Открыть фото 1")
    image = support.get_by_role("img", name="Фото к претензии")
    expect(image).to_be_visible()
    support.wait_for_function("""() => { const image = document.querySelector('img[alt="Фото к претензии"]'); return image?.complete && image.naturalWidth > 0; }""")
    expect(customer.get_by_role("button", name="Подтвердить приёмку")).to_have_count(0)
    button(specialist, "Открыть заявку")
    order_page(specialist, "Претензия")
    button(specialist, "Взять на исправление")
    order_page(specialist, "Заказ")
    button(specialist, "Сдать работу")
    details(specialist, r"Заявка: ([a-f0-9-]+) · handover")
    button(customer, "Открыть заявку")
    button(customer, "Подтвердить приёмку")
    details(customer, r"Заявка: ([a-f0-9-]+) · accepted")
    button(customer, "Оставить отзыв")
    order_page(customer, "Оценка 5 из 5 5")
    type_flutter(customer, "Комментарий к отзыву", "Синтетический отзыв о работе")
    button(customer, "Сохранить отзыв")
    details(customer, r"Синтетический отзыв о работе")
    button(customer, "Открыть заявку")
    details(customer, r"Оценка: 5 из 5")
    if screens:
        button(customer, "К деталям заказа")
        details(customer, r"Принято на сумму")
        capture(customer, screens, "10-accepted", "Работа принята")
        button(customer, "Назад к заказам")
    button(specialist, "Открыть заявку")
    order_page(specialist, "Выплата")
    button(specialist, "Запросить выплату")
    payout_id, version = details(specialist, r"Выплата: ([a-f0-9-]+) · версия (\d+) · requested")

    reference = "DEMO-" + uuid4().hex[:12].upper()
    recorded = staff_action(sender, "Запись в синтетической выписке", "Записать перевод", {
        "ID запроса выплаты": payout_id,
        "Версия выплаты": version,
        "Номер DEMO": reference,
    })
    assert recorded["status"] == "transfer_submitted"
    confirmed = staff_action(reviewer, "Сверка выплаты", "Сверить выплату", {
        "ID запроса выплаты": payout_id,
        "Версия выплаты": str(recorded["version"]),
        "Номер DEMO": reference,
        "ID строки выписки": "statement:" + reference,
    })
    capture(reviewer, screens, "32-finance")
    assert confirmed["amount"] == {"currency": "KZT", "amountTiyn": 3_520_000}
    button(specialist, "Обновить статус выплаты")
    details(specialist, r"Выплата: ([a-f0-9-]+) · версия (\d+) · confirmed")
    capture(specialist, screens, "29-payout", "Выплата:")
    for partial in [False, True]:
        login_mobile(customer, base, screen_phone=screen_phone)
        login_mobile(specialist, base, specialist=True)
        returned_job, original_payment = deliver_order(customer, specialist, sender, reviewer, approval["specialistId"])
        details(specialist, r"Заявка: ([a-f0-9-]+) · handover")
        button(customer, "Открыть заявку")
        order_page(customer, "Претензия")
        type_flutter(customer, "Причина претензии", "Неустранимый недостаток")
        button(customer, "Подать претензию")
        (dispute_id,) = details(customer, r"Претензия: Неустранимый недостаток · open · ([a-f0-9-]+)")
        button(specialist, "Открыть заявку")
        order_page(specialist, "Претензия")
        if partial:
            type_flutter(specialist, "Принятая стоимость, ₸", "30000")
            button(specialist, "Предложить частичную приёмку")
            order_page(specialist, "Возврат")
            details(specialist, r"Частичная приёмка: (30000) ₸")
            button(customer, "Открыть заявку")
            order_page(customer, "Возврат")
            details(customer, r"К возврату: (10000) ₸")
            button(customer, "Подтвердить частичную приёмку")
            order_page(customer, "Претензия")
            _, dispute_version = details(customer, r"Претензия: Неустранимый недостаток · return_review · ([a-f0-9-]+) · версия (\d+)")
        else:
            button(specialist, "Передать на проверку возврата")
            _, dispute_version = details(specialist, r"Претензия: Неустранимый недостаток · return_review · ([a-f0-9-]+) · версия (\d+)")
        amount_to_refund = "1000000" if partial else "4000000"
        button(support, "Обновить очередь поддержки")
        expect(support.get_by_role("listitem").filter(has_text=dispute_id)).to_contain_text(amount_to_refund)
        checked = staff_action(support, "Проверка основания возврата", "Согласовать возврат", {
            "ID претензии": dispute_id, "Версия претензии": dispute_version,
            "Решение поддержки": "Проверены основание и исходный платёж",
        })
        assert checked["paymentBlocked"]
        refund = staff_action(sender, "Возврат по исходному платежу", "Запросить возврат", {
            "ID исходного счёта": original_payment,
            "ID претензии": dispute_id,
            "Сумма возврата в тиынах": amount_to_refund,
            "Основание возврата": "Неустранимый недостаток",
        })
        assert refund["status"] == "return_pending"
        returned = staff_action(reviewer, "Сверка возврата", "Подтвердить возврат", {
            "ID возврата": refund["id"],
            "ID исходного счёта": original_payment,
            "ID события возврата": str(uuid4()),
            "Сумма возврата в тиынах": amount_to_refund,
        })
        assert returned["status"] == "confirmed"
        button(customer, "Открыть заявку")
        final_job = "accepted" if partial else "cancelled"
        final_payment = "partially_refunded" if partial else "refunded"
        (displayed_job,) = details(customer, rf"Заявка: ([a-f0-9-]+) · {final_job}")
        assert displayed_job == returned_job
        details(customer, rf"Счёт: ([a-f0-9-]+) · {final_payment}")
        order_page(customer, "Возврат")
        capture(customer, screens, "17-refund", "Решение по претензии")
        if partial:
            button(specialist, "Открыть заявку")
            order_page(specialist, "Выплата")
            button(specialist, "Запросить выплату")
            _, _ = details(specialist, r"Выплата: ([a-f0-9-]+) · версия (\d+) · requested")
    button(customer, "Список заказов")
    order_page(customer, "История")
    details(customer, r"Завершён")
    details(customer, r"Отменён")
    customer.get_by_role("button", name=re.compile("Сборка мебели.*Завершён")).first.click()
    details(customer, r"Детали заказа")
    details(customer, r"Работа принята")
    assert textbox(customer, "ID заявки").count() == 0
    button(customer, "Назад к заказам")
    expect(customer.get_by_role("checkbox", name="История")).to_have_attribute("aria-checked", "true")
    details(customer, r"Отменён")
    assert not errors, errors
    print("Browser staging passed. Job:", job_id, "Payout:", payout_id, "Refund:", refund["id"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", default="http://127.0.0.1:8790")
    parser.add_argument("--chromium", default="/usr/bin/chromium")
    parser.add_argument("--screen-phone", help="Synthetic test number used in protected screen-code mode")
    parser.add_argument("--screens", type=Path)
    parser.add_argument("--width", type=int, default=540)
    args = parser.parse_args()
    if args.screens:
        args.screens.mkdir(parents=True, exist_ok=True)
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=args.chromium)
        scenario(browser, args.base, screen_phone=args.screen_phone, screens=args.screens, width=args.width)
