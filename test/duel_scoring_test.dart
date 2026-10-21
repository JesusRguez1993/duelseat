import 'package:duelseat/logic/duel_scoring.dart';
import 'package:duelseat/logic/stats.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('averageOf', () {
    test('ignora los No aplica (null)', () {
      expect(averageOf([4, null, 2]), 3);
      expect(averageOf([null, null]), isNull);
      expect(averageOf(const <double?>[]), isNull);
    });
  });

  group('computeDuelResults', () {
    const cats = ['comida', 'precio'];
    const members = ['ana', 'bea'];
    final restaurants = [
      const ScoredRestaurant('r1', 'ana'),
      const ScoredRestaurant('r2', 'bea'),
    ];
    final ratings = [
      // r1 (de Ana)
      const ScoredRating('r1', 'ana', {'comida': 5, 'precio': 5}),
      const ScoredRating('r1', 'bea', {'comida': 3, 'precio': 4}),
      // r2 (de Bea)
      const ScoredRating('r2', 'ana', {'comida': 4, 'precio': null}),
      const ScoredRating('r2', 'bea', {'comida': 5, 'precio': 5}),
    ];

    final res = computeDuelResults(
      members: members,
      categoryIds: cats,
      restaurants: restaurants,
      ratings: ratings,
    );

    test('solo nota de los demás', () {
      expect(res.scores['ana']!.totalOthers, 3.5); // (3 + 4) / 2
      expect(res.scores['bea']!.totalOthers, 4.0); // solo comida 4 (precio N/A)
      expect(res.winners('others'), ['bea']);
    });

    test('incluida la nota propia', () {
      // Ana: comida (5+3)/2=4, precio (5+4)/2=4.5 -> 4.25
      expect(res.scores['ana']!.totalAll, 4.25);
      // Bea: comida (4+5)/2=4.5, precio 5 -> 4.75
      expect(res.scores['bea']!.totalAll, 4.75);
      expect(res.ranking('all'), ['bea', 'ana']);
    });

    test('ganadores por apartado y empates', () {
      expect(res.categoryWinners('comida', 'others'), ['bea']);
      expect(res.categoryWinners('precio', 'others'), ['ana']);
    });

    test('notas dadas a los demás', () {
      expect(res.scores['ana']!.givenAverage, 4); // solo r2: comida 4
      expect(res.scores['bea']!.givenAverage, 3.5); // r1: 3 y 4
      expect(res.mostGenerous(), ['ana']);
      expect(res.harshest(), ['bea']);
    });

    test('empate en el total', () {
      final tie = computeDuelResults(
        members: members,
        categoryIds: ['comida'],
        restaurants: restaurants,
        ratings: const [
          ScoredRating('r1', 'bea', {'comida': 4}),
          ScoredRating('r2', 'ana', {'comida': 4}),
        ],
      );
      expect(tie.winners('others'), ['ana', 'bea']);
    });

    test('sin notas no hay ganador', () {
      final empty = computeDuelResults(
        members: members,
        categoryIds: cats,
        restaurants: restaurants,
        ratings: const [],
      );
      expect(empty.winners('others'), isEmpty);
    });
  });

  group('countModeComplete', () {
    test('requiere propuestas y valoraciones de todos', () {
      const members = ['ana', 'bea'];
      expect(
        countModeComplete(members: members, perPerson: 1, restaurants: const [
          ScoredRestaurant('r1', 'ana', ['ana', 'bea']),
        ]),
        isFalse,
      );
      expect(
        countModeComplete(members: members, perPerson: 1, restaurants: const [
          ScoredRestaurant('r1', 'ana', ['ana', 'bea']),
          ScoredRestaurant('r2', 'bea', ['bea']),
        ]),
        isFalse,
      );
      expect(
        countModeComplete(members: members, perPerson: 1, restaurants: const [
          ScoredRestaurant('r1', 'ana', ['ana', 'bea']),
          ScoredRestaurant('r2', 'bea', ['bea', 'ana']),
        ]),
        isTrue,
      );
    });
  });
}
