const host = document.querySelector('#workspace');
const role = document.querySelector('#role');
const nav = document.querySelector('#nav');
const views = [
  ['ops', 'Обзор', 'Рабочая очередь'],
  ['quality', 'Качество', 'Отдел качества'],
  ['finance', 'Финансы', 'Финансовая сверка'],
  ['settings', 'Настройки', 'Комиссия и каналы'],
];
const desk = { '03': 'ops', '07': 'ops', '06': 'quality', '04': 'finance', '05': 'finance' };
let section;
let formHost = host;

function drawNavigation() {
  nav.replaceChildren();
  for (const [id, label] of views) {
    const button = document.createElement('button');
    button.textContent = label;
    button.disabled = !accessToken || (id !== 'settings' && id !== desk[identity]);
    if (section === id) button.setAttribute('aria-current', 'page');
    button.addEventListener('click', () => operations(id));
    nav.append(button);
  }
}

function heading(label, title) {
  const header = document.createElement('header');
  header.className = 'approved-intro';
  const eyebrow = document.createElement('p');
  eyebrow.className = 'kicker';
  eyebrow.textContent = label;
  const text = document.createElement('h1');
  text.textContent = title;
  header.append(eyebrow, text);
  return header;
}
document.querySelector('.demo').textContent = 'Staging · синтетические данные';
document.querySelector('label[for=role]').firstChild.textContent = 'Учётная запись ';
role.innerHTML = '<option value="">Выберите роль</option><option value="03">Модератор</option><option value="04">Финансы · запись</option><option value="05">Финансы · сверка</option><option value="06">Проверяющий</option><option value="07">Поддержка</option>';

let accessToken;
let identity;
const commandKeys = new Map();

async function send(path, body) {
  const encoded = JSON.stringify(body);
  const identityKey = path + ' ' + encoded;
  if (!commandKeys.has(identityKey)) commandKeys.set(identityKey, crypto.randomUUID());
  const result = await fetch(path, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'idempotency-key': commandKeys.get(identityKey),
      ...(accessToken && { authorization: 'Bearer ' + accessToken }),
    },
    body: encoded,
  });
  const payload = await result.json();
  if (!result.ok) throw new Error(payload.message ?? 'Ошибка запроса');
  return payload;
}

function form(title, fields, label, submit) {
  const card = document.createElement('form');
  card.className = 'card section';
  const heading = document.createElement('h2');
  heading.textContent = title;
  card.append(heading);
  for (const [name, caption, type] of fields) {
    const wrapper = document.createElement('label');
    wrapper.className = 'field';
    wrapper.textContent = caption;
    const input = document.createElement('input');
    Object.assign(input, { name, type: type ?? 'text', required: type !== 'file' });
    input.autocomplete = 'off';
    if (type === 'file') input.accept = 'image/jpeg,image/png';
    wrapper.append(input);
    card.append(wrapper);
  }
  const button = document.createElement('button');
  button.className = 'action';
  button.textContent = label;
  const output = document.createElement('pre');
  output.setAttribute('role', 'status');
  output.style.whiteSpace = 'pre-wrap';
  output.style.overflowWrap = 'anywhere';
  card.append(button, output);
  card.addEventListener('submit', async (event) => {
    event.preventDefault();
    button.disabled = true;
    output.textContent = '';
    try {
      const result = await submit(Object.fromEntries(new FormData(card)));
      if (result) output.textContent = JSON.stringify(result, null, 2);
    } catch (error) {
      output.textContent = error.message;
    } finally {
      button.disabled = false;
    }
  });
  formHost.append(card);
}

async function readApplication(id) {
  const response = await fetch('/staging/applications/' + encodeURIComponent(id), {
    headers: { authorization: 'Bearer ' + accessToken },
  });
  const payload = await response.json();
  if (!response.ok) throw new Error(payload.message ?? 'Ошибка запроса');
  return payload;
}

function moderation() {
  form('Проверка заявки мастера', [['id', 'ID анкеты']], 'Открыть анкету', async ({ id }) => {
    const session = accessToken;
    const current = await readApplication(id.trim());
    if (identity === '03' && accessToken === session) renderApproval(current);
  });
}

