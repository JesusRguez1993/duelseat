"""Posición del sol (algoritmo de la NOAA). Misma fórmula que lib/logic/sun.dart."""
import math
from datetime import datetime, timezone


def sun_position(when: datetime, lat: float, lon: float):
    """Devuelve (azimut en grados desde el norte, elevación en grados) para un instante UTC."""
    if when.tzinfo is None:
        when = when.replace(tzinfo=timezone.utc)
    when = when.astimezone(timezone.utc)
    jd = when.timestamp() / 86400.0 + 2440587.5
    jc = (jd - 2451545.0) / 36525.0
    L = (280.46646 + jc * (36000.76983 + jc * 0.0003032)) % 360
    M = 357.52911 + jc * (35999.05029 - 0.0001537 * jc)
    e = 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc)
    r = math.radians
    C = (math.sin(r(M)) * (1.914602 - jc * (0.004817 + 0.000014 * jc))
         + math.sin(r(2 * M)) * (0.019993 - 0.000101 * jc)
         + math.sin(r(3 * M)) * 0.000289)
    true_long = L + C
    omega = 125.04 - 1934.136 * jc
    app_long = true_long - 0.00569 - 0.00478 * math.sin(r(omega))
    mean_obliq = 23 + (26 + ((21.448 - jc * (46.815 + jc * (0.00059 - jc * 0.001813)))) / 60) / 60
    obliq = mean_obliq + 0.00256 * math.cos(r(omega))
    decl = math.degrees(math.asin(math.sin(r(obliq)) * math.sin(r(app_long))))
    y = math.tan(r(obliq / 2)) ** 2
    eq_time = 4 * math.degrees(
        y * math.sin(2 * r(L)) - 2 * e * math.sin(r(M)) + 4 * e * y * math.sin(r(M)) * math.cos(2 * r(L))
        - 0.5 * y * y * math.sin(4 * r(L)) - 1.25 * e * e * math.sin(2 * r(M)))
    minutes = when.hour * 60 + when.minute + when.second / 60
    tst = (minutes + eq_time + 4 * lon) % 1440
    ha = tst / 4 - 180 if tst / 4 >= 0 else tst / 4 + 180
    cos_zen = (math.sin(r(lat)) * math.sin(r(decl))
               + math.cos(r(lat)) * math.cos(r(decl)) * math.cos(r(ha)))
    zen = math.degrees(math.acos(max(-1.0, min(1.0, cos_zen))))
    elev = 90 - zen
    denom = math.cos(r(lat)) * math.sin(r(zen))
    if abs(denom) < 1e-9:
        az = 180.0
    else:
        a = math.degrees(math.acos(max(-1.0, min(1.0, ((math.sin(r(lat)) * math.cos(r(zen))) - math.sin(r(decl))) / denom))))
        az = (a + 180) % 360 if ha > 0 else (540 - a) % 360
    return az, elev
