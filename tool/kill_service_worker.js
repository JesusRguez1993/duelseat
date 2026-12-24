// Sustituye al service worker antiguo de Flutter: borra lo que guardó,
// se da de baja y recarga las pestañas abiertas con la versión nueva.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    // Solo lo del service worker antiguo de Flutter (no el nuestro, sw.js).
    await Promise.all(keys.filter((k) => !k.startsWith('duelseat-')).map((k) => caches.delete(k)));
    await self.registration.unregister();
    const clients = await self.clients.matchAll({ type: 'window' });
    clients.forEach((c) => c.navigate(c.url));
  })());
});
