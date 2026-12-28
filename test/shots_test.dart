// Capturas de pantallas sueltas (historia de resultados y "Tu año en DuelsEat") con datos de
// ejemplo. Solo corre con --dart-define=SHOTS=true (flujo "Capturas"); en los tests normales
// se salta. Guarda los PNG en shots/.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:duelseat/logic/duel_insights.dart';
import 'package:duelseat/logic/duel_scoring.dart';
import 'package:duelseat/models/category.dart';
import 'package:duelseat/models/food_list.dart';
import 'package:duelseat/models/restaurant.dart';
import 'package:duelseat/screens/results_story_screen.dart';
import 'package:duelseat/screens/wrapped_screen.dart';

const _shots = bool.fromEnvironment('SHOTS');

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  var any = false;
  for (final f in files) {
    final file = File(f);
    if (!file.existsSync()) continue;
    any = true;
    final bytes = await file.readAsBytes();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  if (any) await loader.load();
}

Future<void> _capture(WidgetTester tester, Widget child, String name, {double w = 360, double h = 640}) async {
  final key = GlobalKey();
  await tester.binding.setSurfaceSize(Size(w, h));
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(fontFamily: 'Sans', fontFamilyFallback: const ['Emoji']),
    home: Scaffold(
      body: Center(child: RepaintBoundary(key: key, child: SizedBox(width: w, height: h, child: child))),
    ),
  ));
  // Cargar de verdad las imágenes (el logo) antes de capturar.
  await tester.runAsync(() async {
    for (final e in tester.allElements.where((e) => e.widget is Image)) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory('shots').createSync(recursive: true);
    File('shots/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    if (!_shots) return;
    await _font('Sans', [
      '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
      '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
    ]);
    await _font('Emoji', ['/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf']);
    final root = Platform.environment['FLUTTER_ROOT'] ?? '';
    await _font('MaterialIcons', ['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  });

  testWidgets('captura: historia de resultados', (tester) async {
    const a = 'ana', b = 'bea', c = 'carlos', y = 'yo';
    const cats = [RatingCategory('comida', 'Comida'), RatingCategory('ambiente', 'Ambiente'), RatingCategory('atencion', 'Atención')];
    final duel = FoodList(
      id: 'd1',
      type: 'duel',
      name: 'Operación Croqueta',
      ownerId: y,
      memberIds: const [y, a, b, c],
      members: const {y: 'Jesús', a: 'Ana', b: 'Bea', c: 'Carlos'},
      inviteCode: 'X',
      status: 'finished',
      categories: cats,
      prize: 'Una cena pagada',
    );
    final restaurants = const [
      ScoredRestaurant('r1', y), ScoredRestaurant('r2', a), ScoredRestaurant('r3', b), ScoredRestaurant('r4', c),
    ];
    Map<String, double?> s(double v) => {'comida': v, 'ambiente': v - 0.3, 'atencion': v + 0.2};
    final ratings = [
      ScoredRating('r1', y, s(5)), ScoredRating('r1', a, s(4.6)), ScoredRating('r1', b, s(4.4)), ScoredRating('r1', c, s(4.8)),
      ScoredRating('r2', y, s(3.6)), ScoredRating('r2', a, s(4.9)), ScoredRating('r2', b, s(3.2)), ScoredRating('r2', c, s(3.9)),
      ScoredRating('r3', y, s(4.2)), ScoredRating('r3', a, s(4.0)), ScoredRating('r3', b, s(4.5)), ScoredRating('r3', c, s(2.2)),
      ScoredRating('r4', y, s(2.6)), ScoredRating('r4', a, s(3.0)), ScoredRating('r4', b, s(2.4)), ScoredRating('r4', c, s(4.1)),
    ];
    final res = computeDuelResults(
      members: duel.memberIds,
      categoryIds: cats.map((c) => c.id).toList(),
      restaurants: restaurants,
      ratings: ratings,
    );
    final ins = DuelInsights(restaurants: restaurants, ratings: ratings, players: duel.memberIds);
    final screen = ResultsStoryScreen(
      duel: duel,
      results: res,
      insights: ins,
      places: const {
        'r1': ('Casa Dani', y), 'r2': ('La Taberna de Elia', a), 'r3': ('Sushi Ito', b), 'r4': ('Bar Pepe', c),
      },
    );
    // Solo la tarjeta: se pinta la pantalla entera y se captura su RepaintBoundary interno.
    await _capture(tester, screen, 'historia-pantalla', w: 400, h: 820);
  }, skip: !_shots);

  testWidgets('captura: tu año en DuelsEat', (tester) async {
    final d = YearData(
      year: 2026,
      visits: 47,
      places: 31,
      newPlaces: 19,
      topCuisine: 'Japonesa',
      topCuisineCount: 8,
      best: const Restaurant(id: 'x', name: 'Sala de Despiece', scores: {'comida': 4.9, 'ambiente': 4.7}),
      mostRepeated: const Restaurant(id: 'y', name: 'Bar Casa Paco'),
      mostRepeatedCount: 6,
      busiestMonth: 5,
      busiestMonthCount: 9,
      avg: 3.9,
      duels: 5,
      lists: 2,
      profileEmoji: '😋',
      profileTitle: 'Buen saque, buen criterio',
    );
    await _capture(tester, WrappedSummary(d), 'tu-ano');
  }, skip: !_shots);
}
