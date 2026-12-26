import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'catalog_service.dart';
import 'db.dart';
import 'location_service.dart';

/// Resultado del buscador de lugares (OpenStreetMap).
class PlaceResult {
  final String osmId; // "node/123", "way/456"…
  final String name;
  final String address;
  final String zone;
  final String cuisine;
  final String phone;
  final String website;
  final String email;
  final double lat;
  final double lng;
  final String kind;
  final String country; // código del país (ES, PT, FR…); vacío si no se sabe

  const PlaceResult({
    required this.osmId,
    required this.name,
    required this.address,
    required this.zone,
    this.cuisine = '',
    this.phone = '',
    this.website = '',
    this.email = '',
    required this.lat,
    required this.lng,
    required this.kind,
    this.country = '',
  });

  bool get isFoodPlace => const {
        'restaurant',
        'cafe',
        'bar',
        'pub',
        'fast_food',
        'food_court',
        'ice_cream',
        'biergarten',
      }.contains(kind);

  PlaceResult withDetails({String? cuisine, String? phone, String? website, String? email}) =>
      PlaceResult(
        osmId: osmId,
        name: name,
        address: address,
        zone: zone,
        cuisine: cuisine ?? this.cuisine,
        phone: phone ?? this.phone,
        website: website ?? this.website,
        email: email ?? this.email,
        lat: lat,
        lng: lng,
        kind: kind,
      );
}

/// Dónde buscar.
enum SearchArea { nearMe, spain }

/// Búsqueda gratuita sobre OpenStreetMap:
/// - Photon (komoot) para buscar: tolera errores de escritura y filtra por tipo de local.
/// - Nominatim para los detalles (teléfono, web, email, cocina) al elegir uno.
class PlacesService {
  PlacesService._();

  static DateTime _lastLookup = DateTime.fromMillisecondsSinceEpoch(0);

  static const _foodTags = [
    'amenity:restaurant',
    'amenity:cafe',
    'amenity:bar',
    'amenity:pub',
    'amenity:fast_food',
    'amenity:food_court',
    'amenity:ice_cream',
    'amenity:biergarten',
  ];

  /// Recuadro de cada país para el buscador de respaldo (Photon).
  static const _countryBbox = {
    'ES': '-18.3,27.5,4.4,43.9',
    'PT': '-31.5,32.4,-6.1,42.2',
    'FR': '-5.5,41.2,9.8,51.2',
    'DE': '5.8,47.2,15.1,55.1',
    'GB': '-8.7,49.8,1.9,60.9',
    'IT': '6.6,35.4,18.6,47.1',
    'US': '-125.0,24.4,-66.9,49.5',
  };

  static const _cuisines = {
    'spanish': 'Española',
    'regional': 'Regional',
    'tapas': 'Tapas',
    'italian': 'Italiana',
    'pizza': 'Pizza',
    'japanese': 'Japonesa',
    'sushi': 'Sushi',
    'ramen': 'Ramen',
    'chinese': 'China',
    'mexican': 'Mexicana',
    'indian': 'India',
    'thai': 'Tailandesa',
    'vietnamese': 'Vietnamita',
    'korean': 'Coreana',
    'burger': 'Hamburguesas',
    'american': 'Americana',
    'mediterranean': 'Mediterránea',
    'seafood': 'Marisco',
    'steak_house': 'Carnes',
    'french': 'Francesa',
    'greek': 'Griega',
    'peruvian': 'Peruana',
    'argentinian': 'Argentina',
    'lebanese': 'Libanesa',
    'turkish': 'Turca',
    'kebab': 'Kebab',
    'vegetarian': 'Vegetariana',
    'vegan': 'Vegana',
    'coffee_shop': 'Cafetería',
    'brunch': 'Brunch',
    'breakfast': 'Desayunos',
    'ice_cream': 'Heladería',
    'asian': 'Asiática',
    'international': 'Internacional',
  };

