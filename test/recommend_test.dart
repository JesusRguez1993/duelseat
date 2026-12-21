import 'package:duelseat/logic/recommend.dart';
import 'package:duelseat/models/restaurant.dart';
import 'package:duelseat/services/places_service.dart';
import 'package:flutter_test/flutter_test.dart';

PlaceResult place(String id, String name, String cuisine, double lat, double lng) => PlaceResult(
      osmId: 'ov/$id',
      name: name,
      address: '',
      zone: '',
      cuisine: cuisine,
      lat: lat,
      lng: lng,
      kind: 'restaurant',
    );

void main() {
  test('cocinas escritas distinto se reconocen', () {
    expect(cuisineKey('Japonesa'), cuisineKey('japanese'));
    expect(cuisineKey('Japonés'), cuisineKey('Japonesa'));
    expect(cuisineKey('Italiana'), cuisineKey('italian;pizza'));
  });

  test('recomienda tu cocina favorita y no lo que ya tienes', () {
    const lat = 40.4168, lng = -3.7038;
    final mine = [
      const Restaurant(id: 'a', name: 'Ramen Uno', lat: 40.4170, lng: -3.7040, osmId: 'ov/1'),
    ];
    final cands = [
      place('1', 'Ramen Uno', 'Japonesa', 40.4170, -3.7040),
      place('2', 'Sushi Dos', 'Japonesa', 40.4200, -3.7000),
      place('3', 'Tasca Tres', 'Tapas', 40.4169, -3.7039),
      place('4', 'Lejos', 'Japonesa', 40.6, -3.7),
    ];
    final taste = buildTaste(['Japonesa'], mine);
    final recs = recommend(
        candidates: cands, lat: lat, lng: lng, taste: taste, mine: mine, maxKm: 1.5);
    expect(recs.map((r) => r.place.name), ['Sushi Dos', 'Tasca Tres']);
    expect(recs.first.reason, contains('japonesa'));
  });

  test('lo que ocultas no vuelve a salir', () {
    final cands = [place('9', 'Bar', '', 40.0, -3.0)];
    final recs = recommend(
        candidates: cands,
        lat: 40.0,
        lng: -3.0,
        taste: buildTaste(const [], const []),
        mine: const [],
        hidden: {'ov/9'});
    expect(recs, isEmpty);
  });

  test('historial: una nota por día y la evolución', () {
    final r = Restaurant(id: 'x', name: 'X', visitDates: [DateTime(2026, 1, 1), DateTime(2026, 6, 1)],
        status: 'visited', history: [
      RatingEntry(date: DateTime(2026, 1, 1), scores: const {'comida': 3}),
      RatingEntry(date: DateTime(2026, 6, 1), scores: const {'comida': 4}),
      RatingEntry(date: DateTime(2026, 6, 1, 20), scores: const {'comida': 4.5}),
    ]);
    expect(r.timeline.length, 2);
    expect(r.timeline.last.average, 4.5);
  });
}
