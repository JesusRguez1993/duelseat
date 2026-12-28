import 'dart:convert';

import 'package:flutter/services.dart';

/// Distinciones de las guías (Estrellas MICHELIN y Soles Guía Repsol) de los sitios del
/// catálogo. Se generan una vez al año con tool/awards y van dentro de la app.
class Awards {
  Awards._();

  static const year = 2026;
  static Map<String, List<(String, int)>> _byId = const {};
  static Future<void>? _loading;

  static Future<void> load() => _loading ??= () async {
        try {
          final raw = jsonDecode(await rootBundle.loadString('assets/data/awards.json')) as Map<String, dynamic>;
          _byId = raw.map((k, v) => MapEntry(k, [
                for (final a in (v as List)) ((a as List)[0].toString(), (a[1] as num).toInt()),
              ]));
        } catch (_) {}
      }();

  /// Distinciones de un sitio (vacío si no tiene o aún no se han cargado).
  /// Acepta el id del catálogo con o sin el prefijo de la app ("ov/…").
  static List<(String, int)> of(String id) =>
      _byId[id.startsWith('ov/') ? id.substring(3) : id] ?? const [];

  static bool has(String id, {String? guide}) =>
      of(id).any((a) => guide == null || a.$1 == guide);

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
