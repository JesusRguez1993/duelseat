import 'dart:math' as math;

import '../models/restaurant.dart';
import '../services/catalog_service.dart';
import '../services/places_service.dart';

/// Recomendaciones: sitios del catálogo cerca de ti que encajan con tus gustos
/// (cocinas del perfil y lo que mejor has puntuado) y que aún no tienes guardados.

/// Cocinas en inglés (OpenStreetMap) a las etiquetas del catálogo.
const _english = {
  'spanish': 'Española', 'tapas': 'Tapas', 'mediterranean': 'Mediterránea',
  'italian': 'Italiana', 'pizza': 'Pizza', 'japanese': 'Japonesa', 'sushi': 'Sushi',
  'ramen': 'Ramen', 'chinese': 'China', 'korean': 'Coreana', 'thai': 'Tailandesa',
  'indian': 'India', 'mexican': 'Mexicana', 'peruvian': 'Peruana', 'argentinian': 'Argentina',
  'argentine': 'Argentina', 'burger': 'Hamburguesas', 'steak_house': 'Carnes',
  'seafood': 'Marisco', 'lebanese': 'Libanesa', 'greek': 'Griega', 'vegetarian': 'Vegetariana',
  'vegan': 'Vegana', 'brunch': 'Brunch', 'kebab': 'Kebab', 'turkish': 'Turca',
  'french': 'Francesa', 'american': 'Americana', 'asian': 'Asiática', 'regional': 'Española',
};

/// Clave para comparar cocinas escritas de formas distintas ("Japonés" ~ "Japonesa").
String cuisineKey(String raw) {
  final t = raw.split(RegExp(r'[;,/]')).first.trim();
  final mapped = _english[t.toLowerCase().replaceAll(' ', '_')] ?? t;
  final n = CatalogService.normalize(mapped).replaceAll(' ', '');
  return n.length > 5 ? n.substring(0, 5) : n;
}

class Taste {
  /// clave de cocina -> peso (-1 a 2).
  final Map<String, double> weights;

  /// clave de cocina -> motivo legible.
  final Map<String, String> why;
  const Taste(this.weights, this.why);

  bool get isEmpty => weights.values.every((w) => w <= 0);
}

Taste buildTaste(List<String> profileCuisines, List<Restaurant> mine) {
  final w = <String, double>{};
  final why = <String, String>{};
  for (final c in profileCuisines) {
    final k = cuisineKey(c);
    if (k.isEmpty) continue;
    w[k] = (w[k] ?? 0) + 1.0;
    why[k] = 'Te gusta la cocina ${c.toLowerCase()}';
  }
  final rated = [...mine.where((r) => r.cuisine.trim().isNotEmpty && r.average != null)]
    ..sort((a, b) => b.average!.compareTo(a.average!));
  for (final r in rated) {
    final k = cuisineKey(r.cuisine);
    if (k.isEmpty) continue;
    final avg = r.average!;
    final add = avg >= 4
        ? 0.6
        : avg >= 3.5
            ? 0.3
            : avg < 2.5
                ? -0.4
                : 0.0;
    w[k] = ((w[k] ?? 0) + add + (r.favorite ? 0.5 : 0)).clamp(-1.0, 2.0);
    if (avg >= 3.5 && !why.containsKey(k)) {
      why[k] = 'Como ${r.name}, que puntuaste con ${avg.toStringAsFixed(1).replaceAll('.', ',')}';
    }
  }
  return Taste(w, why);
}

class Recommendation {
  final PlaceResult place;
  final double km;
  final double score;
  final String reason;
  const Recommendation(this.place, this.km, this.score, this.reason);
}

double distanceKm(double lat1, double lng1, double lat2, double lng2) {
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

String fmtKm(double km) => km < 1
    ? '${(km * 1000 / 50).round() * 50} m'
    : '${km.toStringAsFixed(1).replaceAll('.', ',')} km';

/// Ordena los candidatos. [cuisine] y [kind] filtran; [maxKm] limita la distancia.
List<Recommendation> recommend({
  required List<PlaceResult> candidates,
  required double lat,
  required double lng,
  required Taste taste,
  required List<Restaurant> mine,
  Set<String> hidden = const {},
  String? cuisine,
  String? kind,
  double maxKm = 2,
  int limit = 40,
}) {
  final savedIds = {for (final r in mine) if (r.osmId.isNotEmpty) r.osmId};
  final savedByName = <String, List<Restaurant>>{};
  for (final r in mine) {
    savedByName.putIfAbsent(CatalogService.normalize(r.name), () => []).add(r);
  }
  bool isSaved(PlaceResult p) {
    if (savedIds.contains(p.osmId)) return true;
    for (final r in savedByName[CatalogService.normalize(p.name)] ?? const <Restaurant>[]) {
      if (!r.hasLocation) return true;
      if (distanceKm(r.lat!, r.lng!, p.lat, p.lng) < 0.15) return true;
    }
    return false;
  }

  final scored = <Recommendation>[];
  for (final p in candidates) {
    if (hidden.contains(p.osmId) || isSaved(p)) continue;
    if (kind != null && p.kind != kind) continue;
    if (cuisine != null && p.cuisine != cuisine) continue;
    final km = distanceKm(lat, lng, p.lat, p.lng);
    if (km > maxKm) continue;
    final k = p.cuisine.isEmpty ? '' : cuisineKey(p.cuisine);
    final w = taste.weights[k] ?? 0;
    var score = 2 * w + 1.5 * math.exp(-km / 1.2);
    if (p.cuisine.isNotEmpty) score += 0.2;
    if (p.website.isNotEmpty || p.phone.isNotEmpty) score += 0.15;
    final reason = w > 0 && taste.why[k] != null
        ? taste.why[k]!
        : (p.cuisine.isNotEmpty ? 'Cocina ${p.cuisine.toLowerCase()} cerca de ti' : 'Cerca de ti');
    scored.add(Recommendation(p, km, score, reason));
  }
  scored.sort((a, b) => b.score.compareTo(a.score));

  // Variedad: no más de dos seguidas de la misma cocina (salvo si se filtra por una).
  if (cuisine != null) return scored.take(limit).toList();
  final out = <Recommendation>[];
  final used = <String, int>{};
  final rest = [...scored];
  while (out.length < limit && rest.isNotEmpty) {
    var best = 0;
    var bestScore = double.negativeInfinity;
    for (var i = 0; i < rest.length && i < 60; i++) {
      final c = rest[i].place.cuisine;
      final s = rest[i].score - 0.6 * (used[c] ?? 0);
      if (s > bestScore) {
        bestScore = s;
        best = i;
      }
    }
    final r = rest.removeAt(best);
    used[r.place.cuisine] = (used[r.place.cuisine] ?? 0) + 1;
    out.add(r);
  }
  return out;
}
