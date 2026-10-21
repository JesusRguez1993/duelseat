// Cálculo de resultados de un duelo. Dart puro (sin Firebase) para poder testearlo.
//
// Para cada participante P y cada uno de sus restaurantes propuestos:
//   1. Nota del restaurante en un apartado = media de las notas de los que lo
//      valoraron (sin contar "No aplica").
//      - Modo 'all': cuentan todos, también P.
//      - Modo 'others': no cuenta la nota que P puso a su propio restaurante.
//   2. Nota global del restaurante = media de sus apartados.
// Nota de P en un apartado = media de ese apartado en sus restaurantes.
// Nota total de P = media de las notas globales de sus restaurantes
// (cada restaurante pesa igual).

import 'stats.dart';

class ScoredRestaurant {
  final String id;
  final String proposedBy;
  final List<String> ratedBy;
  const ScoredRestaurant(this.id, this.proposedBy, [this.ratedBy = const []]);
}

class ScoredRating {
  final String restaurantId;
  final String uid;
  final Map<String, double?> scores;
  const ScoredRating(this.restaurantId, this.uid, this.scores);
}

class ParticipantScore {
  final String uid;
  final int restaurants;
  final Map<String, double?> categoryAll;
  final Map<String, double?> categoryOthers;
  final double? totalAll;
  final double? totalOthers;

  /// Media de las notas que P ha puesto a restaurantes de los demás.
  final double? givenAverage;

  const ParticipantScore({
    required this.uid,
    required this.restaurants,
    required this.categoryAll,
    required this.categoryOthers,
    required this.totalAll,
    required this.totalOthers,
    required this.givenAverage,
  });

  double? total(String winBy) => winBy == 'all' ? totalAll : totalOthers;

  double? category(String categoryId, String winBy) =>
      (winBy == 'all' ? categoryAll : categoryOthers)[categoryId];
}

class DuelResults {
  final List<String> members;
  final Map<String, ParticipantScore> scores;

  const DuelResults(this.members, this.scores);

  /// Participantes ordenados de mejor a peor (los que no tienen nota, al final).
  List<String> ranking(String winBy) {
    final list = [...members];
    list.sort((a, b) {
      final va = scores[a]?.total(winBy);
      final vb = scores[b]?.total(winBy);
      if (va == null && vb == null) return 0;
      if (va == null) return 1;
      if (vb == null) return -1;
      return vb.compareTo(va);
    });
    return list;
  }

  List<String> winners(String winBy) =>
      topOf(members, (u) => scores[u]?.total(winBy));

  List<String> categoryWinners(String categoryId, String winBy) =>
      topOf(members, (u) => scores[u]?.category(categoryId, winBy));

  List<String> mostGenerous() =>
      topOf(members, (u) => scores[u]?.givenAverage);

  List<String> harshest() => topOf(members, (u) {
        final g = scores[u]?.givenAverage;
        return g == null ? null : -g;
      });
}

const double _eps = 1e-9;

/// Devuelve los que tienen el valor máximo (varios si hay empate).
List<String> topOf(Iterable<String> ids, double? Function(String) valueOf) {
  double? best;
  final out = <String>[];
  for (final id in ids) {
    final v = valueOf(id);
    if (v == null) continue;
    if (best == null || v > best + _eps) {
      best = v;
      out
        ..clear()
        ..add(id);
    } else if ((v - best).abs() <= _eps) {
      out.add(id);
    }
  }
  return out;
}

class _Aggregate {
  final Map<String, double?> categories;
  final double? total;
  const _Aggregate(this.categories, this.total);
}

DuelResults computeDuelResults({
  required List<String> members,
  required List<String> categoryIds,
  required List<ScoredRestaurant> restaurants,
  required List<ScoredRating> ratings,
}) {
  final proposerOf = {for (final r in restaurants) r.id: r.proposedBy};
  final byRestaurant = <String, List<ScoredRating>>{};
  for (final r in ratings) {
    if (!proposerOf.containsKey(r.restaurantId)) continue;
    byRestaurant.putIfAbsent(r.restaurantId, () => []).add(r);
  }

  _Aggregate aggregate(String uid, List<ScoredRestaurant> mine, bool includeOwn) {
    final perCategory = {for (final c in categoryIds) c: <double>[]};
    final overall = <double>[];
    for (final r in mine) {
      final raters = (byRestaurant[r.id] ?? const <ScoredRating>[])
          .where((x) => includeOwn || x.uid != uid)
          .toList();
      final catValues = <String, double?>{};
      for (final c in categoryIds) {
        final v = averageOf(raters.map((x) => x.scores[c]));
        catValues[c] = v;
        if (v != null) perCategory[c]!.add(v);
      }
      final o = averageOf(catValues.values);
      if (o != null) overall.add(o);
    }
    return _Aggregate(
      {for (final c in categoryIds) c: averageOf(perCategory[c]!)},
      averageOf(overall),
    );
  }

  final result = <String, ParticipantScore>{};
  for (final uid in members) {
    final mine = restaurants.where((r) => r.proposedBy == uid).toList();
    final all = aggregate(uid, mine, true);
    final others = aggregate(uid, mine, false);

    final given = <double?>[];
    for (final r in ratings) {
      if (r.uid != uid) continue;
      final proposer = proposerOf[r.restaurantId];
      if (proposer == null || proposer == uid) continue;
      for (final c in categoryIds) {
        given.add(r.scores[c]);
      }
    }

    result[uid] = ParticipantScore(
      uid: uid,
      restaurants: mine.length,
      categoryAll: all.categories,
      categoryOthers: others.categories,
      totalAll: all.total,
      totalOthers: others.total,
      givenAverage: averageOf(given),
    );
  }
  return DuelResults(members, result);
}

/// Duelo por número: termina cuando todos han propuesto `perPerson`
/// restaurantes y todos los restaurantes están valorados por todos.
bool countModeComplete({
  required List<String> members,
  required int perPerson,
  required List<ScoredRestaurant> restaurants,
}) {
  if (members.isEmpty || restaurants.isEmpty) return false;
  for (final m in members) {
    final proposed = restaurants.where((r) => r.proposedBy == m).length;
    if (proposed < perPerson) return false;
  }
  for (final r in restaurants) {
    for (final m in members) {
      if (!r.ratedBy.contains(m)) return false;
    }
  }
  return true;
}
