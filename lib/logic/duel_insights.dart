// Datos curiosos de un duelo terminado: el mejor sitio, quién te puntuó mejor y peor,
// la mayor diferencia de opinión... Dart puro para poder probarlo.

import 'duel_scoring.dart';
import 'stats.dart';

class PlaceScore {
  final String restaurantId;
  final double average;
  final int raters;
  const PlaceScore(this.restaurantId, this.average, this.raters);
}

class RaterScore {
  final String uid;
  final double average;
  const RaterScore(this.uid, this.average);
}

class Disagreement {
  final String restaurantId;
  final String highUid;
  final double high;
  final String lowUid;
  final double low;
  const Disagreement(this.restaurantId, this.highUid, this.high, this.lowUid, this.low);
  double get gap => high - low;
}

class DuelInsights {
  final List<ScoredRestaurant> restaurants;
  final List<ScoredRating> ratings;
  final List<String> players;

  DuelInsights({required this.restaurants, required this.ratings, required this.players});

  double? _overall(ScoredRating r) => averageOf(r.scores.values);

  /// Nota media de cada sitio (todas las notas, cada una = media de sus apartados).
  List<PlaceScore> placeScores() {
    final out = <PlaceScore>[];
    for (final r in restaurants) {
      final vals = ratings
          .where((x) => x.restaurantId == r.id && players.contains(x.uid))
          .map(_overall)
          .whereType<double>()
          .toList();
      if (vals.isEmpty) continue;
      out.add(PlaceScore(r.id, vals.reduce((a, b) => a + b) / vals.length, vals.length));
    }
    out.sort((a, b) => b.average.compareTo(a.average));
    return out;
  }

  PlaceScore? best() {
    final s = placeScores();
    return s.isEmpty ? null : s.first;
  }

  PlaceScore? worst() {
    final s = placeScores();
    return s.length < 2 ? null : s.last;
  }

  /// Qué nota media puso cada uno a los sitios de [uid] (sin contar la suya), de mayor a menor.
  List<RaterScore> ratersOf(String uid) {
    final mine = {for (final r in restaurants) if (r.proposedBy == uid) r.id};
    final out = <RaterScore>[];
    for (final p in players) {
      if (p == uid) continue;
      final vals = ratings
          .where((x) => x.uid == p && mine.contains(x.restaurantId))
          .map(_overall)
          .whereType<double>()
          .toList();
      if (vals.isEmpty) continue;
      out.add(RaterScore(p, vals.reduce((a, b) => a + b) / vals.length));
    }
    out.sort((a, b) => b.average.compareTo(a.average));
    return out;
  }

  /// El sitio en el que más discreparon dos personas (al menos 1 punto de diferencia).
  Disagreement? biggestDisagreement() {
    Disagreement? best;
    for (final r in restaurants) {
      final rs = ratings.where((x) => x.restaurantId == r.id && players.contains(x.uid)).toList();
      String? hi, lo;
      double? h, l;
      for (final x in rs) {
        final v = _overall(x);
        if (v == null) continue;
        if (h == null || v > h) {
          h = v;
          hi = x.uid;
        }
        if (l == null || v < l) {
          l = v;
          lo = x.uid;
        }
      }
      if (hi == null || lo == null || hi == lo || h! - l! < 1) continue;
      final d = Disagreement(r.id, hi, h, lo, l);
      if (best == null || d.gap > best.gap) best = d;
    }
    return best;
  }

  /// Nota que cada uno se puso a sí mismo frente a la que le pusieron los demás:
  /// el más "creído" (mayor diferencia a favor de sí mismo).
  RaterScore? mostSelfConfident() {
    RaterScore? best;
    for (final p in players) {
      final mine = {for (final r in restaurants) if (r.proposedBy == p) r.id};
      final own = ratings.where((x) => x.uid == p && mine.contains(x.restaurantId)).map(_overall).whereType<double>().toList();
      final others = ratings.where((x) => x.uid != p && mine.contains(x.restaurantId) && players.contains(x.uid)).map(_overall).whereType<double>().toList();
      if (own.isEmpty || others.isEmpty) continue;
      final gap = own.reduce((a, b) => a + b) / own.length - others.reduce((a, b) => a + b) / others.length;
      if (gap >= 0.75 && (best == null || gap > best.average)) best = RaterScore(p, gap);
    }
    return best;
  }
}
