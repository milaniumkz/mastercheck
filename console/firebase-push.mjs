import { initializeApp } from 'https://www.gstatic.com/firebasejs/12.6.0/firebase-app.js';
import { deleteToken, getMessaging, getToken, isSupported, onMessage } from 'https://www.gstatic.com/firebasejs/12.6.0/firebase-messaging.js';

let messaging;

export async function enablePush(register) {
  if (Notification.permission !== 'granted') return false;
  if (!await isSupported()) throw new Error('Этот браузер не поддерживает Web Push');
  const { firebaseConfig, vapidPublicKey } = await fetch('./firebase-web-config.json').then((response) => {
    if (!response.ok) throw new Error('Конфигурация Web Push недоступна');
    return response.json();
  });
  const registration = await navigator.serviceWorker.register('./firebase-messaging-sw.js', { scope: './' });
  await navigator.serviceWorker.ready;
  if (!messaging) {
    messaging = getMessaging(initializeApp(firebaseConfig));
    onMessage(messaging, ({ data }) => registration.active?.postMessage(data));
  }
  const token = await getToken(messaging, { vapidKey: vapidPublicKey, serviceWorkerRegistration: registration });
  await register(token);
  return true;
}

export async function detachPush() {
  if (messaging) await deleteToken(messaging);
}
