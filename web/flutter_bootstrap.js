{{flutter_js}}
{{flutter_build_config}}

// Nuestro service worker (sw.js): abre la app sin conexión, pero siempre intenta
// traer primero la última versión publicada.
if ('serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('sw.js').catch(() => {});
  });
}
_flutter.loader.load();
