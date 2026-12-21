"""Sol en las terrazas de Madrid.

Se ejecuta en GitHub Actions (.github/workflows/sun.yml). Pasos:
1. Censo de terrazas de hostelería del Ayuntamiento de Madrid (datos abiertos, CC BY 4.0).
2. Edificios del Catastro (INSPIRE, número de plantas sobre rasante) del municipio de Madrid.
3. Para cada terraza: se sitúa delante de su fachada y se calcula su "horizonte": para cada
   grado de azimut, la elevación máxima de los edificios que tiene alrededor (hasta 300 m).
   Con eso, la app sabe si da el sol a cualquier hora de cualquier día: hay sol si la
   elevación del sol es mayor que la del horizonte en su azimut.
4. Enlaza cada terraza con el sitio del catálogo (mismo nombre y a pocos metros).

Salida (en out/sun/):
  latest.json                 versión, totales y fuentes (sin caché)
  <ver>/t/<x>_<y>.json        terrazas por zonas de 0,02° (las mismas zonas que el catálogo)
  ../sun_report.md            informe para revisar
"""
import base64
import csv
import datetime as dt
import difflib
import glob
import io
import json
import math
import os
import re
import sys
import unicodedata
import zipfile
from collections import Counter, defaultdict

import numpy as np
import requests
from lxml import etree
from pyproj import Transformer
from shapely import STRtree
from shapely.geometry import LineString, Point, Polygon
from shapely.ops import nearest_points, unary_union

sys.path.insert(0, os.path.dirname(__file__))
from solar import sun_position  # noqa: E402

TILE = 0.02
H0 = 1.2           # altura de los ojos sentado en una terraza (m)
FLOOR_H = 3.2      # altura por planta (m)
ROOF_EXTRA = 1.0   # pretil, cubierta…
RADIUS = 300.0     # distancia máxima de los edificios que cuentan (m)
OUT = "out"
VERSION = dt.date.today().strftime("%Y-%m-%d")
CRS = "EPSG:25830"  # ETRS89 / UTM 30N
UA = {"User-Agent": "DuelsEat/1.0 (github.com/JesusRguez1993/duelseat)"}

TERRAZAS_URL = os.environ.get(
    "TERRAZAS_URL",
    "https://datos.madrid.es/dataset/200085-0-censo-locales/resource/200085-6-censo-locales/"
    "download/200085-6-censo-locales.csv")
MUNICIPIO = os.environ.get("MUNICIPIO", "28900")  # Madrid

report = []


def rep(line=""):
    report.append(line)
    print(line, flush=True)


def norm(s):
    s = unicodedata.normalize("NFKD", (s or "").lower())
    s = "".join(c for c in s if not unicodedata.combining(c))
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


to_wgs = Transformer.from_crs(CRS, "EPSG:4326", always_xy=True)
to_utm = Transformer.from_crs("EPSG:4326", CRS, always_xy=True)

# ------------------------------------------------------------- 1. Terrazas
rep(f"# Sol en terrazas · Madrid · {VERSION}")
rep()
cache = "terrazas.csv"
if not os.path.exists(cache):
    r = requests.get(TERRAZAS_URL, headers=UA, timeout=180)
    r.raise_for_status()
    open(cache, "wb").write(r.content)
raw = open(cache, "rb").read()
for enc in ("utf-8-sig", "latin-1"):
    try:
        text = raw.decode(enc)
        break
    except UnicodeDecodeError:
        continue
first = text.splitlines()[0]
delim = max([";", "|", ",", "\t"], key=first.count)
rows = list(csv.DictReader(io.StringIO(text), delimiter=delim))
cols = list(rows[0].keys()) if rows else []
rep(f"## Censo de terrazas\n\nFilas: {len(rows):,} · separador `{delim}`")
rep("Columnas: " + ", ".join(f"`{c}`" for c in cols))