  static String _cuisine(String raw) => raw
      .split(';')
      .map((c) => _cuisines[c.trim()] ?? c.trim().replaceAll('_', ' '))
      .where((c) => c.isNotEmpty)
      .take(2)
      .join(', ');

  static const _osmType = {'N': 'node', 'W': 'way', 'R': 'relation'};

  /// Busca bares y restaurantes. Con [onlyFood] = false busca cualquier lugar.
  /// Las altas de la comunidad (sitios nuevos aún sin catálogo) van delante.
  static Future<List<PlaceResult>> search(String query,
      {SearchArea area = SearchArea.spain, bool onlyFood = true}) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    if (!onlyFood) return _search(q, area: area, onlyFood: false);
    final results = await Future.wait([
      _community(q).catchError((_) => const <PlaceResult>[]),
      _search(q, area: area, onlyFood: true),
    ]);
    final community = results[0];
    if (community.isEmpty) return results[1];
    // Si el catálogo ya trae el mismo sitio (mismo nombre a menos de 300 m), sobra el alta.
    bool dup(PlaceResult c) => results[1].any((p) =>
        CatalogService.normalize(p.name) == CatalogService.normalize(c.name) &&
        (c.lat == 0 || _km(p.lat, p.lng, c.lat, c.lng) < 0.3));
    return [...community.where((c) => !dup(c)), ...results[1]];
  }

  static double _km(double a, double b, double c, double d) {
    final dy = (c - a) * 111.0, dx = (d - b) * 111.0 * math.cos(a * math.pi / 180);
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Altas de la comunidad cuyo nombre o zona contiene todas las palabras buscadas.
  static Future<List<PlaceResult>> _community(String q) async {
    final words = CatalogService.normalize(q).split(' ').where((w) => w.length >= 3).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (words.isEmpty) return const [];
    final docs = await Db.communityPlaces(words.first);
    String stem(String w) => w.length >= 5 ? w.substring(0, w.length - 1) : w;
    final out = <PlaceResult>[];
    for (final d in docs) {
      final all = ' ${CatalogService.normalize('${d['name']} ${d['zone']} ${d['address']}')} ';
      if (!words.every((w) => all.contains(' ${stem(w)}'))) continue;
      out.add(PlaceResult(
        osmId: 'cp/${d['id']}',
        name: (d['name'] ?? '').toString(),
        address: (d['address'] ?? '').toString(),
        zone: (d['zone'] ?? '').toString(),
        lat: (d['lat'] as num?)?.toDouble() ?? 0,
        lng: (d['lng'] as num?)?.toDouble() ?? 0,
        kind: 'restaurant',
      ));
    }
    return out;
  }

  static Future<List<PlaceResult>> _search(String q,
      {SearchArea area = SearchArea.spain, bool onlyFood = true}) async {
    final here = LocationService.last;
    // Cerca de mí: primero el catálogo propio (sin límites de uso).
    if (area == SearchArea.nearMe && here != null && onlyFood) {
      final own = await CatalogService.search(q, here.lat, here.lng);
      if (own != null && own.isNotEmpty) return own;
    }
    final params = <String, dynamic>{
      'q': q,
      'limit': '15',
      'lang': 'default',
      if (onlyFood) 'osm_tag': _foodTags,
    };
    if (area == SearchArea.nearMe && here != null) {
      params['lat'] = '${here.lat}';
      params['lon'] = '${here.lng}';
      params['bbox'] =
          '${here.lng - 0.6},${here.lat - 0.45},${here.lng + 0.6},${here.lat + 0.45}';
    } else {
      params['bbox'] = (_countryBbox[CatalogService.country] ?? _countryBbox['ES']!);
      if (here != null) {
        params['lat'] = '${here.lat}';
        params['lon'] = '${here.lng}';
      }
    }
    // Toda España: primero nuestro índice de nombres; Photon solo de respaldo.
    List<PlaceResult>? own;
    if (area == SearchArea.spain && onlyFood) {
      try {
        own = await CatalogService.searchSpain(q, lat: here?.lat, lng: here?.lng);
      } catch (_) {}
      if (own != null && own.isNotEmpty) return own;
    }
    final uri = Uri.https('photon.komoot.io', '/api/', params);
    http.Response? res;
    for (var attempt = 0; attempt < 2 && res?.statusCode != 200; attempt++) {
      if (attempt > 0) await Future<void>.delayed(const Duration(milliseconds: 1200));
      try {
        res = await http.get(uri).timeout(const Duration(seconds: 10));
      } catch (_) {
        res = null;
      }
    }
    if (res == null || res.statusCode != 200) {
      // Si nuestro catálogo respondió (aunque sin resultados), no es un error.
      if (own != null) return own;
      throw Exception('El buscador no responde (${res?.statusCode ?? 'sin conexión'}).');
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final out = <PlaceResult>[];
    final seen = <String>{};
    for (final f in (body['features'] as List? ?? const [])) {
      if (f is! Map) continue;
      final p = Map<String, dynamic>.from((f['properties'] as Map?) ?? const {});
      final coords = ((f['geometry'] as Map?)?['coordinates'] as List?) ?? const [];
      if (coords.length < 2) continue;
      String s(String k) => (p[k] ?? '').toString();
      final name = s('name');
      if (name.isEmpty) continue;
      final type = _osmType[s('osm_type')] ?? 'node';
      final osmId = '$type/${s('osm_id')}';
      if (!seen.add(osmId)) continue;
      final city = s('city').isNotEmpty ? s('city') : s('county');
      final street = [s('street'), s('housenumber')].where((e) => e.isNotEmpty).join(' ');
      final address =
          [street, s('postcode'), city].where((e) => e.isNotEmpty).join(', ');
      final zone = [
        s('district').isNotEmpty ? s('district') : s('locality'),
        city,
      ].where((e) => e.isNotEmpty).join(', ');
      out.add(PlaceResult(
        osmId: osmId,
        name: name,
        address: address.isNotEmpty ? address : [city, s('state')].where((e) => e.isNotEmpty).join(', '),
        zone: zone,
        lat: (coords[1] as num).toDouble(),
        lng: (coords[0] as num).toDouble(),
        kind: s('osm_value'),
      ));
    }
    return out;
  }

  /// Completa teléfono, web, email y cocina con Nominatim (máx. 1 petición/s).
  static Future<PlaceResult> details(PlaceResult p) async {
    if (p.osmId.startsWith('ov/') || p.osmId.startsWith('cp/')) return p; // ya trae los datos
    final parts = p.osmId.split('/');
    if (parts.length != 2) return p;
    final letter = {'node': 'N', 'way': 'W', 'relation': 'R'}[parts[0]] ?? 'N';
    final wait = const Duration(milliseconds: 1100) - DateTime.now().difference(_lastLookup);
    if (!wait.isNegative) await Future.delayed(wait);
    _lastLookup = DateTime.now();
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/lookup', {
        'osm_ids': '$letter${parts[1]}',
        'format': 'jsonv2',
        'extratags': '1',
        'accept-language': 'es',
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return p;
      final list = jsonDecode(utf8.decode(res.bodyBytes)) as List;
      if (list.isEmpty || list.first is! Map) return p;
      final x = Map<String, dynamic>.from(((list.first as Map)['extratags'] as Map?) ?? const {});
      String s(String a, String b) =>
          (x[a] ?? x[b] ?? '').toString().split(';').first.trim();
      return p.withDetails(
        cuisine: _cuisine((x['cuisine'] ?? '').toString()),
        phone: s('phone', 'contact:phone'),
        website: s('website', 'contact:website'),
        email: s('email', 'contact:email'),
      );
    } catch (_) {
      return p;
    }
  }
}
