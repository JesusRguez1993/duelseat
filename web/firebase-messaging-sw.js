// Notificaciones al móvil con la app cerrada (Firebase Cloud Messaging).
// La configuración la da Firebase Hosting (/__/firebase/init.js), así vale para DEV y producción.
importScripts('/__/firebase/10.12.2/firebase-app-compat.js');
importScripts('/__/firebase/10.12.2/firebase-messaging-compat.js');
importScripts('/__/firebase/init.js');

const messaging = firebase.messaging();

// Los avisos con "notification" los enseña el navegador solo; este es por si llega solo con datos.
messaging.onBackgroundMessage((payload) => {
  if (payload.notification) return;
  const d = payload.data || {};
  self.registration.showNotification(d.title || 'DuelsEat', {
    body: d.body || '',
    icon: '/icons/Icon-192.png',
    data: { link: d.link || '/' },
  });
});

self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  const link = (e.notification.data && e.notification.data.link) || '/';
  e.waitUntil(clients.matchAll({ type: 'window', includeUncontrolled: true }).then((list) => {
    for (const c of list) {
      if ('focus' in c) { c.navigate(link).catch(() => {}); return c.focus(); }
    }
    return clients.openWindow(link);
  }));
});