def col(*cands):
    low = {c.lower().strip(): c for c in cols}
    for cand in cands:
        for k, v in low.items():
            if k == cand or k.startswith(cand):
                return v
    return None


c_id = col("id_terraza")
c_local = col("id_local")
c_x = col("coordenada_x_local")
c_y = col("coordenada_y_local")
c_xa = col("coordenada_x_agrupacion", "coordenada_x_agrupación")
c_ya = col("coordenada_y_agrupacion", "coordenada_y_agrupación")
c_name = col("rotulo", "rótulo")
c_st = col("id_situacion_terraza")
c_lst = col("id_situacion_local")
c_ubic = col("desc_ubicacion_terraza")
c_mesas = col("mesas_es")
c_mesas_ra = col("mesas_ra")
c_vial = col("desc_nombre", "desc_vial_edificio")
c_num = col("nom_num", "num_edificio")
c_clase = col("desc_clase", "clase_vial_edificio")
c_hfin = col("hora_fin_lj_es")
c_hfin_vs = col("hora_fin_vs_es")
c_per = col("desc_periodo_terraza")
rep(f"\nColumnas usadas: id={c_id} x={c_x} y={c_y} xa={c_xa} nombre={c_name} estado={c_st} "
    f"ubicación={c_ubic} mesas={c_mesas}")
if not (c_x and c_y and c_name):
    sys.exit("No se encuentran las columnas de coordenadas o nombre")


def num(v):
    v = (v or "").strip().replace(",", ".")
    try:
        return float(v)
    except ValueError:
        return None


def tnum(v):
    try:
        return int(float((v or "0").replace(",", ".")))
    except ValueError:
        return 0


terraces = {}
skip = Counter()
for r in rows:
    if c_st and (r.get(c_st) or "").strip() not in ("1", "1.0", ""):
        skip["terraza no abierta"] += 1
        continue
    if c_lst and (r.get(c_lst) or "").strip() not in ("1", "1.0", ""):
        skip["local no abierto"] += 1
        continue
    x, y = num(r.get(c_x)), num(r.get(c_y))
    if not x or not y or x < 1000:
        x, y = num(r.get(c_xa)) if c_xa else None, num(r.get(c_ya)) if c_ya else None
    if not x or not y or x < 1000:
        skip["sin coordenadas"] += 1
        continue
    name = (r.get(c_name) or "").strip()
    if norm(name) in {"rotulo no informado", "s r", "sr", "sin rotulo", "no informado", ""}:
        name = ""
    tid = (r.get(c_id) or r.get(c_local) or f"{x}_{y}").strip()
    key = (r.get(c_local) or tid).strip()
    if key in terraces:
        skip["repetida (mismo local)"] += 1
        continue
    addr = " ".join(v for v in [(r.get(c_clase) or "").strip().title(),
                                (r.get(c_vial) or "").strip().title(),
                                (r.get(c_num) or "").strip()] if v)
    terraces[key] = {
        "id": tid, "name": name.title() if name.isupper() else name, "x": x, "y": y,
        "ubic": (r.get(c_ubic) or "").strip().capitalize(),
        "mesas": max(tnum(r.get(c_mesas)), tnum(r.get(c_mesas_ra))),
        "addr": addr,
        "close": (r.get(c_hfin) or "")[:5], "close_vs": (r.get(c_hfin_vs) or "")[:5],
        "season": (r.get(c_per) or "").strip().capitalize(),
    }
rep(f"\nTerrazas abiertas con coordenadas: {len(terraces):,}")
for k, n in skip.most_common():
    rep(f"- descartadas por {k}: {n:,}")
xs = [t["x"] for t in terraces.values()]
ys = [t["y"] for t in terraces.values()]
rep(f"Rango X {min(xs):.0f}–{max(xs):.0f}, Y {min(ys):.0f}–{max(ys):.0f}")
rep("Ubicaciones: " + ", ".join(f"{k or '¿?'} {n}" for k, n in
                                Counter(t["ubic"] for t in terraces.values()).most_common(10)))

