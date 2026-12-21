import 'package:duelseat/logic/sun.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('posición del sol en Madrid coincide con la NOAA', () {
    final (az, el) = sunPosition(DateTime.utc(2026, 6, 21, 12, 15), 40.4168, -3.7038);
    expect(az, closeTo(178.7, 0.3));
    expect(el, closeTo(73.0, 0.3));
    final (az2, el2) = sunPosition(DateTime.utc(2026, 3, 20, 7), 40.4168, -3.7038);
    expect(az2, closeTo(96.2, 0.3));
    expect(el2, closeTo(7.1, 0.3));
  });

  test('un edificio alto al sur tapa el sol de mediodía en invierno', () {
    final h = List<int>.filled(360, 0);
    for (var a = 135; a <= 225; a++) {
      h[a] = 120; // 60 grados
    }
    final noon = DateTime.utc(2026, 12, 21, 12, 15);
    expect(sunnyAt(h, 40.4168, -3.7038, noon), isFalse);
    expect(sunnyAt(List<int>.filled(360, 0), 40.4168, -3.7038, noon), isTrue);
    final iv = sunIntervals(List<int>.filled(360, 0), 40.4168, -3.7038, DateTime(2026, 12, 21));
    expect(iv, isNotEmpty);
  });
}
