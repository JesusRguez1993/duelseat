"""Paso 3 del sol en terrazas: une las provincias, enlaza con el catálogo y escribe los ficheros.

Salida: out/sun/latest.json, out/sun/<versión>/t/<x>_<y>.json y out/sun_report.md.
"""
import datetime as dt
import glob
import json
import math
import os
import re
import sys
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(__file__))
from solar import sun_position  # noqa: E402
from sunlib import (NO_CATASTRO, PROVINCES, TILE, dist_m, is_generic_name, name_match_ok,  # noqa: E402
                    name_score, same_street_number)

VERSION = dt.date.today().strftime("%Y-%m-%d")
P = json.load(open("plan.json", encoding="utf-8"))
stats = {k: Counter(v) for k, v in P["stats"].items()}

items, errors = [], []
started, finished = Counter(), Counter()
for f in sorted(glob.glob("results/**/results_*.jsonl", recursive=True) + glob.glob("results_*.jsonl")):
    for line in open(f, encoding="utf-8"):
        r = json.loads(line)
        if "started" in r:
            started[r["started"]] += 1
            continue
        if "finished" in r or "retry" in r:
            finished[r.get("finished", r.get("retry"))] += 1
            continue
        if "error" in r:
            errors.append(r)
            stats.setdefault(r["prov"], Counter())["error de cálculo"] += r["n"]
        else:
            items.append(r)
# Reutilizadas de la versión anterior (mismo sitio, calculadas con el método actual).
items += P.get("reuse", [])
print(f"Reutilizadas de la versión anterior: {len(P.get('reuse', [])):,}")
seen = set()
items = [r for r in items if not (r["id"] in seen or seen.add(r["id"]))]

for r in items:
    if r["ine"]:
        stats.setdefault(r["ine"][:2], Counter())["calculadas"] += 1

# ------------------------------------------------------- Enlace con el catálogo
cat_dirs = sorted(glob.glob("catalog/*/t"))
if not cat_dirs:
    # Sin catálogo las terrazas quedan sin enlazar a sus restaurantes: no se publica nada.
    print("::error::No está el catálogo de restaurantes: se para sin publicar.")
    sys.exit(1)
cache = {}


def tile_places(k):
    if k not in cache:
        x, y = map(int, k.split("_"))
        ps = []
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                p = f"{cat_dirs[-1]}/{x + dx}_{y + dy}.json"
                if os.path.exists(p):
                    ps.extend(json.load(open(p, encoding="utf-8"))["p"])
        cache[k] = ps
    return cache[k]


# Parejas revisadas a mano (hoja "Terrazas: ¿es el mismo sitio?"): terraza,catálogo,si|no.
MANUAL_YES, MANUAL_NO = {}, set()
if os.path.exists("tool/sun/data/manual_links.csv"):
    import csv
    for row in csv.DictReader(open("tool/sun/data/manual_links.csv", encoding="utf-8")):
        if row["decision"].strip().lower() in ("si", "sí"):
            MANUAL_YES[row["terraza"]] = row["catalogo"]
        else:
            MANUAL_NO.add((row["terraza"], row["catalogo"]))
    print(f"Parejas revisadas a mano: {len(MANUAL_YES)} sí, {len(MANUAL_NO)} no")


