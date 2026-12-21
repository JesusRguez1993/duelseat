import 'package:duelseat/services/reservations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('JSON propio con hora y zona', () {
    final r = Reservations.parseJson(
        '{"reservations":[{"name":"GAMAN","at":"2027-01-04T13:30:00+01:00","people":3}]}');
    expect(r, hasLength(1));
    expect(r.first.name, 'GAMAN');
    expect(r.first.people, 3);
    expect(r.first.at.toUtc(), DateTime.utc(2027, 1, 4, 12, 30));
  });

  test('Precarga: solo las próximas, con fecha y hora', () {
    final r = Reservations.parseJson('{"items":['
        '{"name":"A","kind":"fui","date":"2026-01-29","time":"21:00"},'
        '{"name":"B","kind":"proxima","date":"2027-01-15","time":"21:30","people":4}]}');
    expect(r.map((e) => e.name), ['B']);
    expect(r.first.at, DateTime(2027, 1, 15, 21, 30));
  });

  test('ICS de confirmación con línea partida, UTC y personas', () {
    const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\n'
        'DTSTART:20270104T123000Z\r\n'
        'SUMMARY:Reserva en GAMAN de Luis\r\n  Arévalo para 3 personas\r\n'
        'LOCATION:Calle de Ferrer del Río 7\\, Madrid\r\n'
        'GEO:40.43435;-3.6723\r\n'
        'END:VEVENT\r\nEND:VCALENDAR\r\n';
    final r = Reservations.parseIcs(ics);
    expect(r, hasLength(1));
    expect(r.first.name, 'GAMAN de Luis Arévalo');
    expect(r.first.people, 3);
    expect(r.first.address, 'Calle de Ferrer del Río 7, Madrid');
    expect(r.first.lat, closeTo(40.43435, 1e-6));
    expect(r.first.at.toUtc(), DateTime.utc(2027, 1, 4, 12, 30));
  });

  test('ICS con TZID se toma como hora local; reimportar da el mismo id', () {
    const ics = 'BEGIN:VEVENT\nDTSTART;TZID=Europe/Madrid:20270115T213000\nSUMMARY:Puntarena\nEND:VEVENT\n';
    final a = Reservations.parseIcs(ics).single;
    final b = Reservations.parseIcs(ics).single;
    expect(a.at, DateTime(2027, 1, 15, 21, 30));
    expect(a.stableId, b.stableId);
    expect(a.stableId, 'puntarena_20270115_2130');
  });
}
