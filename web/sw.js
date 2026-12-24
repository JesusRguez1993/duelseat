// Service worker de DuelsEat: la app abre aunque no haya conexión.
// - La app (misma web): primero la red, para tener siempre la última versión; si no hay
//   conexión, la última copia guardada.
// - Motor de Flutter y letra (Google): se guardan una vez (no cambian).
// - Datos de Firebase (Firestore, login): no se tocan; Firestore ya guarda los suyos.
const APP = 'duelseat-app-v1';
const STATIC = 'duelseat-static-v1';

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const keep = [APP, STATIC];
    for (const k of await caches.keys()) if (!keep.includes(k)) await caches.delete(k);
    await self.clients.claim();
  })());
});

const IMMUTABLE = [
  'https://www.gstatic.com/flutter-canvaskit/',
  'https://fonts.gstatic.com/',
];

async function networkFirst(req) {
  const cache = await caches.open(APP);
  try {
    const res = await fetch(req);
    if (res && res.ok) cache.put(req, res.clone());
    return res;
  } catch (e) {
    const hit = await cache.match(req, { ignoreSearch: true });
    if (hit) return hit;
    if (req.mode === 'navigate') {
      const shell = (await cache.match('/')) || (await cache.match('/index.html'));
      if (shell) return shell;
    }
    throw e;
  }
}

async function cacheFirst(req) {
  const cache = await caches.open(STATIC);
  const hit = await cache.match(req);
  if (hit) return hit;
  const res = await fetch(req);
  if (res && (res.ok || res.type === 'opaque')) cache.put(req, res.clone());
  return res;
}

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin === self.location.origin) {
    // Los datos (catálogo y sol) ya llevan caché del navegador; aquí solo la app.
    if (url.pathname.startsWith('/catalog/') || url.pathname.startsWith('/sun/') ||
        url.pathname.startsWith('/__/')) return;
    event.respondWith(networkFirst(req));
    return;
  }
  if (IMMUTABLE.some((p) => req.url.startsWith(p))) event.respondWith(cacheFirst(req));
});
