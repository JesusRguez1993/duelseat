import 'package:web/web.dart' as web;

/// Guardado local pequeño en el navegador (localStorage), disponible al instante al abrir.
String? localGet(String key) {
  try {
    return web.window.localStorage.getItem(key);
  } catch (_) {
    return null;
  }
}

void localSet(String key, String value) {
  try {
    web.window.localStorage.setItem(key, value);
  } catch (_) {}
}

/// Milisegundos desde que el navegador empezó a abrir la página (incluye descargar la app).
double pageMillis() {
  try {
    return web.window.performance.now();
  } catch (_) {
    return 0;
  }
}
