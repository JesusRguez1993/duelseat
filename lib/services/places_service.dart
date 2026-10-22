import 'dart:convert';

import 'package:http/http.dart' as http;

import 'location_service.dart';

/// Resultado del buscador de lugares (OpenStreetMap / Nominatim).
class PlaceResult {
  final String osmId;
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

  const PlaceResult({
    required this.osmId,
    required this.name,
    required this.address,
    required this.zone,
    required this.cuisine,
    required this.phone,
    required this.website,
    required this.email,
    required this.lat,
    required this.lng,
    required this.kind,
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
}

/// Búsqueda gratuita en OpenStreetMap (Nominatim). Política de uso:
/// máximo 1 petición por segundo y sin autocompletar a cada tecla.
class PlacesService {
  PlacesService._();

  static DateTime _lastCall = DateTime.fromMillisecondsSinceEpoch(0);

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

  static Future<List<PlaceResult>> search(String query) async {
    final q = query.trim();
    if (q.length < 2) return const [];

    final wait = const Duration(milliseconds: 1100) -
        DateTime.now().difference(_lastCall);
    if (!wait.isNegative) await Future.delayed(wait);
    _lastCall = DateTime.now();

    final params = <String, String>{
      'q': q,
      'format': 'jsonv2',
      'addressdetails': '1',
      'extratags': '1',
      'namedetails': '0',
      'limit': '12',
      'accept-language': 'es',
    };
    final here = LocationService.last;
    if (here != null) {
      // Prioriza resultados cerca de ti (sin excluir los demás).
      params['viewbox'] =
          '${here.lng - 0.25},${here.lat + 0.2},${here.lng + 0.25},${here.lat - 0.2}';
    }
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', params);
    final res = await http.get(uri).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('El buscador no responde (${res.statusCode}).');
    }
    final list = jsonDecode(utf8.decode(res.bodyBytes)) as List;
    final out = <PlaceResult>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final a = Map<String, dynamic>.from((raw['address'] as Map?) ?? const {});
      final x = Map<String, dynamic>.from((raw['extratags'] as Map?) ?? const {});
      String s(Object? v) => (v ?? '').toString();
      final kind = s(raw['type']);
      final name = s(raw['name']).isNotEmpty
          ? s(raw['name'])
          : s(raw['display_name']).split(',').first;
      final street = [s(a['road']), s(a['house_number'])]
          .where((e) => e.isNotEmpty)
          .join(' ');
      final city = s(a['city']).isNotEmpty
          ? s(a['city'])
          : (s(a['town']).isNotEmpty ? s(a['town']) : s(a['village']));
      final address = [street, s(a['postcode']), city]
          .where((e) => e.isNotEmpty)
          .join(', ');
      final zone = [
        s(a['suburb']).isNotEmpty ? s(a['suburb']) : s(a['neighbourhood']),
        city,
      ].where((e) => e.isNotEmpty).join(', ');
      final lat = double.tryParse(s(raw['lat']));
      final lng = double.tryParse(s(raw['lon']));
      if (lat == null || lng == null) continue;
      out.add(PlaceResult(
        osmId: '${s(raw['osm_type'])}/${s(raw['osm_id'])}',
        name: name,
        address: address.isNotEmpty ? address : s(raw['display_name']),
        zone: zone,
        cuisine: _cuisine(s(x['cuisine'])),
        phone: s(x['phone']).isNotEmpty ? s(x['phone']) : s(x['contact:phone']),
        website:
            s(x['website']).isNotEmpty ? s(x['website']) : s(x['contact:website']),
        email: s(x['email']).isNotEmpty ? s(x['email']) : s(x['contact:email']),
        lat: lat,
        lng: lng,
        kind: kind,
      ));
    }
    // Primero bares y restaurantes.
    out.sort((a, b) => (b.isFoodPlace ? 1 : 0) - (a.isFoodPlace ? 1 : 0));
    return out;
  }
}
