import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../firebase_options.dart';
import '../logic/sun.dart' as sun;
import '../l10n/i18n.dart';

/// Terraza del censo con su horizonte (alturas de los edificios de alrededor).
class Terrace {
  final String id;
  final String name;
  final double lat;
  final double lng;
  final List<int> horizon;
  final String catalogId;
  final String address;
  final int tables;
  final String location;
  final String closeWeek;
  final String closeWeekend;
  final String season;

  /// Equipamiento (censo de Madrid): S sombrillas, T toldos, E estufas, N nebulizadores,
  /// C cerramiento.
  final String equipment;

  /// Sitio del catálogo sin terraza confirmada: es el sol que da en su puerta.
  final bool unconfirmed;

  /// Copas de árboles cercanos (mismo formato que [horizon]); vacío si no hay.
  final List<int> treeHorizon;

  const Terrace({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.horizon,
    this.catalogId = '',
    this.address = '',
    this.tables = 0,
    this.location = '',
    this.closeWeek = '',
    this.closeWeekend = '',
    this.season = '',
    this.equipment = '',
    this.unconfirmed = false,
    this.treeHorizon = const [],
    this.horizon2 = const [],
    this.treeHorizon2 = const [],
  });

  /// Local en esquina: horizonte de la otra fachada (vacío si no hace esquina).
  final List<int> horizon2;
  final List<int> treeHorizon2;

  bool get hasTrees => treeHorizon.isNotEmpty || treeHorizon2.isNotEmpty;
  bool get isCorner => horizon2.length == horizon.length && horizon2.isNotEmpty;

  static List<int> _max(List<int> a, List<int> b) =>
      b.length != a.length ? a : [for (var i = 0; i < a.length; i++) a[i] > b[i] ? a[i] : b[i]];
  static List<int> _min(List<int> a, List<int> b) =>
      b.length != a.length ? a : [for (var i = 0; i < a.length; i++) a[i] < b[i] ? a[i] : b[i]];

  /// Horizonte de un lado (0 o 1), con o sin árboles.
  List<int> side(int s, {bool trees = false}) {
    final h = s == 0 ? horizon : horizon2;
    final t = s == 0 ? treeHorizon : treeHorizon2;
    return trees ? _max(h, t) : h;
  }

  /// En esquina hay sol si da en cualquiera de las dos fachadas.
  List<int> _effective({bool trees = false}) =>
      isCorner ? _min(side(0, trees: trees), side(1, trees: trees)) : side(0, trees: trees);

  bool get hasShade => equipment.contains('S') || equipment.contains('T') || equipment.contains('C');

  /// Etiquetas legibles del equipamiento.
  List<String> get equipmentLabels => [
        if (equipment.contains('S')) tr('⛱️ Sombrillas'),
        if (equipment.contains('T')) tr('🎪 Toldo'),
        if (equipment.contains('C')) tr('🏠 Cerramiento'),
        if (equipment.contains('E')) tr('🔥 Estufas'),
        if (equipment.contains('N')) tr('💦 Nebulizadores'),
        if (hasTrees) tr('🌳 Árboles cerca'),
        if (isCorner) tr('↱ Esquina'),
      ];

  /// Nombre para mostrar (algunas terrazas no tienen rótulo en el censo).
  String get displayName => name.trim().isNotEmpty
      ? name
      : (address.trim().isNotEmpty ? 'Terraza en $address' : tr('Terraza sin nombre'));

  /// Las terrazas sin nombre ni dirección no se enseñan (no sabrías cuál es).
  bool get showable => name.trim().isNotEmpty || address.trim().isNotEmpty;

  /// Id del sitio del catálogo con el formato de la app ('ov/…'), o ''.
  String get placeId => catalogId.isEmpty ? '' : 'ov/$catalogId';

  bool sunnyAt(DateTime t) => sun.sunnyAt(_effective(), lat, lng, t);

  List<(DateTime, DateTime)> intervals(DateTime day, {bool trees = false}) =>
      sun.sunIntervals(_effective(trees: trees), lat, lng, day);

  /// Tramos de sol de un lado concreto de la esquina.
  List<(DateTime, DateTime)> sideIntervals(int s, DateTime day, {bool trees = false}) =>
      sun.sunIntervals(side(s, trees: trees), lat, lng, day);
}

/// Datos de sol en terrazas (España), publicados como ficheros en Hosting por
/// `.github/workflows/sun.yml`. No usa Firestore.
class SunService {
  SunService._();

