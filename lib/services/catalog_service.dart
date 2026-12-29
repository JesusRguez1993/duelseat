import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../firebase_options.dart';
import 'places_service.dart';

/// Catálogo propio de bares y restaurantes de España.
///
/// Lo genera cada mes `.github/workflows/catalog.yml` a partir de Overture Maps
/// (datos abiertos, CDLA Permissive 2.0) y se publica como ficheros estáticos en
/// Firebase Hosting: `/catalog/latest.json` y una zona por fichero en
/// `/catalog/<versión>/t/<x>_<y>.json`. No usa Firestore, así que no gasta cuota:
/// la app descarga solo las zonas que tiene alrededor y el navegador las guarda.
class CatalogService {
  CatalogService._();

  /// Fuentes del catálogo publicado (se actualiza al cargar latest.json).
  static String attribution = 'Overture Maps Foundation';

  /// Los datos se sirven desde una web aparte (duelseat-<entorno>-data.web.app); si aún
  /// no existe, desde la propia app (como antes).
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

  /// País en el que se busca "en todo el país" (lo elige el usuario o se deduce de su zona).
  static String country = 'ES';

  static Future<_Meta?>? _meta;
  static final _tiles = <String, Future<List<PlaceResult>>>{};

  static Future<_Meta?> _loadMeta() async {
    try {
      Map? m;
      for (final base in _bases) {
        try {
          final res = await http
              .get(Uri.parse('$base/catalog/latest.json'))
              .timeout(const Duration(seconds: 8));
          if (res.statusCode != 200) continue;
          final j = jsonDecode(utf8.decode(res.bodyBytes));
          if (j is Map && j['release'] != null) {
            m = j;
            _base = base;
            break;
          }
        } catch (_) {}
      }
      if (m == null) return null;
      final attr = (m['attribution'] ?? '').toString();
      if (attr.isNotEmpty) attribution = attr.replaceFirst('Datos de lugares: ', '');
      return _Meta(
        release: m['release'].toString(),
        tile: (m['tile'] as num?)?.toDouble() ?? 0.05,
        cats: [for (final c in (m['cats'] as List? ?? const [])) c.toString()],
        kinds: [for (final c in (m['kinds'] as List? ?? const [])) c.toString()],
        count: (m['count'] as num?)?.toInt() ?? 0,
        names: (m['names'] as num?)?.toInt() ?? 0,
        cities: m['cities'] != null,
        countries: {
          if (m['countries'] is Map)
            for (final e in (m['countries'] as Map).entries)
              e.key.toString(): (
                (e.value as Map)['name']?.toString() ?? e.key.toString(),
                ((e.value as Map)['names'] as num?)?.toInt() ?? 3,
              ),
        },
      );
    } catch (_) {
      return null;
    }
  }

  static Future<_Meta?> _getMeta() {
    final f = _meta ??= _loadMeta();
    // Si falló, que lo vuelva a intentar la próxima vez.
    f.then((m) {
      if (m == null) _meta = null;
    });
    return f;
  }

  /// ¿Hay catálogo publicado? Devuelve cuántos sitios tiene (0 si no hay).
  static Future<int> available() async => (await _getMeta())?.count ?? 0;

