import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'db.dart';
import '../l10n/i18n.dart';

/// Notificaciones al móvil aunque la app esté cerrada (Firebase Cloud Messaging, gratis).
/// La app guarda el token del dispositivo en users/{uid}/private/push y el proceso
/// programado (cada 2 horas) envía los avisos nuevos de la campana.
class Push {
  Push._();

  static const _vapid = String.fromEnvironment('VAPID_KEY');

  /// En web hace falta la clave VAPID; en Android no.
  static bool get available => !kIsWeb || _vapid.isNotEmpty;

  static DocumentReference<Map<String, dynamic>> get _doc =>
      Db.userRef(Db.uid).collection('private').doc('push');

  /// ¿Están activadas en este dispositivo?
  static Future<bool> enabled() async {
    if (!available) return false;
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      return s.authorizationStatus == AuthorizationStatus.authorized ||
          s.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return false;
    }
  }

  /// Pide permiso y guarda el token. Devuelve un texto para el usuario.
  static Future<String> enable() async {
    if (!available) return tr('Las notificaciones aún no están disponibles en esta versión.');
    try {
      final m = FirebaseMessaging.instance;
      final s = await m.requestPermission();
      if (s.authorizationStatus == AuthorizationStatus.denied) {
        return tr('Has bloqueado las notificaciones. Actívalas en los permisos del navegador o del móvil.');
      }
      final token = await m.getToken(vapidKey: kIsWeb ? _vapid : null);
      if (token == null) return tr('No se pudo activar. Prueba de nuevo en un momento.');
      await _save(token);
      m.onTokenRefresh.listen(_save);
      return tr('Listo: te avisaremos en el móvil aunque la app esté cerrada.');
    } catch (e) {
      return trf('No se pudo activar: {0}', [e]);
    }
  }

  /// Al abrir la app, si ya dio permiso, renueva el token (cambia de vez en cuando).
  static Future<void> refresh() async {
    if (!await enabled()) return;
    try {
      final token = await FirebaseMessaging.instance.getToken(vapidKey: kIsWeb ? _vapid : null);
      if (token != null) await _save(token);
    } catch (_) {}
  }

  static Future<void> disable() async {
    try {
      final token = await FirebaseMessaging.instance.getToken(vapidKey: kIsWeb ? _vapid : null);
      if (token != null) {
        await _doc.set({'tokens': FieldValue.arrayRemove([token])}, SetOptions(merge: true));
      }
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  static Future<void> _save(String token) => _doc.set({
        'tokens': FieldValue.arrayUnion([token]),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
}