# ------------------------------------------------------------- 2. Catastro
rep("\n## Edificios del Catastro")
ATOM = "http://www.catastro.hacienda.gob.es/INSPIRE/buildings/ES.SDGC.BU.atom.xml"
zip_path = f"bu_{MUNICIPIO}.zip"


def get(url, **kw):
    r = requests.get(url, headers=UA, timeout=600, **kw)
    r.raise_for_status()
    return r


def links(xml_bytes):
    root = etree.fromstring(xml_bytes)
    return [l.get("href") for l in root.iter("{*}link") if l.get("href")]


if not os.path.exists(zip_path):
    main = None
    for u in [ATOM, ATOM.replace("http://", "https://"),
              "http://www.catastro.minhap.es/INSPIRE/buildings/ES.SDGC.BU.atom.xml",
              "https://www.catastro.hacienda.gob.es/INSPIRE/Buildings/ES.SDGC.BU.atom.xml"]:
        try:
            main = get(u).content
            rep(f"Índice: {u}")
            break
        except Exception as e:  # noqa: BLE001
            rep(f"- no responde {u}: {e}")
    if main is None:
        sys.exit("No se pudo leer el índice ATOM del Catastro")
    prov = MUNICIPIO[:2]
    prov_links = [l for l in links(main) if re.search(rf"[_/.]{prov}\.xml$|atom_{prov}\.xml$", l)]
    rep(f"Índice provincial: {prov_links[:3]}")
    if not prov_links:
        rep("Enlaces del índice (muestra): " + ", ".join(links(main)[:20]))
        sys.exit("No se encontró la provincia en el índice")
    plinks = links(get(prov_links[0]).content)
    zl = [l for l in plinks if MUNICIPIO in l and l.lower().endswith(".zip")]
    rep(f"Fichero del municipio: {zl[:2]}")
    if not zl:
        sys.exit("No se encontró el municipio en el índice provincial")
    with get(zl[0], stream=True) as r, open(zip_path, "wb") as f:
        for chunk in r.iter_content(1 << 20):
            f.write(chunk)
rep(f"Zip: {os.path.getsize(zip_path)/1e6:.0f} MB")

zf = zipfile.ZipFile(zip_path)
names = zf.namelist()
rep("Contenido: " + ", ".join(names))
part_name = next((n for n in names if "buildingpart" in n.lower() and n.lower().endswith(".gml")), None)
if not part_name:
    sys.exit("No hay buildingpart.gml en el zip")

polys, heights = [], []
nfloors = Counter()
with zf.open(part_name) as f:
    for _, el in etree.iterparse(f, events=("end",), tag="{*}BuildingPart"):
        floors = None
        for fl in el.iter("{*}numberOfFloorsAboveGround"):
            try:
                floors = int(float(fl.text))
            except (TypeError, ValueError):
                pass
            break
        pos = None
        for ext in el.iter("{*}exterior"):
            for pl in ext.iter("{*}posList"):
                pos = pl.text
                break
            break
        if floors and floors > 0 and pos:
            v = np.array(pos.split(), dtype=float).reshape(-1, 2)
            if v[0, 0] > 1e6 > v[0, 1]:  # orden y x
                v = v[:, ::-1]
            if len(v) >= 4:
                polys.append(v)
                heights.append(floors * FLOOR_H + ROOF_EXTRA)
                nfloors[min(floors, 15)] += 1
        el.clear()
        while el.getprevious() is not None:
            del el.getparent()[0]
rep(f"Partes de edificio con plantas: {len(polys):,}")
rep("Plantas: " + ", ".join(f"{k}{'+' if k == 15 else ''}: {n:,}" for k, n in sorted(nfloors.items())))
if not polys:
    sys.exit("No se leyeron edificios")

shapes = [Polygon(p) if Polygon(p).is_valid else Polygon(p).buffer(0) for p in polys]
tree = STRtree(shapes)
heights = np.array(heights)

