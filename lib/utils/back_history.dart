import 'package:flutter/widgets.dart';

import 'back_history_stub.dart' if (dart.library.js_interop) 'back_history_web.dart';
import 'nav.dart';

/// Botón Atrás del móvil en la web (app instalada o navegador): vuelve a la pantalla
/// anterior en vez de cerrar la app.
///
/// Cada pantalla, diálogo u hoja abierta, y estar en una pestaña que no es Inicio, es un
/// paso al que se puede volver. Por cada paso hay una entrada en el historial del
/// navegador, creada justo al tocar (así Chrome no se la salta). Al pulsar Atrás se
/// cierra lo de arriba o se vuelve a Inicio; si se cierra algo desde la app (flecha,
/// Guardar…), se quita su entrada del historial para que sigan cuadrando.
class BackHistory {
  BackHistory._();

  static BackObserver? _observer;
  static int _entries = 0; // entradas nuestras por encima de la página
  static int _ignore = 0; // "popstate" provocados por nosotros
  static bool _started = false;

  /// Si la barra de pestañas está a la vista (hay sesión).
  static bool shellVisible = false;

  /// Antes de runApp.
  static void init() {
    if (!backHistorySupported || _started) return;
    _started = true;
    historyDisableEngine();
    historyListen(_onBack);
    homeTab.addListener(sync);
  }

  /// Observador para el navegador principal. Uno nuevo cada vez que se crea la app
  /// (al cambiar de tema o de idioma se rehace el navegador).
  static BackObserver newObserver() => _observer = BackObserver();

  static int get _depth {
    final routes = _observer?.routes.length ?? 1;
    final screens = routes > 1 ? routes - 1 : 0;
    final tab = shellVisible && homeTab.value != Tabs.home ? 1 : 0;
    return screens + tab;
  }

  static void sync() {
    if (!backHistorySupported) return;
    final d = _depth;
    while (_entries < d) {
      historyPush();
      _entries++;
    }
    if (_entries > d) {
      // Se ha cerrado algo desde la app: quitar sus entradas.
      _ignore++;
      historyGo(d - _entries);
      _entries = d;
    }
  }

  static void _onBack() {
    if (_ignore > 0) {
      _ignore--;
      return;
    }
    if (_entries > 0) {
      _entries--;
    }
    final nav = _observer?.navigator;
    if (nav != null && nav.canPop()) {
      // Si la pantalla no deja salir (por ejemplo, cambios sin guardar), se repone la entrada.
      nav.maybePop().then((_) => sync());
      return;
    }
    if (shellVisible && homeTab.value != Tabs.home) {
      homeTab.value = Tabs.home;
      return;
    }
    if (_entries == 0) {
      // Entradas que quedaron de antes de recargar la página: seguir hacia atrás.
      historyGo(-1);
    } else {
      sync();
    }
  }
}

class BackObserver extends NavigatorObserver {
  final List<Route<dynamic>> routes = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.add(route);
    BackHistory.sync();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.remove(route);
    BackHistory.sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.remove(route);
    BackHistory.sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : routes.indexOf(oldRoute);
    if (newRoute != null) {
      if (i >= 0) {
        routes[i] = newRoute;
      } else {
        routes.add(newRoute);
      }
    } else if (i >= 0) {
      routes.removeAt(i);
    }
    BackHistory.sync();
  }
}
