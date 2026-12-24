import 'package:duelseat/models/restaurant.dart';
import 'package:duelseat/services/db.dart';
import 'package:duelseat/utils/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Teléfono con prefijo', () {
    test('añade el del país si falta', () {
      expect(withPrefix('612 34 56 78', 'ES'), '+34 612 34 56 78');
      expect(withPrefix('212 555 0100', 'US'), '+1 212 555 0100');
    });
    test('respeta el que ya lleva', () {
      expect(withPrefix('+351 912 345 678', 'ES'), '+351 912 345 678');
      expect(withPrefix('0044 20 7946 0000', 'ES'), '+44 20 7946 0000');
    });
    test('vacío se queda vacío', () => expect(withPrefix('  ', 'ES'), ''));
    test('país desconocido usa +34', () => expect(phonePrefix('XX'), '+34'));
  });

  group('Tiempo que queda de duelo', () {
    test('pasado: espera notas', () {
      expect(fmtTimeLeft(DateTime.now().subtract(const Duration(hours: 1))), 'fecha cumplida · esperando notas');
    });
    test('días', () => expect(fmtTimeLeft(DateTime.now().add(const Duration(days: 3, hours: 1))), 'quedan 3 días'));
  });

  group('Posibles repetidos', () {
    Restaurant r(String id, String name, {double? lat, double? lng, String osm = '', List<String> not = const []}) =>
        Restaurant(id: id, name: name, lat: lat, lng: lng, osmId: osm, notSameAs: not);

    test('mismo id del catálogo', () {
      final g = Db.duplicateGroups([r('a', 'Casa Pepe', osm: 'x1'), r('b', 'Pepe Casa', osm: 'x1'), r('c', 'Otro')]);
      expect(g.length, 1);
      expect(g.first.map((e) => e.id).toSet(), {'a', 'b'});
    });
    test('mismo nombre a menos de 150 m', () {
      expect(Db.duplicateGroups([
        r('a', 'Bar Manolo', lat: 40.4168, lng: -3.7038),
        r('b', 'bar manolo', lat: 40.4170, lng: -3.7037),
      ]).length, 1);
    });
    test('mismo nombre lejos no es repetido (cadenas)', () {
      expect(Db.duplicateGroups([
        r('a', 'VIPS', lat: 40.4168, lng: -3.7038),
        r('b', 'VIPS', lat: 41.3851, lng: 2.1734),
      ]), isEmpty);
    });
    test('"No son el mismo" se respeta', () {
      expect(Db.duplicateGroups([r('a', 'Casa Pepe', osm: 'x1', not: ['b']), r('b', 'Casa Pepe', osm: 'x1')]), isEmpty);
    });
    test('sin ubicación y mismo nombre: se propone', () {
      expect(Db.duplicateGroups([r('a', 'Chalaco'), r('b', 'Chalaco')]).length, 1);
    });
  });
}