# Aristas de cada parte, para el cálculo del horizonte.
edges_a = [p[:-1] for p in polys]
edges_b = [p[1:] for p in polys]

# Convergencia de meridianos (norte de la cuadrícula UTM frente al norte geográfico).
LON0 = -3.0


def convergence(lon, lat):
    return math.degrees(math.atan(math.tan(math.radians(lon - LON0)) * math.sin(math.radians(lat))))


# ------------------------------------------------- 3. Posición y horizonte
AZ = np.radians(np.arange(360))  # azimut verdadero de cada rayo
moved = Counter()


def _open_distance(q: Point, ux: float, uy: float, block) -> float:
    """Metros de espacio libre desde la fachada (q) hacia fuera, hasta el siguiente edificio."""
    ray = LineString([(q.x + ux * 0.3, q.y + uy * 0.3), (q.x + ux * 80, q.y + uy * 80)])
    idx = tree.query(ray)
    best = 80.0
    for i in idx:
        inter = shapes[i].intersection(ray)
        if not inter.is_empty:
            best = min(best, Point(q.x, q.y).distance(inter))
    return best


def offset_for(ubic: str, open_d: float) -> float:
    """Dónde suele estar la terraza según su tipo de ubicación (metros desde la fachada)."""
    u = norm(ubic)
    if "plaza" in u or "bulevar" in u:
        return max(3.0, min(open_d / 2, 15.0))
    if "peatonal" in u or "sin salida" in u:
        return max(2.0, min(open_d / 2, 8.0))
    return max(1.5, min(3.0, open_d / 2))  # acera, parcela privada, otros


def place_terrace(pt: Point, ubic: str):
    """Sitúa la terraza fuera del edificio, delante de la fachada, según su tipo."""
    near = tree.query(pt.buffer(60))
    if len(near) == 0:
        return pt, "sin edificios cerca"
    block = unary_union([shapes[i] for i in near])
    inside = block.contains(pt)
    q, _ = nearest_points(block.boundary, pt)
    dx, dy = (q.x - pt.x, q.y - pt.y) if inside else (pt.x - q.x, pt.y - q.y)
    d = math.hypot(dx, dy)
    if d < 1e-6:
        return pt, "sin dirección"
    ux, uy = dx / d, dy / d
    open_d = _open_distance(q, ux, uy, block)
    off = offset_for(ubic, open_d)
    if not inside and d >= off:
        return pt, "fuera, se mantiene"
    cand = Point(q.x + ux * off, q.y + uy * off)
    if block.contains(cand):
        return pt, "dentro (sin acera cerca)"
    kind = "plaza" if "plaza" in norm(ubic) or "bulevar" in norm(ubic) else "acera/calle"
    return cand, kind


def horizon(pt: Point, gamma: float):
    idx = tree.query(pt.buffer(RADIUS))
    if len(idx) == 0:
        return np.zeros(360)
    A = np.concatenate([edges_a[i] for i in idx])
    B = np.concatenate([edges_b[i] for i in idx])
    H = np.concatenate([np.full(len(edges_a[i]), heights[i]) for i in idx]) - H0
    P = np.array([pt.x, pt.y])
    # Dirección de cada rayo en la cuadrícula UTM (azimut de cuadrícula = verdadero − γ).
    g = AZ - math.radians(gamma)
    D = np.stack([np.sin(g), np.cos(g)], axis=1)          # (360, 2)
    E = B - A                                              # (m, 2)
    AP = A - P                                             # (m, 2)
    den = D[:, None, 0] * E[None, :, 1] - D[:, None, 1] * E[None, :, 0]   # (360, m)
    with np.errstate(divide="ignore", invalid="ignore"):
        t = (AP[None, :, 0] * E[None, :, 1] - AP[None, :, 1] * E[None, :, 0]) / den
        u = (AP[None, :, 0] * D[:, None, 1] - AP[None, :, 1] * D[:, None, 0]) / den
        ok = (np.abs(den) > 1e-9) & (t > 0.5) & (t < RADIUS) & (u >= 0) & (u <= 1)
        elev = np.where(ok, np.degrees(np.arctan2(H[None, :], t)), 0.0)
    return np.clip(elev.max(axis=1), 0, 89.5)


