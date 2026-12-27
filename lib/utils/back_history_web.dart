import 'dart:js_interop';

import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

const bool backHistorySupported = true;

/// Una entrada en el historial del navegador por cada paso al que se puede volver.
void historyPush() => web.window.history.pushState({'duelseat': true}.jsify(), '');

void historyGo(int delta) => web.window.history.go(delta);

void historyListen(void Function() onBack) {
  web.window.addEventListener('popstate', ((web.Event _) => onBack()).toJS);
}

/// Flutter, por defecto, mete en el historial una entrada "centinela" al arrancar y otra
/// tras cada Atrás, sin que la persona haya tocado nada. Chrome en Android se salta esas
/// entradas con el botón Atrás (lo hace contra webs que atrapan al usuario), así que la
/// app se cerraba. Se desactiva y el historial lo llevamos nosotros (BackHistory).
void historyDisableEngine() => setUrlStrategy(null);