  static String attribution =
      'Terrazas: Ayuntamiento de Madrid (CC BY 4.0) · Edificios: Dirección General del Catastro';

  /// Los datos se sirven desde la web de datos; si aún no existe, desde la propia app.
  static String get _dataBase =>
      kEnv == 'prod' ? 'https://duelseat-prod-data.web.app' : 'https://duelseat-dev-data.web.app';
  /// En producción, primero el dominio propio con la caché de Cloudflare delante
  /// (así un pico de visitas no agota la cuota gratuita de Hosting).
  static List<String> get _bases => [
        if (kEnv == 'prod') 'https://data.duelseat.com',
        _dataBase,
        _appBase,
      ];
  static String get _appBase {
    if (kIsWeb) return Uri.base.origin;
    return kEnv == 'prod' ? 'https://duelseat-prod.web.app' : 'https://duelseat-dev.web.app';
  }

  static String _base = _dataBase;

  static Future<(String, double)?>? _meta;
  static final _tiles = <String, Future<List<Terrace>>>{};

  static Future<(String, double)?> _loadMeta() async {
    try {
      Map? m;
      for (final base in _bases) {
        try {
          final res = await http.get(Uri.parse('$base/sun/latest.json')).timeout(const Duration(seconds: 8));
          if (res.statusCode != 200 || !res.body.trimLeft().startsWith('{')) continue;
          m = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
          _base = base;
          break;
        } catch (_) {}
      }
      if (m == null) return null;
      final a = (m['attribution'] ?? '').toString();
      if (a.isNotEmpty) attribution = a;
      return (m['version'].toString(), (m['tile'] as num?)?.toDouble() ?? 0.02);
    } catch (_) {
      return null;
    }
  }

  static Future<(String, double)?> _getMeta() {
    final f = _meta ??= _loadMeta();
    f.then((m) {
      if (m == null) _meta = null;
    });
    return f;
  }

  static Future<List<Terrace>> _tile(String version, int x, int y) {
    final key = '$version/${x}_$y';
    return _tiles.putIfAbsent(key, () async {
      try {
        final res = await http
            .get(Uri.parse('$_base/sun/$version/t/${x}_$y.json'))
            .timeout(const Duration(seconds: 12));
        final body = utf8.decode(res.bodyBytes);
        if (res.statusCode != 200 || !body.startsWith('{')) return const [];
        final m = jsonDecode(body) as Map;
        return [
          for (final r in (m['p'] as List? ?? const []))
            if (r is List && r.length >= 12)
              Terrace(
                id: r[0].toString(),
                name: r[1].toString(),
                lat: (r[2] as num).toDouble(),
                lng: (r[3] as num).toDouble(),
                horizon: base64Decode(r[4].toString()),
                catalogId: r[5].toString(),
                address: r[6].toString(),
                tables: (r[7] as num?)?.toInt() ?? 0,
                location: r[8].toString(),
                closeWeek: r[9].toString(),
                closeWeekend: r[10].toString(),
                season: r[11].toString(),
                equipment: r.length > 12 ? r[12].toString() : '',
                unconfirmed: r.length > 13 && r[13] == 1,
                treeHorizon: r.length > 14 && r[14].toString().isNotEmpty
                    ? base64Decode(r[14].toString())
                    : const [],
                horizon2: r.length > 15 && r[15].toString().isNotEmpty
                    ? base64Decode(r[15].toString())
                    : const [],
                treeHorizon2: r.length > 16 && r[16].toString().isNotEmpty
                    ? base64Decode(r[16].toString())
                    : const [],
              ),
        ];
      } catch (_) {
        _tiles.remove(key);
        return const [];
      }
    });
  }

  /// Terrazas de las zonas alrededor de un punto (null si no hay datos publicados).
  static Future<List<Terrace>?> around(double lat, double lng, {int rings = 1}) async {
    final meta = await _getMeta();
    if (meta == null) return null;
    final (version, tile) = meta;
    final cx = (lng / tile).floor();
    final cy = (lat / tile).floor();
    final lists = await Future.wait([
      for (var dx = -rings; dx <= rings; dx++)
        for (var dy = -rings; dy <= rings; dy++) _tile(version, cx + dx, cy + dy),
    ]);
    return [for (final l in lists) ...l.where((t) => t.showable)];
  }

  /// Terrazas indexadas por el id del sitio del catálogo ('ov/…').
  static Map<String, Terrace> byPlace(List<Terrace> list) =>
      {for (final t in list) if (t.placeId.isNotEmpty) t.placeId: t};
}
