/* global firebase */
importScripts('https://www.gstatic.com/firebasejs/12.6.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/12.6.0/firebase-messaging-compat.js');

const shell = new URL('./provider-auth.html', self.location);
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil(self.clients.openWindow(shell.href));
});

const messaging = fetch('./firebase-web-config.json')
  .then((response) => response.json())
  .then(({ firebaseConfig }) => {
    firebase.initializeApp(firebaseConfig);
    firebase.messaging().onBackgroundMessage(({ data }) => showPush(data));
  });

self.addEventListener('install', (event) => event.waitUntil(messaging));
self.addEventListener('message', (event) => event.waitUntil(showPush(event.data)));

async function showPush(data) {
  const id = data?.eventId;
  if (typeof id !== 'string' || !/^[a-z0-9-]{1,80}$/i.test(id)) return;
  await self.registration.showNotification('МастерЧек', {
    body: 'Откройте кабинет, чтобы посмотреть обновление.',
    tag: 'mastercheck-' + id,
    renotify: false,
  });
}
