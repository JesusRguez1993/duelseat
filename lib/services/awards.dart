import 'dart:convert';

import 'package:flutter/services.dart';

import 'places_service.dart';

/// Distinciones de las guías (Estrellas MICHELIN y Soles Guía Repsol) de los sitios del
/// catálogo. Se generan una vez al año con tool/awards y van dentro de la app.
class Awards {
  Awards._();

  static const year = 2026;
  static Map<String, List<(String, int)>> _byId = const {};
  static List<PlaceResult> _places = const [];
  static Future<void>? _loading;

  static Future<void> load() => _loading ??= () async {
        try {
          final raw = jsonDecode(await rootBundle.loadString('assets/data/awards.json')) as Map<String, dynamic>;
          final byId = <String, List<(String, int)>>{};
          final places = <PlaceResult>[];
          raw.forEach((k, v) {
            final m = v is Map ? v : {'a': v};
            byId[k] = [for (final a in (m['a'] as List)) ((a as List)[0].toString(), (a[1] as num).toInt())];
            if (m['y'] != null) {
              places.add(PlaceResult(
                osmId: 'ov/$k',
                name: m['n'].toString(),
                lat: (m['y'] as num).toDouble(),
                lng: (m['x'] as num).toDouble(),
                address: (m['ad'] ?? '').toString(),
                zone: (m['z'] ?? '').toString(),
                kind: 'restaurant',
                country: 'ES',
              ));
            }
          });
          _byId = byId;
          _places = places;
        } catch (_) {}
      }();

  /// Distinciones de un sitio (vacío si no tiene o aún no se han cargado).
  /// Acepta el id del catálogo con o sin el prefijo de la app ("ov/…").
  static List<(String, int)> of(String id) =>
      _byId[id.startsWith('ov/') ? id.substring(3) : id] ?? const [];

  /// [level]: número exacto de estrellas o soles (null = cualquiera).
  static bool has(String id, {String? guide, int? level}) =>
      of(id).any((a) => (guide == null || a.$1 == guide) && (level == null || a.$2 == level));

  /// Todos los sitios con distinción (para buscar en toda España).
  static List<PlaceResult> places() => _places;

  /// Corto para listas: "⭐⭐ MICHELIN", "☀️ Repsol".
  static String short((String, int) a) => a.$1 == 'm' ? '${'⭐' * a.$2} MICHELIN' : '${'☀️' * a.$2} Repsol';

  /// "⭐⭐ 2 Estrellas MICHELIN 2026", "☀️ 1 Sol Guía Repsol 2026".
  static String label((String, int) a) {
    final (g, n) = a;
    if (g == 'm') {
      return '${'⭐' * n} $n ${n == 1 ? 'Estrella' : 'Estrellas'} MICHELIN $year';
    }
    if (g == 'b') return '😋 Bib Gourmand $year';
    return '${'☀️' * n} $n ${n == 1 ? 'Sol' : 'Soles'} Guía Repsol $year';
  }
}