out_items = []
gamma_cache = None
for n, (key, t) in enumerate(terraces.items()):
    pt, how = place_terrace(Point(t["x"], t["y"]), t["ubic"])
    moved[how] += 1
    lon, lat = to_wgs.transform(pt.x, pt.y)
    if gamma_cache is None:
        gamma_cache = convergence(lon, lat)
    hz = horizon(pt, convergence(lon, lat))
    t.update(lat=lat, lon=lon, hz=hz)
    out_items.append(t)
    if n % 2000 == 0:
        print(f"  {n:,}/{len(terraces):,}", flush=True)
rep("\n## Cálculo\n")
rep("Posición: " + ", ".join(f"{k} {n:,}" for k, n in moved.most_common()))
rep(f"Convergencia de meridianos aplicada: {gamma_cache:.2f}°")


def sunny(t, when):
    az, el = sun_position(when, t["lat"], t["lon"])
    return el > 0 and el > t["hz"][int(round(az)) % 360], az, el


def intervals(t, day: dt.date, utc_offset_h: int):
    """Tramos con sol de un día (hora local), cada 10 minutos."""
    res, start = [], None
    for m in range(6 * 60, 22 * 60 + 1, 10):
        local = dt.datetime(day.year, day.month, day.day, m // 60, m % 60)
        s, _, _ = sunny(t, local - dt.timedelta(hours=utc_offset_h))
        if s and start is None:
            start = local
        if not s and start is not None:
            res.append(f"{start:%H:%M}–{local:%H:%M}")
            start = None
    if start is not None:
        res.append(f"{start:%H:%M}–22:00")
    return ", ".join(res) or "sin sol"


# --------------------------------------------------- 4. Enlace con el catálogo
cat_dir = sorted(glob.glob("catalog/*/t"))
catalog = defaultdict(list)
if cat_dir:
    tdir = cat_dir[-1]
    for t in out_items:
        k = f"{math.floor(t['lon'] / TILE)}_{math.floor(t['lat'] / TILE)}"
        catalog.setdefault(k, None)
    for k in list(catalog.keys()):
        catalog[k] = []
        x, y = map(int, k.split("_"))
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                p = f"{tdir}/{x + dx}_{y + dy}.json"
                if os.path.exists(p):
                    catalog[k].extend(json.load(open(p))["p"])
    rep(f"\nCatálogo: {tdir}")


def dist_m(lat1, lon1, lat2, lon2):
    dy = (lat1 - lat2) * 111320
    dx = (lon1 - lon2) * 111320 * math.cos(math.radians(lat1))
    return math.hypot(dx, dy)


STOP = {"bar", "cafe", "cafeteria", "restaurante", "taberna", "cerveceria", "el", "la", "los",
        "las", "de", "del", "y", "meson", "s", "l", "terraza", "the", "casa"}


def similar(a, b):
    ta = [w for w in norm(a).split() if w not in STOP]
    tb = [w for w in norm(b).split() if w not in STOP]
    if not ta or not tb:
        return 0.0  # nombres genéricos ("Bar Restaurante"): no se enlazan
    if set(ta) == set(tb):
        return 1.0
    return difflib.SequenceMatcher(None, "".join(ta), "".join(tb)).ratio()


matched = 0
for t in out_items:
    t["cat"] = ""
    k = f"{math.floor(t['lon'] / TILE)}_{math.floor(t['lat'] / TILE)}"
    best, best_s = None, 0.0
    for p in catalog.get(k, []):
        d = dist_m(t["lat"], t["lon"], p[2], p[3])
        if d > 70:
            continue
        s = similar(t["name"], p[1]) - d / 400
        if s > best_s:
            best, best_s = p, s
    if best is not None and best_s >= 0.8:
        t["cat"] = best[0]
        t["cat_name"] = best[1]
        matched += 1
rep(f"Enlazadas con el catálogo: {matched:,} de {len(out_items):,}")

# ------------------------------------------------------------ 5. Informe
year = dt.date.today().year
checks = [
    (dt.date(year, 6, 21), 2, "21 de junio"),
    (dt.date(year, 3, 20), 1, "20 de marzo"),
    (dt.date(year, 12, 21), 1, "21 de diciembre"),
]
rep("\n## Terrazas con sol (porcentaje)")
for day, off, label in checks:
    line = []
    for h in (10, 12, 14, 16, 18):
        when = dt.datetime(day.year, day.month, day.day, h) - dt.timedelta(hours=off)
        share = sum(1 for t in out_items if sunny(t, when)[0]) / max(1, len(out_items))
        line.append(f"{h}h {share*100:.0f}%")
    rep(f"- {label}: " + ", ".join(line))

rep("\n## Muestra para comprobar (21 de marzo, hora peninsular)")
zones = [("Plaza Mayor", 40.4155, -3.7074), ("Plaza de Santa Ana", 40.4146, -3.7008),
         ("Plaza de Olavide", 40.4327, -3.7024), ("Plaza del Dos de Mayo", 40.4277, -3.7042),
         ("La Latina (Cava Baja)", 40.4119, -3.7085), ("Ponzano", 40.4416, -3.7005)]
for label, la, lo in zones:
    near = sorted(out_items, key=lambda t: dist_m(la, lo, t["lat"], t["lon"]))[:4]
    rep(f"\n**{label}**")
    for t in near:
        rep(f"- {t['name'] or '(sin nombre)'} · {t['addr']} · {t['ubic']} · "
            f"{int(dist_m(la, lo, t['lat'], t['lon']))} m · sol: {intervals(t, dt.date(year, 3, 21), 1)}"
            f" · catálogo: {t.get('cat_name', '—')}")

# ------------------------------------------------------------- 6. Escribir
base = f"{OUT}/sun/{VERSION}/t"
os.makedirs(base, exist_ok=True)
tiles = defaultdict(list)
for t in out_items:
    hz = np.clip(np.round(t["hz"] * 2), 0, 180).astype(np.uint8).tobytes()
    tiles[f"{math.floor(t['lon'] / TILE)}_{math.floor(t['lat'] / TILE)}"].append([
        t["id"], t["name"], round(t["lat"], 6), round(t["lon"], 6),
        base64.b64encode(hz).decode(), t["cat"], t["addr"], t["mesas"], t["ubic"],
        t["close"], t["close_vs"], t["season"],
    ])
size = 0
for k, items in tiles.items():
    s = json.dumps({"v": 1, "p": items}, ensure_ascii=False, separators=(",", ":"))
    size += len(s.encode())
    open(f"{base}/{k}.json", "w", encoding="utf-8").write(s)
latest = {
    "v": 1, "version": VERSION, "tile": TILE, "count": len(out_items), "city": "Madrid",
    "fields": ["id", "name", "lat", "lon", "horizon", "catalogId", "address", "tables",
               "location", "closeWeek", "closeWeekend", "season"],
    "horizon": "360 bytes en base64: elevación de los edificios (medio grado por unidad) "
               "para cada grado de azimut desde el norte",
    "attribution": "Terrazas: Ayuntamiento de Madrid (CC BY 4.0) · Edificios: Dirección General del Catastro",
}
json.dump(latest, open(f"{OUT}/sun/latest.json", "w", encoding="utf-8"), ensure_ascii=False)
rep(f"\nZonas: {len(tiles):,} · {size/1e6:.1f} MB sin comprimir")
open(f"{OUT}/sun_report.md", "w", encoding="utf-8").write("\n".join(report) + "\n")