function renderApproval(application) {
  host.querySelector('[data-approval]')?.remove();
  const panel = document.createElement('section');
  panel.dataset.approval = '';
  panel.className = 'card section';
  const title = document.createElement('h2');
  title.textContent = 'Услуги в заявке';
  panel.append(title);
  const approved = new Set(application.approvedIds);
  for (const service of application.services) {
    const row = document.createElement('p');
    const description = application.portfolio.find((item) => item.categoryId === service.id)?.description;
    row.textContent = [service.groupName, service.name, description, approved.has(service.id) ? 'Одобрено' : 'На проверке'].filter(Boolean).join(' · ');
    panel.append(row);
  }
  const pending = application.services.filter((service) => !approved.has(service.id));
  const notice = document.createElement('p');
  notice.setAttribute('role', 'status');
  const id = document.createElement('p');
  id.textContent = 'ID мастера: ' + application.specialistId;
  panel.append(id, notice);
  for (const change of application.requestedChanges) {
    const feedback = document.createElement('p');
    feedback.textContent = 'Замечание модератора: ' + change;
    panel.append(feedback);
  }
  if (pending.length && application.status === 'review') {
    const label = document.createElement('label');
    label.className = 'field';
    label.textContent = 'Услуга для одобрения';
    const choices = document.createElement('select');
    for (const service of pending) choices.add(new Option(service.name, service.id));
    label.append(choices);
    const button = document.createElement('button');
    button.className = 'action';
    button.textContent = 'Одобрить выбранную услугу';
    panel.append(label, button);
    button.addEventListener('click', async () => {
      button.disabled = true;
      choices.disabled = true;
      try {
        const service = pending.find((item) => item.id === choices.value);
        const updated = await send('/staging/applications/' + application.id + '/approval', {
          version: application.version, categoryId: service.id,
        });
        if (panel.isConnected) renderApproval({ ...application, ...updated, approvedIds: [...approved, service.id] });
      } catch (error) {
        notice.textContent = error.message;
      } finally {
        choices.disabled = false;
        button.disabled = false;
      }
    });
  }
  if (application.status === 'review') {
    const form = document.createElement('form');
    const label = document.createElement('label');
    label.className = 'field';
    label.textContent = 'Что исправить в анкете';
    const field = document.createElement('textarea');
    field.required = true;
    field.maxLength = 2500;
    label.append(field);
    const submit = document.createElement('button');
    submit.className = 'action';
    submit.textContent = 'Вернуть на доработку';
    form.append(label, submit);
    form.addEventListener('submit', async (event) => {
      event.preventDefault();
      submit.disabled = true;
      try {
        const updated = await send('/staging/applications/' + application.id + '/changes', {
          version: application.version, reason: field.value.trim(),
        });
        if (panel.isConnected) renderApproval({ ...application, ...updated });
      } catch (error) {
        notice.textContent = error.message;
      } finally {
        submit.disabled = false;
      }
    });
    panel.append(form);
  }
  formHost.append(panel);
}

function supportQueue() {
  const panel = document.createElement('section');
  panel.className = 'card section';
  const title = document.createElement('h2');
  title.textContent = 'Открытые претензии';
  const refresh = document.createElement('button');
  refresh.className = 'action';
  refresh.textContent = 'Обновить очередь поддержки';
  const list = document.createElement('ul');
  const status = document.createElement('p');
  status.setAttribute('role', 'status');
  panel.append(title, refresh, status, list);
  host.append(panel);
  refresh.addEventListener('click', async () => {
    refresh.disabled = true;
    try {
      const response = await fetch('/staging/support/disputes', {
        headers: { Authorization: 'Bearer ' + accessToken },
      });
      const payload = await response.json();
      if (!response.ok) throw new Error(payload.message ?? 'Не удалось загрузить очередь');
      list.replaceChildren();
      for (const item of payload.items) {
        const row = document.createElement('li');
        row.textContent = [
          item.reason, item.status, 'претензия ' + item.id, 'версия ' + item.version,
          item.paymentId && 'счёт ' + item.paymentId,
          item.refundAmount && 'к возврату ' + item.refundAmount.amountTiyn + ' тиын',
        ].filter(Boolean).join(' · ');
        list.append(row);
      }
      status.textContent = payload.items.length ? '' : 'Открытых претензий нет';
    } catch (error) {
      status.textContent = error.message;
    } finally {
      refresh.disabled = false;
    }
  });
}

async function loadEvidence(path) {
  const response = await fetch(path, { headers: { Authorization: 'Bearer ' + accessToken } });
  const payload = await response.json();
  if (!response.ok) throw new Error(payload.message ?? 'Ошибка загрузки фото');
  return payload;
}