def link(r):
    """Enlaza una terraza con su sitio del catálogo (r["cat"]). Las que ya lo tienen se dejan."""
    if str(r["id"]) in MANUAL_YES:
        r["cat"] = MANUAL_YES[str(r["id"])]
        return
    if r.get("cat"):
        if (str(r["id"]), r["cat"]) in MANUAL_NO:
            r["cat"] = ""  # alguien dijo que no es ese sitio: no se vuelve a enlazar con él
        return
    r["cat"] = ""
    k = f"{math.floor(r['lon'] / TILE)}_{math.floor(r['lat'] / TILE)}"
    if not r["name"]:
        # Terraza sin nombre: el sitio del catálogo pegado a ella. OpenStreetMap ≤ 20 m.
        # Barcelona (el censo no trae el nombre y la terraza está en la acera o la calzada,
        # a veces a 20-30 m de la fachada): hasta 35 m, prefiriendo el del mismo número de portal.
        near = sorted(((dist_m(r["lat"], r["lon"], p[2], p[3]), p) for p in tile_places(k)),
                      key=lambda t: t[0])
        pick_p = None
        if r["src"] == "barcelona":
            num = re.findall(r"\d+", r.get("addr") or "")
            num = num[0] if num else None
            close = [t for t in near if t[0] <= 35]
            same = [t for t in close if num and num in re.findall(r"\d+", str(t[1][6] if len(t[1]) > 6 else ""))]
            pick_p = (same or [t for t in close if t[0] <= 25] or [None])[0]
        elif near and near[0][0] <= 20:
            pick_p = near[0]
        if pick_p:
            r["cat"], r["name"] = pick_p[1][0], pick_p[1][1]
        return
    # Con nombre: el que más se parece, admitiendo más distancia cuanto más se parece
    # (una terraza del censo puede estar a 50-90 m de donde el catálogo pone el local).
    best, best_s = None, -1.0
    for p in tile_places(k):
        d = dist_m(r["lat"], r["lon"], p[2], p[3])
        if d > 100:
            continue
        if (str(r["id"]), p[0]) in MANUAL_NO:
            continue
        s = name_score(r["name"], p[1])
        if not name_match_ok(s, d):
            continue
        if s - d / 400 > best_s:
            best, best_s = p, s - d / 400
    if best is not None:
        r["cat"], r["cat_name"] = best[0], best[1]
        return
    # Nombre genérico del censo ("Bar Restaurante"): el único sitio del catálogo en el mismo
    # portal (misma calle y número) a menos de 60 m.
    if is_generic_name(r["name"]) and r.get("addr"):
        same = [p for p in tile_places(k) if len(p) > 6 and p[6] and (str(r["id"]), p[0]) not in MANUAL_NO
                and dist_m(r["lat"], r["lon"], p[2], p[3]) <= 60 and same_street_number(r["addr"], p[6])]
        if len(same) == 1:
            r["cat"], r["name"] = same[0][0], same[0][1]  # mejor el nombre del sitio que "Bar"


for r in items:  # antes de conservar lo anterior: las de Barcelona toman aquí su nombre
    link(r)

# Datos de la versión anterior que no se han vuelto a calcular:
# - municipio recalculado sin errores → se sustituye entero (lo anterior se descarta);
# - municipio con error (p. ej. el Catastro cortó a mitad) → se conserva lo anterior que no
#   tenga ya una terraza nueva a menos de 25 m (así nunca se pierde lo que había);
# - municipio no recalculado → se conserva si es una repetición parcial o si su censo no se
#   pudo leer (keep_prefixes); en una vuelta completa, si ya no sale en ninguna fuente, se quita.
kept_previous = 0
KEEP = tuple(P.get("keep_prefixes", []))
PARTIAL = bool(os.environ.get("ONLY_PROVINCES", "").strip())
prev_ine = P.get("prev_ine", {})
computed = set(P.get("computed", []))
rerun = {m["ine"] for k, ms in P["plan"].items() if k in computed for m in ms if m.get("ine")}
failed = {e.get("ine") for e in errors if e.get("ine")} | {k for k, n in started.items() if n > finished[k]}
new_grid = defaultdict(list)
for r in items:
    if not (r["name"] or "").strip():
        continue  # las nuevas sin nombre se descartan después: no tapan a las anteriores
    new_grid[(round(r["lat"] / 0.001), round(r["lon"] / 0.001))].append((r["lat"], r["lon"]))


def near_new(lat, lon):
    gy, gx = round(lat / 0.001), round(lon / 0.001)
    return any(dist_m(lat, lon, a, b) < 25 for dy in (-1, 0, 1) for dx in (-1, 0, 1)
               for a, b in new_grid.get((gy + dy, gx + dx), ()))