  static Future<List<PlaceResult>> _tile(_Meta meta, int x, int y) {
    final key = '${meta.release}/${x}_$y';
    return _tiles.putIfAbsent(key, () async {
      try {
        final res = await http
            .get(Uri.parse('$_base/catalog/${meta.release}/t/${x}_$y.json'))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode != 200) return const [];
        // Las zonas sin sitios no existen y Hosting devuelve la página de la app.
        final body = utf8.decode(res.bodyBytes);
        if (!body.startsWith('{')) return const [];
        final m = jsonDecode(body) as Map;
        return [
          for (final r in (m['p'] as List? ?? const []))
            if (r is List && r.length >= 10) _place(meta, r),
        ];
      } catch (_) {
        _tiles.remove(key);
        return const [];
      }
    });
  }

  static final Map<String, Future<List<PlaceResult>>> _nameFiles = {};
  static Future<List<CityResult>>? _cities;
  static final Map<String, Future<List<CityResult>>> _countryCities = {};

  static Future<List<CityResult>> _cityFile(String url, String defaultCc) async {
    final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw Exception('cities ${res.statusCode}');
    final m = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    return [
      for (final c in (m['c'] as List))
        if (c is List && c.length >= 4)
          CityResult(c[0].toString(), (c[1] as num).toDouble(), (c[2] as num).toDouble(),
              (c[3] as num).toInt(), normalize(c[0].toString()),
              country: c.length > 4 ? c[4].toString() : defaultCc),
    ];
  }

  /// Ciudades y pueblos del catálogo que empiezan por (o contienen) lo escrito.
  static Future<List<CityResult>> searchCities(String query, {int limit = 8}) async {
    final q = normalize(query);
    if (q.length < 2) return const [];
    final meta = await _getMeta();
    if (meta == null || !meta.cities) return const [];
    List<CityResult> all;
    try {
      if (meta.perCountry) {
        // Las grandes de todos los países + todas las del país actual.
        _cities ??= _cityFile('$_base/catalog/${meta.release}/cities-all.json', 'ES');
        final cc = country;
        final mine = _countryCities[cc] ??=
            _cityFile('$_base/catalog/${meta.release}/cities/$cc.json', cc);
        final both = await Future.wait([_cities!, mine]);
        final seen = <String>{};
        all = [
          for (final c in [...both[1], ...both[0]])
            if (seen.add('${c.country}|${c.key}|${c.lat.toStringAsFixed(1)}|${c.lng.toStringAsFixed(1)}')) c,
        ]..sort((a, b) => b.count.compareTo(a.count));
      } else {
        _cities ??= _cityFile('$_base/catalog/${meta.release}/cities.json', 'ES');
        all = await _cities!;
      }
    } catch (_) {
      _cities = null;
      _countryCities.remove(country);
      return const [];
    }
    final starts = <CityResult>[], contains = <CityResult>[];
    for (final c in all) {
      if (c.key.startsWith(q)) {
        starts.add(c);
      } else if (c.key.contains(' $q') || (q.length >= 4 && c.key.contains(q))) {
        contains.add(c);
      }
    }
    // La lista ya viene de más a menos sitios.
    return [...starts, ...contains].take(limit).toList();
  }

  static const _stop = {
    'bar', 'bares', 'restaurante', 'restaurant', 'rest', 'cafe', 'cafeteria', 'the', 'los', 'las',
    'del', 'con', 'and', 'por', 'san', 'santa', 'casa',
  };

  static Future<List<PlaceResult>> _nameFile(_Meta meta, String key) {
    final k = '${meta.release}/n/$key';  // key = "<país>/<letras>" o, en el catálogo antiguo, "<letras>"
    return _nameFiles.putIfAbsent(k, () async {
      try {
        final res = await http
            .get(Uri.parse('$_base/catalog/${meta.release}/n/$key.json'))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode != 200) return const [];
        final body = utf8.decode(res.bodyBytes);
        if (!body.startsWith('{')) return const [];
        final m = jsonDecode(body) as Map;
        return [
          for (final r in (m['p'] as List? ?? const []))
            if (r is List && r.length >= 10) _place(meta, r),
        ];
      } catch (_) {
        _nameFiles.remove(k);
        rethrow;
      }
    });
  }

  /// Búsqueda en todo un país con el índice de nombres del catálogo propio
  /// (sin servicios externos). La ciudad puede ir en la búsqueda: "amor huelva".
  /// null = no se puede usar (catálogo antiguo o búsqueda sin palabras útiles).
  static Future<List<PlaceResult>?> searchSpain(String query,
          {double? lat, double? lng, int limit = 15, String? country}) =>
      searchCountry(query, country: country ?? CatalogService.country, lat: lat, lng: lng, limit: limit);

  static Future<List<PlaceResult>?> searchCountry(String query,
      {required String country, double? lat, double? lng, int limit = 15}) async {
    final meta = await _getMeta();
    if (meta == null || meta.names <= 0) return null;
    if (meta.perCountry && !meta.countries.containsKey(country)) return null;
    if (!meta.perCountry && country != 'ES') return null;
    final letters = meta.perCountry ? meta.countries[country]!.$2 : meta.names;
    final tokens = normalize(query).split(' ').where((t) => t.isNotEmpty).toList();
    final keys = tokens.where((t) => t.length >= letters && !_stop.contains(t)).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (keys.isEmpty) return null;
    final prefix = meta.perCountry ? '$country/' : '';
    final files = await Future.wait({for (final t in keys.take(3)) '$prefix${t.substring(0, letters)}'}
        .map((k) => _nameFile(meta, k)));
    // Primero, todas las palabras tal cual; si no sale nada, se toleran variantes
    // (chalaco/chalaca): se compara sin la última letra de cada palabra larga.
    for (final loose in [false, true]) {
      final hits = _matchNames(files, tokens, lat, lng, loose);
      if (hits.isNotEmpty || loose) return hits.take(limit).toList();
    }
    return const [];
  }

  static List<PlaceResult> _matchNames(List<List<PlaceResult>> files, List<String> tokens,
      double? lat, double? lng, bool loose) {
    final want = [for (final t in tokens) loose && t.length >= 5 ? t.substring(0, t.length - 1) : t];
    final seen = <String>{};
    final hits = <(PlaceResult, double)>[];
    for (final list in files) {
      for (final p in list) {
        if (!seen.add(p.osmId)) continue;
        final n = ' ${normalize(p.name)} ';
        final all = ' ${normalize('${p.name} ${p.zone} ${p.address}')} ';
        if (!want.every((t) => all.contains(' $t'))) continue;
        // Primero los que tienen más palabras de la búsqueda en el nombre; luego, los cercanos.
        final inName = want.where((t) => n.contains(' $t')).length;
        var score = (want.length - inName) * 1000.0;
        score += (lat != null && lng != null) ? _km(lat, lng, p.lat, p.lng) : p.name.length.toDouble();
        hits.add((p, score));
      }
    }
    hits.sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final h in hits) h.$1];
  }

  static const _generic = {'Restaurante', 'Bar', 'Cafetería'};

  static PlaceResult _place(_Meta meta, List r) {
    final ci = (r[4] as num).toInt();
    final ki = (r[5] as num).toInt();
    final cat = ci < meta.cats.length ? meta.cats[ci] : '';
    return PlaceResult(
      osmId: 'ov/${r[0]}',
      name: r[1].toString(),
      lat: (r[2] as num).toDouble(),
      lng: (r[3] as num).toDouble(),
      cuisine: _generic.contains(cat) ? '' : cat,
      kind: ki < meta.kinds.length ? meta.kinds[ki] : 'restaurant',
      address: r[6].toString(),
      zone: r[7].toString(),
      phone: r[8].toString(),
      website: r[9].toString(),
      country: r.length > 10 ? r[10].toString() : 'ES',
    );
  }

  /// Países del catálogo: código → nombre.
  /// El sitio del catálogo con ese id, buscándolo en las casillas de alrededor.
  static Future<PlaceResult?> byId(String id, double lat, double lng) async {
    final list = await around(lat, lng);
    for (final p in list ?? const <PlaceResult>[]) {
      if (p.osmId == id) return p;
    }
    return null;
  }

  static Future<Map<String, String>> countries() async {
    final meta = await _getMeta();
    if (meta == null || !meta.perCountry) return const {'ES': 'España'};
    return {for (final e in meta.countries.entries) e.key: e.value.$1};
  }

  /// País de un punto, según los sitios del catálogo de esa zona (el más frecuente).
  static Future<String> countryAt(double lat, double lng) async {
    final meta = await _getMeta();
    if (meta == null || !meta.perCountry) return 'ES';
    final x = (lng / meta.tile).floor(), y = (lat / meta.tile).floor();
    for (final ring in [0, 1, 3]) {
      final counts = <String, int>{};
      for (var dx = -ring; dx <= ring; dx++) {
        for (var dy = -ring; dy <= ring; dy++) {
          if (ring > 0 && dx.abs() != ring && dy.abs() != ring) continue;
          try {
            for (final p in await _tile(meta, x + dx, y + dy)) {
              counts[p.country] = (counts[p.country] ?? 0) + 1;
            }
          } catch (_) {}
        }
      }
      if (counts.isNotEmpty) {
        return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
      }
    }
    return 'ES';
  }

  static String normalize(String s) {
    const from = 'áàäâãéèëêíìïîóòöôõúùüûñçÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇ';
    const to = 'aaaaaeeeeiiiiooooouuuuncaaaaaeeeeiiiiooooouuuunc';
    final b = StringBuffer();
    for (final ch in s.split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString().toLowerCase().replaceAll(RegExp(r"[^a-z0-9]+"), ' ').trim();
  }

  static double _km(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.asin(math.sqrt(a));
  }

  /// Todos los sitios de las zonas alrededor de un punto ([rings] = 1: unos
  /// 3 km de lado; 2: unos 7 km). null si no hay catálogo.
  static Future<List<PlaceResult>?> around(double lat, double lng, {int rings = 1}) async {
    final meta = await _getMeta();
    if (meta == null) return null;
    final cx = (lng / meta.tile).floor();
    final cy = (lat / meta.tile).floor();
    final lists = await Future.wait([
      for (var dx = -rings; dx <= rings; dx++)
        for (var dy = -rings; dy <= rings; dy++) _tile(meta, cx + dx, cy + dy),
    ]);
    return [for (final l in lists) ...l];
  }

  /// Busca por nombre alrededor de un punto. Mira primero las zonas vecinas
  /// (unos 15 km) y, si hay pocos resultados, amplía a unos 25 km.
  /// Devuelve null si no hay catálogo publicado.
  static Future<List<PlaceResult>?> search(String query, double lat, double lng,
      {int limit = 15}) async {
    final meta = await _getMeta();
    if (meta == null) return null;
    final tokens = normalize(query).split(' ').where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return const [];
    final cx = (lng / meta.tile).floor();
    final cy = (lat / meta.tile).floor();
    final seen = <String>{};
    final hits = <(PlaceResult, double)>[];
    for (final ring in [1, 2]) {
      final futures = <Future<List<PlaceResult>>>[];
      for (var dx = -ring; dx <= ring; dx++) {
        for (var dy = -ring; dy <= ring; dy++) {
          if (ring == 2 && dx.abs() < 2 && dy.abs() < 2) continue;
          futures.add(_tile(meta, cx + dx, cy + dy));
        }
      }
      for (final list in await Future.wait(futures)) {
        for (final p in list) {
          if (!seen.add(p.osmId)) continue;
          final n = ' ${normalize(p.name)} ';
          if (!tokens.every((t) => n.contains(t))) continue;
          var score = _km(lat, lng, p.lat, p.lng);
          // Primero los que coinciden desde el principio de una palabra.
          if (!tokens.every((t) => n.contains(' $t'))) score += 30;
          hits.add((p, score));
        }
      }
      if (hits.length >= 5) break;
    }
    hits.sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final h in hits.take(limit)) h.$1];
  }
}

class _Meta {
  final String release;
  final double tile;
  final List<String> cats;
  final List<String> kinds;
  final int count;
  final int names; // letras del índice de nombres (0 = no hay)
  final bool cities;

  /// País → (nombre, letras de su índice de nombres). Vacío = catálogo antiguo, solo España.
  final Map<String, (String, int)> countries;
  bool get perCountry => countries.isNotEmpty;
  const _Meta({
    required this.release,
    required this.tile,
    required this.cats,
    required this.kinds,
    required this.count,
    this.names = 0,
    this.cities = false,
    this.countries = const {},
  });
}


/// Una ciudad o pueblo del catálogo (centro aproximado y nº de sitios).
class CityResult {
  final String name;
  final double lat;
  final double lng;
  final int count;
  final String key;
  final String country;
  const CityResult(this.name, this.lat, this.lng, this.count, this.key, {this.country = 'ES'});
}