function supportEvidence() {
  form('Фотографии к претензии', [['id', 'ID претензии']], 'Найти фотографии', async ({ id }) => {
    const result = await loadEvidence('/staging/disputes/' + encodeURIComponent(id.trim()) + '/evidence');
    host.querySelector('[data-evidence]')?.remove();
    const panel = document.createElement('section');
    panel.className = 'card section';
    panel.dataset.evidence = '';
    const status = document.createElement('p');
    status.setAttribute('role', 'status');
    status.textContent = result.items.length ? '' : 'Фотографий пока нет';
    panel.append(status);
    const image = document.createElement('img');
    image.alt = 'Фото к претензии';
    image.style.maxWidth = '100%';
    image.hidden = true;
    for (const [index, item] of result.items.entries()) {
      const button = document.createElement('button');
      button.className = 'action';
      button.textContent = 'Открыть фото ' + (index + 1);
      button.addEventListener('click', async () => {
        button.disabled = true;
        try {
          const photo = await loadEvidence('/staging/evidence/' + encodeURIComponent(item.id));
          image.src = 'data:image/jpeg;base64,' + photo.imageBase64;
          image.hidden = false;
          status.textContent = '';
        } catch (error) {
          status.textContent = error.message;
        } finally {
          button.disabled = false;
        }
      });
      panel.append(button);
    }
    panel.append(image);
    if (identity === '07') host.append(panel);
  });
}

async function drawSummary(container, id, session) {
  try {
    const response = await fetch('/staging/desk-summary', {
      headers: { authorization: 'Bearer ' + session },
    });
    if (!response.ok) throw new Error('Сводка временно недоступна');
    const payload = await response.json();
    if (!container.isConnected || accessToken !== session || section !== id) return;
    const entries = id === 'settings'
      ? [{ label: 'Комиссия в учебных заказах', value: (payload.commissionRateBps / 100).toLocaleString('ru') + '%' }]
      : payload.metrics;
    for (const { label, value } of entries) {
      const card = document.createElement('article');
      card.className = 'card desk-metric';
      const description = document.createElement('p');
      description.className = 'caption';
      description.textContent = label;
      const number = document.createElement('strong');
      number.className = 'metric';
      number.textContent = value;
      card.append(description, number);
      container.append(card);
    }
  } catch (error) {
    if (container.isConnected) container.textContent = error.message;
  }
}