SRC = {"M": "madrid", "B": "barcelona", "O": "osm", "C": "catalogo"}
for f in glob.glob("previous/sun/*/t/*.json"):
    for row in json.load(open(f, encoding="utf-8"))["p"]:
        rid = str(row[0])
        if rid in seen:
            continue
        ine = prev_ine.get(rid, "")
        if KEEP and rid.startswith(KEEP):
            keep = not near_new(row[2], row[3])        # censo que no se pudo leer
        elif ine in failed:
            keep = not near_new(row[2], row[3])        # municipio a medias
        elif ine in rerun:
            keep = False                               # recalculado entero
        else:
            keep = PARTIAL                             # no recalculado
        if not keep:
            continue
        seen.add(rid)
        items.append({
            "id": row[0], "name": row[1], "lat": row[2], "lon": row[3], "hz": row[4], "cat": row[5],
            "addr": row[6], "mesas": row[7], "ubic": row[8], "close": row[9], "close_vs": row[10],
            "season": row[11], "eq": row[12] if len(row) > 12 else "", "u": row[13] if len(row) > 13 else 0,
            "tz": row[14] if len(row) > 14 else "", "hz2": row[15] if len(row) > 15 else "",
            "tz2": row[16] if len(row) > 16 else "", "mv": row[17] if len(row) > 17 else 0,
            "src": SRC.get(rid[:1], "osm"), "ine": "", "how": "anterior", "_prev": True,
        })
        kept_previous += 1
print(f"Conservadas de la versión anterior: {kept_previous:,} · municipios recalculados: {len(rerun):,} · con error: {len(failed):,}")

# Enlace con el catálogo de todas, también las reutilizadas y las conservadas que no lo tenían
# (el catálogo cambia y el emparejamiento mejora: así se aprovecha en cada vuelta).
before = sum(1 for r in items if r.get("cat"))
for r in items:
    link(r)
print(f"Enlazadas con el catálogo: {before:,} ya lo estaban, {sum(1 for r in items if r.get('cat')) - before:,} nuevas")

# ------------------------------------------------------------------ Ficheros
base = f"out/sun/{VERSION}/t"
os.makedirs(base, exist_ok=True)
tiles = defaultdict(list)
unnamed = sum(1 for r in items if not (r["name"] or "").strip())
items = [r for r in items if (r["name"] or "").strip()]  # sin nombre no sirven en la app
matched = sum(1 for r in items if r.get("cat"))
print(f"Terrazas sin nombre descartadas: {unnamed}")
for r in items:
    tiles[f"{math.floor(r['lon'] / TILE)}_{math.floor(r['lat'] / TILE)}"].append([
        r["id"], r["name"], r["lat"], r["lon"], r["hz"], r["cat"], r["addr"], r["mesas"],
        r["ubic"], r["close"], r["close_vs"], r["season"], r.get("eq", ""), r.get("u", 0), r.get("tz", ""), r.get("hz2", ""), r.get("tz2", ""),
        r.get("mv", 0),
    ])
size = 0
for k, v in tiles.items():
    s = json.dumps({"v": 1, "p": v}, ensure_ascii=False, separators=(",", ":"))
    size += len(s.encode())
    open(f"{base}/{k}.json", "w", encoding="utf-8").write(s)
srcs = Counter(r["src"] for r in items)
attribution = ("Terrazas: Ayuntamiento de Madrid y Ajuntament de Barcelona (CC BY 4.0), "
               "© colaboradores de OpenStreetMap (ODbL) · Edificios: Dirección General del Catastro, "
               "Gobierno de Navarra y Diputaciones Forales de Álava, Bizkaia y Gipuzkoa (CC BY 4.0)")
json.dump({
    "v": 1, "version": VERSION, "tile": TILE, "count": len(items), "city": "España",
    "sources": dict(srcs),
    "fields": ["id", "name", "lat", "lon", "horizon", "catalogId", "address", "tables",
               "location", "closeWeek", "closeWeekend", "season", "equipment", "unconfirmed", "treeHorizon", "horizon2", "treeHorizon2"],
    "attribution": attribution,
}, open("out/sun/latest.json", "w", encoding="utf-8"), ensure_ascii=False)

