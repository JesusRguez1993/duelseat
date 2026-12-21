import 'dart:math' as math;

/// Posición del sol (algoritmo de la NOAA). Misma fórmula que tool/sun/solar.py.
/// Devuelve (azimut en grados desde el norte, elevación en grados).
(double, double) sunPosition(DateTime when, double lat, double lon) {
  final utc = when.toUtc();
  double rad(double d) => d * math.pi / 180;
  double deg(double r) => r * 180 / math.pi;
  final jd = utc.millisecondsSinceEpoch / 86400000.0 + 2440587.5;
  final jc = (jd - 2451545.0) / 36525.0;
  final l = (280.46646 + jc * (36000.76983 + jc * 0.0003032)) % 360;
  final m = 357.52911 + jc * (35999.05029 - 0.0001537 * jc);
  final e = 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc);
  final c = math.sin(rad(m)) * (1.914602 - jc * (0.004817 + 0.000014 * jc)) +
      math.sin(rad(2 * m)) * (0.019993 - 0.000101 * jc) +
      math.sin(rad(3 * m)) * 0.000289;
  final omega = 125.04 - 1934.136 * jc;
  final appLong = l + c - 0.00569 - 0.00478 * math.sin(rad(omega));
  final meanObliq =
      23 + (26 + ((21.448 - jc * (46.815 + jc * (0.00059 - jc * 0.001813)))) / 60) / 60;
  final obliq = meanObliq + 0.00256 * math.cos(rad(omega));
  final decl = deg(math.asin(math.sin(rad(obliq)) * math.sin(rad(appLong))));
  final y = math.pow(math.tan(rad(obliq / 2)), 2).toDouble();
  final eqTime = 4 *
      deg(y * math.sin(2 * rad(l)) -
          2 * e * math.sin(rad(m)) +
          4 * e * y * math.sin(rad(m)) * math.cos(2 * rad(l)) -
          0.5 * y * y * math.sin(4 * rad(l)) -
          1.25 * e * e * math.sin(2 * rad(m)));
  final minutes = utc.hour * 60 + utc.minute + utc.second / 60;
  final tst = (minutes + eqTime + 4 * lon) % 1440;
  final ha = tst / 4 >= 0 ? tst / 4 - 180 : tst / 4 + 180;
  final cosZen = (math.sin(rad(lat)) * math.sin(rad(decl)) +
          math.cos(rad(lat)) * math.cos(rad(decl)) * math.cos(rad(ha)))
      .clamp(-1.0, 1.0);
  final zen = deg(math.acos(cosZen));
  final elev = 90 - zen;
  final den = math.cos(rad(lat)) * math.sin(rad(zen));
  double az;
  if (den.abs() < 1e-9) {
    az = 180;
  } else {
    final a = deg(math.acos(
        (((math.sin(rad(lat)) * math.cos(rad(zen))) - math.sin(rad(decl))) / den).clamp(-1.0, 1.0)));
    az = ha > 0 ? (a + 180) % 360 : (540 - a) % 360;
  }
  return (az, elev);
}

/// ¿Da el sol en un punto con este horizonte? [horizon]: 360 valores, medio grado
/// de elevación por unidad, uno por cada grado de azimut desde el norte.
bool sunnyAt(List<int> horizon, double lat, double lon, DateTime when) {
  final (az, el) = sunPosition(when, lat, lon);
  if (el <= 0) return false;
  final h = horizon.isEmpty ? 0 : horizon[az.round() % 360] / 2;
  return el > h;
}

/// Tramos con sol de un día (hora local del dispositivo), cada 5 minutos.
List<(DateTime, DateTime)> sunIntervals(List<int> horizon, double lat, double lon, DateTime day,
    {int fromHour = 6, int toHour = 22}) {
  final res = <(DateTime, DateTime)>[];
  DateTime? start;
  for (var m = fromHour * 60; m <= toHour * 60; m += 5) {
    final t = DateTime(day.year, day.month, day.day, m ~/ 60, m % 60);
    final s = sunnyAt(horizon, lat, lon, t);
    if (s && start == null) start = t;
    if (!s && start != null) {
      res.add((start, t));
      start = null;
    }
  }
  if (start != null) res.add((start, DateTime(day.year, day.month, day.day, toHour)));
  return res;
}

String hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Resumen para una hora: ("Sol hasta las 17:40", true) o ("Sol a las 16:10", false).
(String, bool) sunSummary(List<(DateTime, DateTime)> intervals, DateTime at) {
  for (final (a, b) in intervals) {
    if (!at.isBefore(a) && at.isBefore(b)) return ('Sol hasta las ${hhmm(b)}', true);
  }
  for (final (a, _) in intervals) {
    if (a.isAfter(at)) return ('Sombra · sol a las ${hhmm(a)}', false);
  }
  return (intervals.isEmpty ? 'Sin sol directo ese día' : 'Ya no le da el sol', false);
}

/// Minutos de sol que quedan desde [at].
int sunMinutesLeft(List<(DateTime, DateTime)> intervals, DateTime at) {
  var total = 0;
  for (final (a, b) in intervals) {
    final s = a.isAfter(at) ? a : at;
    if (b.isAfter(s)) total += b.difference(s).inMinutes;
  }
  return total;
}
