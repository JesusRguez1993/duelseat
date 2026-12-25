import 'package:flutter/widgets.dart';

import '../utils/local_store.dart';
import 'en.dart';

/// Idiomas de la app. Los textos se escriben en español en el código y se traducen
/// buscando ese mismo texto en el diccionario del idioma (si falta, sale en español).
/// Idioma: el elegido en el perfil ('es', 'en') o, en "Automático", el del móvil.
class I18n {
  I18n._();

  static const supported = ['es', 'en'];
  static const names = {'auto': 'Automático', 'es': 'Español', 'en': 'English'};

  /// Ajuste guardado en el dispositivo: 'auto', 'es' o 'en'.
  static final setting = ValueNotifier<String>('auto');

  static String lang = 'es';

  static const _dicts = <String, Map<String, String>>{'en': kEn};

  static void init() {
    setting.value = localGet('lang') ?? 'auto';
    _resolve();
    setting.addListener(() {
      localSet('lang', setting.value);
      _resolve();
    });
  }

  static void _resolve() {
    final device = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    final want = setting.value == 'auto' ? device : setting.value;
    lang = supported.contains(want) ? want : (setting.value == 'auto' ? 'en' : 'es');
    // En "Automático", un móvil en un idioma que aún no tenemos sale en inglés, salvo
    // los idiomas de España (catalán, gallego, euskera), que salen en español.
    if (setting.value == 'auto' && ['ca', 'gl', 'eu', 'es'].contains(device)) lang = 'es';
  }

  static Locale get locale => lang == 'en' ? const Locale('en', 'GB') : const Locale('es', 'ES');
}

/// Traduce un texto escrito en español.
String tr(String es) {
  if (I18n.lang == 'es') return es;
  return I18n._dicts[I18n.lang]?[es] ?? es;
}

/// Traduce un texto con huecos {0}, {1}… y los rellena.
String trf(String es, List<Object?> args) {
  var s = tr(es);
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}