# ------------------------------------------------------------------- Informe
L = []
L.append(f"# Sol en terrazas · España · {VERSION}\n")
L += [f"- {l}" for l in P.get("log", [])]
L.append(f"\n**Calculadas: {len(items):,}** (Madrid {srcs['madrid']:,}, Barcelona "
         f"{srcs['barcelona']:,}, OpenStreetMap {srcs['osm']:,}, catálogo sin terraza confirmada "
         f"{srcs['catalogo']:,}) · enlazadas con el catálogo: {matched:,}")
L.append(f"Zonas: {len(tiles):,} · {size / 1e6:.1f} MB sin comprimir\n")
L.append("## Por provincia\n")
L.append("| Provincia | Sitios | De ellos sin terraza confirmada | Calculados | Sin catastro | Municipio sin enlazar | Error |")
L.append("|---|---|---|---|---|---|---|")
for code in sorted(PROVINCES):
    s = stats.get(code, Counter())
    L.append(f"| {PROVINCES[code]} | {s['terrazas']:,} | {s['sin confirmar']:,} | {s['calculadas']:,} | {s['sin catastro']:,} | "
             f"{s['municipio sin enlazar']:,} | {s['error de cálculo'] + s['sin índice provincial']:,} |")
L.append("\n## No calculadas\n")
L.append("Catastro foral (País Vasco y Navarra): " + ", ".join(NO_CATASTRO.values()) + " — edificios de sus servicios INSPIRE")
L.append(f"\nMunicipios sin fichero de descarga del Catastro, calculados por zonas ({len(P['unmatched'])}): " + "; ".join(P["unmatched"][:200]))
L.append(f"\nErrores de cálculo ({len(errors)}): " + "; ".join(f"{e['muni']} ({e['n']}): {e['error']}" for e in errors[:100]))
hows = Counter(r["how"] for r in items)
L.append(f"\nEn esquina (se calculan las dos fachadas): {sum(1 for r in items if r.get('hz2')):,}")
L.append("\nPosición: " + ", ".join(f"{k} {n:,}" for k, n in hows.most_common()))

year = dt.date.today().year
L.append("\n## Muestra (21 de marzo, hora peninsular)")
for label, la, lo in [("Madrid · Plaza de Santa Ana", 40.4146, -3.7008),
                      ("Barcelona · Plaça Reial", 41.3802, 2.1753),
                      ("Valencia · Plaza de la Virgen", 39.4762, -0.3753),
                      ("Sevilla · Alameda de Hércules", 37.3998, -5.9946),
                      ("Málaga · Plaza de la Merced", 36.7230, -4.4174),
                      ("Zaragoza · Plaza del Pilar", 41.6560, -0.8790),
                      ("Huelva · Plaza de las Monjas", 37.2588, -6.9497),
                      ("Las Palmas · Vegueta", 28.1015, -15.4143)]:
    near = sorted(items, key=lambda r: dist_m(la, lo, r["lat"], r["lon"]))[:4]
    L.append(f"\n**{label}**")
    import base64
    for r in near:
        hz = base64.b64decode(r["hz"])
        if len(hz) < 360:
            continue
        sun, start = [], None
        for m in range(7 * 60, 21 * 60 + 1, 10):
            off = 1
            when = dt.datetime(year, 3, 21, m // 60, m % 60) - dt.timedelta(hours=off)
            if r["lon"] < -13:
                when += dt.timedelta(hours=1)  # Canarias
            az, el = sun_position(when, r["lat"], r["lon"])
            s = el > 0 and el > hz[int(round(az)) % 360] / 2
            if s and start is None:
                start = m
            if not s and start is not None:
                sun.append(f"{start // 60:02d}:{start % 60:02d}–{m // 60:02d}:{m % 60:02d}")
                start = None
        if start is not None:
            sun.append(f"{start // 60:02d}:{start % 60:02d}–21:00")
        L.append(f"- {r['name'] or '(sin nombre)'} · {r['src']} · {int(dist_m(la, lo, r['lat'], r['lon']))} m · "
                 f"sol: {', '.join(sun) or 'sin sol'}")
open("out/sun_report.md", "w", encoding="utf-8").write("\n".join(L) + "\n")
print("\n".join(L[:12]))
