const sendForm = document.querySelector('#send');
const verifyForm = document.querySelector('#verify');
const status = document.querySelector('#status');
const checkButton = document.querySelector('#check-whatsapp');
const connectionStatus = document.querySelector('#connection-status');
const incidentButton = document.querySelector('#check-incidents');
const incidentStatus = document.querySelector('#incident-status');
let moderatorToken;
let challengeId;
let key;
let previousPhone;

async function request(path, options) {
  const response = await fetch('/auth/provider/' + path, options);
  if (response.status === 404) throw new Error('Подключение WhatsApp ещё не настроено в этой среде');
  const payload = await response.json();
  if (!response.ok) throw new Error(payload.message ?? 'Запрос не выполнен');
  return payload;
}

function submit(form, action) {
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const fields = Object.fromEntries(new FormData(form));
    const button = form.querySelector('button');
    button.disabled = true;
    try {
      await action(fields);
    } catch (error) {
      status.textContent = error.message;
    } finally {
      button.disabled = false;
    }
  });
}

submit(sendForm, async ({ phone }) => {
  const number = phone.trim();
  if (number !== previousPhone || !key) key = crypto.randomUUID();
  previousPhone = number;
  const result = await request('otp/challenges', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'Idempotency-Key': key },
    body: JSON.stringify({ phone: number, channel: 'whatsapp', locale: 'ru', consentVersion: 'whatsapp-auth-v1' }),
  }).catch((error) => {
    key = null;
    throw error;
  });
  challengeId = result.challengeId;
  key = null;
  verifyForm.hidden = false;
  verifyForm.elements.code.value = '';
  verifyForm.elements.code.focus();
  status.textContent = 'Код отправлен в WhatsApp';
});

submit(verifyForm, async ({ code }) => {
  const credentials = await request('otp/verify', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ challengeId, code }),
  });
  const session = await request('session', { headers: { Authorization: 'Bearer ' + credentials.accessToken } });
  verifyForm.elements.code.value = '';
  if (session.role !== 'moderator') throw new Error('Для этого номера не настроен доступ сотрудника');
  sendForm.hidden = true;
  verifyForm.hidden = true;
  moderatorToken = credentials.accessToken;
  checkButton.hidden = false;
  incidentButton.hidden = false;
  document.querySelector("#enable-push").hidden = false;
  document.querySelector("#logout").hidden = false;
  status.textContent = 'Номер сотрудника подтверждён';
});


checkButton.addEventListener('click', async () => {
  checkButton.disabled = true;
  connectionStatus.textContent = 'Проверяем настройки Meta…';
  try {
    const result = await request('whatsapp/check', {
      headers: { Authorization: 'Bearer ' + moderatorToken },
    });
    connectionStatus.textContent = result.status === 'missing_account_id'
      ? 'Для проверки добавьте ID аккаунта WhatsApp Business в настройки сервера.'
      : [
          result.phoneVerified ? 'Номер подтверждён в Meta.' : 'Подтверждение номера в Meta ожидается.',
          result.templateApproved ? 'Шаблон кода одобрен.' : 'Требуется одобренный шаблон с кнопкой копирования кода.',
        ].join(' ');
  } catch (error) {
    connectionStatus.textContent = error.message;
  } finally {
    checkButton.disabled = false;
  }
});


incidentButton.addEventListener('click', async () => {
  incidentButton.disabled = true;
  try {
    const result = await request('whatsapp/incidents', {
      headers: { Authorization: 'Bearer ' + moderatorToken },
    });
    const open = result.incidents.find((incident) => !incident.resolvedAt);
    incidentStatus.textContent = open
      ? 'Обнаружены ошибки отправки кода. Неудачных попыток: ' + open.failures + '.'
      : 'Открытых инцидентов доставки кода нет.';
  } catch (error) {
    incidentStatus.textContent = error.message;
  } finally {
    incidentButton.disabled = false;
  }
});

const pushButton = document.querySelector('#enable-push');
const logoutButton = document.querySelector('#logout');
const pushStatus = document.querySelector('#push-status');
let pushModule;
pushButton.addEventListener('click', async () => {
  pushButton.disabled = true;
  try {
    if (!globalThis.Notification || await Notification.requestPermission() !== 'granted') {
      pushStatus.textContent = 'Разрешение на уведомления не предоставлено';
      return;
    }
    pushModule ??= await import('./firebase-push.mjs');
    const enabled = await pushModule.enablePush((token) => request('push/devices', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + moderatorToken },
      body: JSON.stringify({ token, platform: 'web' }),
    }));
    pushStatus.textContent = enabled ? 'Уведомления подключены' : 'Разрешение на уведомления не предоставлено';
  } catch (error) {
    pushStatus.textContent = error.message;
  } finally {
    pushButton.disabled = false;
  }
});
logoutButton.addEventListener('click', async () => {
  logoutButton.disabled = true;
  try {
    await request('session/logout', {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + moderatorToken },
    });
    await pushModule?.detachPush().catch(() => {});
    location.reload();
  } catch (error) {
    pushStatus.textContent = error.message;
    logoutButton.disabled = false;
  }
});

fetch('/availability').then(async (response) => {
  if (!response.ok) return;
  if ((await response.json()).login === false) {
    sendForm.hidden = true;
    status.textContent = 'Вход в кабинет будет доступен после подключения WhatsApp.';
  }
}).catch(() => {});
