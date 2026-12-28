import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import 'local_store.dart';

/// Enlaces de invitación: https://<app>/?unirse=CODIGO
///
/// Al abrirlo, la app guarda el código (por si antes hay que crear la cuenta) y, en
/// cuanto hay sesión, te une al duelo o la lista y lo abre.
class InviteLink {
  InviteLink._();

  static const _key = 'pendingJoin';
  static const param = 'unirse';

  // Invitar a un amigo a la app: https://<app>/?amigo=<uid>. Al entrar (o al crear la
  // cuenta) le llega a quien invitó una solicitud de amistad.
  static const _friendKey = 'pendingFriend';
  static const friendParam = 'amigo';

  static String forFriend(String uid) => '$_origin/?$friendParam=${Uri.encodeComponent(uid)}';

  static String friendMessage(String uid, String alias) =>
      '¡Vente a DuelsEat! Retémonos a ver quién elige mejor dónde comer 🍽️⚔️\n'
      'Con este enlace nos hacemos amigos directamente${alias.isEmpty ? '' : ' (soy $alias)'}:\n${forFriend(uid)}';

  /// Quien invitó (y lo borra para no repetir la solicitud).
  static String? takeFriend() {
    final c = localGet(_friendKey);
    if (c == null || c.isEmpty) return null;
    localSet(_friendKey, '');
    return c;
  }

  static String get _origin {
    if (kIsWeb) return Uri.base.origin;
    return isProd ? 'https://app.duelseat.com' : 'https://duelseat-dev.web.app';
  }

  static String forCode(String code) => '$_origin/?$param=${Uri.encodeComponent(code)}';

  /// Texto listo para WhatsApp con el enlace (y el código por si acaso).
  static String message(String code, {required bool duel, String name = ''}) {
    final what = duel ? 'mi duelo' : 'mi lista';
    final title = name.isEmpty ? '' : ' "$name"';
    return '¡Únete a $what$title en DuelsEat! 🍽️⚔️\n${forCode(code)}\n(Código: $code)';
  }

  /// Llamar al arrancar: si la dirección trae ?unirse=, se guarda para después.
  static void captureFromUrl() {
    if (!kIsWeb) return;
    final code = Uri.base.queryParameters[param]?.trim().toUpperCase();
    if (code != null && RegExp(r'^[A-Z0-9]{4,12}$').hasMatch(code)) localSet(_key, code);
    final friend = Uri.base.queryParameters[friendParam]?.trim();
    if (friend != null && RegExp(r'^[A-Za-z0-9]{10,64}$').hasMatch(friend)) localSet(_friendKey, friend);
  }

  /// Código pendiente (y lo borra para no unirse dos veces).
  static String? take() {
    final c = localGet(_key);
    if (c == null || c.isEmpty) return null;
    localSet(_key, '');
    return c;
  }
}
