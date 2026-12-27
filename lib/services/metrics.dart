import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';

/// Medición de uso propia (sin cookies ni terceros).
///
/// - activity/{uid}_{AAAA-MM-DD}: el usuario abrió la app ese día (para DAU/MAU y retención).
/// - events/{auto}: acciones clave que no se deducen de otros datos.
///
/// Los clientes solo pueden escribir; las lee y agrega un proceso diario (GitHub Actions).
class Metrics {
  Metrics._();

  static FirebaseFirestore get _fs => FirebaseFirestore.instance;
  static String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  static String? _lastActiveDay;

  static String get _platform =>
      kIsWeb ? 'web' : defaultTargetPlatform.name.toLowerCase();

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Marca al usuario como activo hoy (una escritura por día y dispositivo).
  static Future<void> markActive() async {
    final uid = _uid;
    if (uid == null) return;
    final day = _day(DateTime.now().toUtc());
    if (_lastActiveDay == day) return;
    _lastActiveDay = day;
    try {
      await _fs.collection('activity').doc('${uid}_$day').set({
        'uid': uid,
        'day': day,
        'at': FieldValue.serverTimestamp(),
        'platform': _platform,
        'build': kBuild,
      });
    } catch (_) {
      _lastActiveDay = null;
    }
  }

  /// Registra un evento. [props]: solo textos cortos y números, nada personal.
  static Future<void> log(String type, [Map<String, Object?> props = const {}]) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      await _fs.collection('events').add({
        'type': type,
        'uid': uid,
        'at': FieldValue.serverTimestamp(),
        'platform': _platform,
        'props': {
          for (final e in props.entries)
            if (e.value is num || e.value is bool)
              e.key: e.value
            else if (e.value != null)
              e.key: e.value.toString().length > 120
                  ? e.value.toString().substring(0, 120)
                  : e.value.toString(),
        },
      });
    } catch (_) {
      // La medición nunca debe romper la app.
    }
  }
}

/// Tipos de evento admitidos (deben coincidir con firestore.rules).
class Ev {
  Ev._();
  static const bookingClick = 'booking_click';
  static const voucherInterest = 'voucher_interest';
  static const joinCode = 'join_code';
  static const placeSearch = 'place_search';
  static const inviteCopy = 'invite_copy';
  static const recoAction = 'reco_action';
  static const contactClick = 'contact_click';
  static const placeView = 'place_view';
  static const inviteShare = 'invite_share';
  static const duelAction = 'duel_action';
  static const mapsClick = 'maps_click';
}
