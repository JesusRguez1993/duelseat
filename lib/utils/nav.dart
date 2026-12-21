import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Pestañas de la barra inferior.
class Tabs {
  Tabs._();
  static const home = 0;
  static const duels = 1;
  static const sites = 2;
  static const friends = 3;
  static const stats = 4;
}

/// Pestaña seleccionada (para saltar de una a otra desde cualquier pantalla).
final ValueNotifier<int> homeTab = ValueNotifier<int>(Tabs.home);

/// Navegador de la app, para volver al inicio al cerrar sesión.
final GlobalKey<NavigatorState> appNavigator = GlobalKey<NavigatorState>();

/// Apariencia elegida: 'system', 'light' o 'dark'.
final ValueNotifier<String> themeSetting = ValueNotifier<String>('system');