function operations(id = desk[identity]) {
  if (!accessToken) return;
  section = id;
  host.replaceChildren();
  const [, label, title] = views.find(([key]) => key === id);
  host.append(heading(label, title));
  drawNavigation();
  const summary = document.createElement('div');
  summary.className = 'desk-summary';
  host.append(summary);
  void drawSummary(summary, id, accessToken);
  if (id === 'settings') {
    const panel = document.createElement('section');
    panel.className = 'card';
    const title = document.createElement('h2');
    title.textContent = 'Подключения';
    const text = document.createElement('p');
    text.className = 'sub';
    text.textContent = 'Ставка показана из настроек учебного контура. Изменение тарифа и реальные каналы здесь недоступны.';
    panel.append(title, text);
    host.append(panel);
    return;
  }
  formHost = document.createElement('div');
  formHost.className = 'operations-grid';
  host.append(formHost);
  if (identity === '03') moderation();
  if (identity === '04') {
    form('Привязка банковской операции', [
      ['id', 'ID счёта'], ['operation', 'ID операции банка'], ['organization', 'ID организации'],
    ], 'Привязать операцию', (data) => send('/staging/payments/' + encodeURIComponent(data.id) + '/bank-operation', {
      operationId: data.operation, organizationId: data.organization,
    }));
    form('Возврат за выезд', [
      ['id', 'ID возврата выезда'], ['invoice', 'ID исходного счёта выезда'], ['amount', 'Сумма возврата выезда в тиынах', 'number'],
    ], 'Зарегистрировать возврат за выезд', (data) => send('/staging/inspection-refunds/' + encodeURIComponent(data.id) + '/register', {
      invoiceId: data.invoice, amount: { currency: 'KZT', amountTiyn: Number(data.amount) },
    }));
    form('Возврат по исходному платежу', [
      ['payment', 'ID исходного счёта'], ['dispute', 'ID претензии'], ['amount', 'Сумма возврата в тиынах', 'number'], ['reason', 'Основание возврата'],
    ], 'Запросить возврат', (data) => send('/admin/refunds', {
      paymentId: data.payment, disputeResolutionId: data.dispute,
      amount: { currency: 'KZT', amountTiyn: Number(data.amount) }, reason: data.reason,
    }));
    form('Запись в синтетической выписке', [
      ['id', 'ID запроса выплаты'], ['version', 'Версия выплаты', 'number'], ['reference', 'Номер DEMO'],
    ], 'Записать перевод', (data) => send('/staging/payouts/' + encodeURIComponent(data.id) + '/statement-entries', {
      version: Number(data.version), bankReference: data.reference,
    }));
  }
  if (identity === '07') {
    supportQueue();
    supportEvidence();
    form('Проверка основания возврата', [
      ['id', 'ID претензии'], ['version', 'Версия претензии', 'number'], ['reason', 'Решение поддержки'],
    ], 'Согласовать возврат', (data) => send('/staging/disputes/' + encodeURIComponent(data.id) + '/refund-review', {
      version: Number(data.version), reason: data.reason,
    }));
  }
  if (identity === '06') {
    form('Назначение выезда', [['id', 'ID выезда'], ['version', 'Версия выезда', 'number']], 'Взять выезд', (data) =>
      send('/staging/inspections/' + encodeURIComponent(data.id) + '/assignment', { version: Number(data.version) }));
    form('Отчёт выезда', [
      ['id', 'ID выезда'], ['version', 'Версия выезда', 'number'], ['result', 'Результат (pass, fail, not_tested)'], ['summary', 'Вывод'],
      ['photo', 'Фотография выезда', 'file'],
    ], 'Сохранить отчёт', async (data) => {
      const id = encodeURIComponent(data.id);
      const body = {
        inspectionVersion: Number(data.version),
        checklist: [{ lineId: 'assembly-check', result: data.result, note: data.summary }],
        summary: data.summary, evidenceIds: [],
      };
      if (!data.photo.size) return send('/inspections/' + id + '/reports', body);
      if (data.photo.size > 1024 * 1024) throw new Error('Выберите JPEG или PNG размером до 1 МБ');
      const bytes = new Uint8Array(await data.photo.arrayBuffer());
      let binary = '';
      for (const byte of bytes) binary += String.fromCharCode(byte);
      return send('/staging/inspections/' + id + '/report-photo', { ...body, imageBase64: btoa(binary) });
    });
  }
  if (identity === '05') {
    form('Оплата выезда', [
      ['id', 'ID выезда'], ['invoice', 'ID счёта выезда'], ['event', 'ID события выезда'], ['amount', 'Сумма выезда в тиынах', 'number'],
    ], 'Подтвердить оплату выезда', (data) => send('/staging/inspections/' + encodeURIComponent(data.id) + '/statement-events', {
      invoiceId: data.invoice, eventId: data.event, amount: { currency: 'KZT', amountTiyn: Number(data.amount) },
    }));
    form('Сверка возврата за выезд', [
      ['id', 'ID возврата выезда'], ['invoice', 'ID исходного счёта выезда'],
      ['event', 'ID события возврата выезда'], ['amount', 'Сумма возврата выезда в тиынах', 'number'],
    ], 'Подтвердить возврат за выезд', (data) => send('/staging/inspection-refunds/' + encodeURIComponent(data.id) + '/statement-events', {
      invoiceId: data.invoice, eventId: data.event, amount: { currency: 'KZT', amountTiyn: Number(data.amount) },
    }));
    form('Сверка возврата', [
      ['refund', 'ID возврата'], ['payment', 'ID исходного счёта'], ['event', 'ID события возврата'], ['amount', 'Сумма возврата в тиынах', 'number'],
    ], 'Подтвердить возврат', (data) => send('/staging/refunds/' + encodeURIComponent(data.refund) + '/statement-events', {
      paymentId: data.payment, eventId: data.event, amount: { currency: 'KZT', amountTiyn: Number(data.amount) },
    }));
    form('Подтверждение поступления', [
      ['id', 'ID счёта'], ['event', 'ID события выписки'], ['amount', 'Сумма в тиынах', 'number'],
      ['operation', 'ID операции банка'], ['organization', 'ID организации'], ['state', 'Статус по выписке'],
    ], 'Подтвердить оплату', (data) => send('/staging/payments/' + encodeURIComponent(data.id) + '/statement-events', {
      eventId: data.event, amount: { currency: 'KZT', amountTiyn: Number(data.amount) },
      operationId: data.operation, organizationId: data.organization, bankStatus: data.state,
    }));
    form('Сверка выплаты', [
      ['id', 'ID запроса выплаты'], ['version', 'Версия выплаты', 'number'], ['reference', 'Номер DEMO'], ['evidence', 'ID строки выписки'],
    ], 'Сверить выплату', (data) => send('/admin/payout-requests/' + encodeURIComponent(data.id) + '/confirmations', {
      version: Number(data.version), bankReference: data.reference, verificationEvidenceId: data.evidence,
    }));
  }
}

function signIn() {
  accessToken = undefined;
  commandKeys.clear();
  identity = role.value;
  host.replaceChildren();
  section = null;
  formHost = host;
  drawNavigation();
  host.append(heading('Кабинет сотрудника', 'Вход сотрудника'));
  if (!identity) return;
  const account = identity;
  form('Вход сотрудника', [['code', 'Одноразовый код']], 'Войти', async ({ code }) => {
    const { challengeId } = await send('/auth/otp/challenges', {
      phone: '+700000000' + account, channel: 'whatsapp', locale: 'ru', consentVersion: 'stage-1',
    });
    const { accessToken: received } = await send('/auth/otp/verify', { challengeId, code });
    if (identity === account) {
      accessToken = received;
      operations();
    }
  });
}

role.addEventListener('change', signIn);
signIn();
