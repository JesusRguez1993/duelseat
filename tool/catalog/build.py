"""Genera el catálogo de bares y restaurantes de España a partir de Overture Maps.

Se ejecuta en GitHub Actions (.github/workflows/catalog.yml). No usa Firestore:
produce ficheros estáticos por zonas que se sirven desde Firebase Hosting.

Salida:
  out/catalog/latest.json                 versión vigente, categorías y totales (sin caché)
  out/catalog/<release>/t/<x>_<y>.json    sitios de cada zona de TILE grados (caché larga)
  out/catalog/<release>/ATTRIBUTION.txt   fuentes y licencias
  out/report.md                           informe para revisar la calidad

Fuente: Overture Maps Foundation, tema "places" (licencia CDLA Permissive 2.0).
Se excluyen los registros que vienen de Foursquare (otra licencia; se valorará aparte)
y no se usa nada de OpenStreetMap.
"""
import collections
import datetime
import json
import math
import os
import re
import sys
import unicodedata

import duckdb

RELEASE = os.environ["RELEASE"]
TILE = float(os.environ.get("TILE", "0.05"))
MIN_CONF = float(os.environ.get("MIN_CONF", "0.5"))
SRC = os.environ.get("SRC") or f"s3://overturemaps-us-west-2/release/{RELEASE}/theme=places/type=place/*"
OUT = "out"
REL_DIR = f"{OUT}/catalog/{RELEASE}"

report = []


def rep(line=""):
    report.append(line)
    print(line, flush=True)


con = duckdb.connect()
if SRC.startswith('s3://'):
    con.execute("INSTALL httpfs; LOAD httpfs; SET s3_region='us-west-2';")
con.execute(f"SET threads={os.cpu_count() or 2};")

# ---------------------------------------------------------------- 1. Esquema
schema = con.execute(f"DESCRIBE SELECT * FROM read_parquet('{SRC}', hive_partitioning=1)").fetchall()
types = {r[0]: r[1] for r in schema}
rep(f"# Catálogo DuelsEat · Overture {RELEASE}")
rep()
rep(f"Generado: {datetime.datetime.utcnow().isoformat(timespec='seconds')}Z · zona {TILE}° · confianza mínima {MIN_CONF}")
rep()
rep("## Esquema")
for k, v in types.items():
    rep(f"- `{k}`: {v[:300]}")
rep()

wanted = ["id", "names", "basic_category", "taxonomy", "categories", "confidence",
          "operating_status", "addresses", "websites", "phones", "brand", "sources", "bbox"]
cols = [c for c in wanted if c in types]
missing = [c for c in ["id", "names", "bbox", "addresses"] if c not in types]
if missing:
    sys.exit(f"Faltan columnas imprescindibles: {missing}")

# ------------------------------------------------------- 2. Extraer España
con.execute(f"""
COPY (
  SELECT {', '.join(cols)}
  FROM read_parquet('{SRC}', hive_partitioning=1)
  WHERE bbox.xmin BETWEEN -18.5 AND 4.6 AND bbox.ymin BETWEEN 27.4 AND 44.0
) TO 'es_raw.parquet' (FORMAT parquet)
""")
con.execute("CREATE VIEW raw AS SELECT * FROM read_parquet('es_raw.parquet')")
total = con.execute("SELECT count(*) FROM raw").fetchone()[0]
rep(f"## Extracción\n\nLugares dentro del recuadro de España: {total:,}")


def q(sql):
    return con.execute(sql).fetchall()


country = "addresses[1].country"
rep("\nPaíses (primera dirección):")
for c, n in q(f"SELECT {country} c, count(*) n FROM raw GROUP BY c ORDER BY n DESC LIMIT 8"):
    rep(f"- {c}: {n:,}")

# Categoría principal según el esquema disponible.
if "taxonomy" in types and "primary" in types["taxonomy"]:
    cat_expr = "taxonomy.primary"
elif "categories" in types:
    cat_expr = "categories.primary"
else:
    cat_expr = "NULL"
basic_expr = "basic_category" if "basic_category" in types else "NULL"
status_expr = "operating_status" if "operating_status" in types else "NULL"
conf_expr = "confidence" if "confidence" in types else "1.0"
src_expr = ("list_transform(sources, lambda s: s.dataset)" if "sources" in types else "[]")

rep(f"\nCategoría usada: `{cat_expr}` · categoría básica: `{basic_expr}`")

FOOD = re.compile(
    r"(restaurant|(^|_)bar($|_)|(^|_)pub($|_)|tavern|cafe|coffee|tapas|bistro|brasserie|eatery|"
    r"diner|pizzeria|pizza|burger|steakhouse|steak_house|sushi|ramen|taqueria|food_court|fast_food|"
    r"ice_cream|gelato|creperie|churr|bodega|winery_bar|cocktail|beer_garden|beer_hall|brewpub|"
    r"tea_room|buffet|(^|_)grill|kebab|chiringuito|canteen|cafeteria|noodle|dim_sum|poke|"
    r"food_stand|food_truck|snack|bubble_tea|juice_bar|dessert|patisserie_cafe|bagel|sandwich|"
    r"hot_dog|chicken_wings|fish_and_chips|gastropub|lounge|wine_bar|tapas_bar|sports_bar)")
NOT_FOOD = re.compile(
    r"(store|shop$|_shop_|supplier|supply|wholesale|delivery_service|school|equipment|distribut|"
    r"manufactur|internet_cafe|repair|rental|consultant|agency|service$|_services|market$|barber|"
    r"cat_cafe_supplies|vending|catering)")


def is_food(cat, basic):
    for v in (cat, basic):
        if v and FOOD.search(v) and not NOT_FOOD.search(v):
            return True
    return False


con.create_function("is_food", is_food, ["VARCHAR", "VARCHAR"], "BOOLEAN", null_handling="special")

rep("\nEstados de apertura:")
for s, n in q(f"SELECT {status_expr} s, count(*) n FROM raw GROUP BY s ORDER BY n DESC LIMIT 10"):
    rep(f"- {s}: {n:,}")

rep("\nFuentes (todas las categorías):")
for s, n in q(f"SELECT s, count(*) n FROM (SELECT unnest({src_expr}) s FROM raw) GROUP BY s ORDER BY n DESC LIMIT 15"):
    rep(f"- {s}: {n:,}")

con.execute(f"""
CREATE TABLE food AS
SELECT *, {cat_expr} AS cat, {basic_expr} AS basic, {status_expr} AS st, CAST({conf_expr} AS DOUBLE) AS conf,
       {src_expr} AS srcs
FROM raw
WHERE {country} = 'ES' AND is_food({cat_expr}, {basic_expr})
""")
nfood = q("SELECT count(*) FROM food")[0][0]
rep(f"\n## Hostelería en España (antes de filtrar)\n\nLugares: {nfood:,}")
rep("\nCategorías básicas:")
for s, n in q("SELECT basic, count(*) n FROM food GROUP BY basic ORDER BY n DESC LIMIT 60"):
    rep(f"- {s}: {n:,}")
rep("\nCategorías principales:")
for s, n in q("SELECT cat, count(*) n FROM food GROUP BY cat ORDER BY n DESC LIMIT 200"):
    rep(f"- {s}: {n:,}")
rep("\nConfianza (percentiles 10/25/50/75/90):")
rep("- " + ", ".join(f"{v:.2f}" for v in q(
    "SELECT quantile_cont(conf, [0.1,0.25,0.5,0.75,0.9]) FROM food")[0][0]))

# Categorías de todo el recuadro que NO entraron, para revisar si falta alguna.
rep("\nCategorías principales descartadas más frecuentes (para revisar):")
for s, n in q(f"""SELECT {cat_expr} c, count(*) n FROM raw WHERE {country}='ES' AND NOT is_food({cat_expr},{basic_expr})
               GROUP BY c ORDER BY n DESC LIMIT 60"""):
    rep(f"- {s}: {n:,}")

# ------------------------------------------------------- 3. Filtrar y limpiar
rows = q(f"""
SELECT id, names.primary, CAST(bbox.ymin AS DOUBLE), CAST(bbox.xmin AS DOUBLE), cat, basic, conf, st,
       addresses[1].freeform, addresses[1].locality, addresses[1].postcode, addresses[1].region,
       {'phones[1]' if 'phones' in types else 'NULL'}, {'websites[1]' if 'websites' in types else 'NULL'},
       srcs
FROM food
WHERE names.primary IS NOT NULL AND length(trim(names.primary)) > 1
""")

CUISINE = {
    "spanish": "Española", "tapas": "Tapas", "basque": "Vasca", "galician": "Gallega",
    "catalan": "Catalana", "andalusian": "Andaluza", "asturian": "Asturiana", "canarian": "Canaria",
    "mediterranean": "Mediterránea", "italian": "Italiana", "pizza": "Pizza", "pizzeria": "Pizza",
    "japanese": "Japonesa", "sushi": "Sushi", "ramen": "Ramen", "chinese": "China",
    "mexican": "Mexicana", "taqueria": "Mexicana", "indian": "India", "thai": "Tailandesa",
    "vietnamese": "Vietnamita", "korean": "Coreana", "burger": "Hamburguesas", "american": "Americana",
    "seafood": "Marisco", "fish": "Pescado", "steakhouse": "Carnes", "steak_house": "Carnes",
    "grill": "Brasa", "barbecue": "Brasa", "french": "Francesa", "greek": "Griega",
    "peruvian": "Peruana", "argentine": "Argentina", "argentinian": "Argentina",
    "venezuelan": "Venezolana", "colombian": "Colombiana", "cuban": "Cubana", "brazilian": "Brasileña",
    "lebanese": "Libanesa", "turkish": "Turca", "kebab": "Kebab", "middle_eastern": "Oriente Medio",
    "moroccan": "Marroquí", "vegetarian": "Vegetariana", "vegan": "Vegana", "asian": "Asiática",
    "asian_fusion": "Fusión asiática", "fusion": "Fusión", "international": "Internacional",
    "portuguese": "Portuguesa", "german": "Alemana", "british": "Británica", "irish": "Irlandesa",
    "african": "Africana", "pakistani": "Pakistaní", "nepalese": "Nepalí", "filipino": "Filipina",
    "poke": "Poke", "noodles": "Noodles", "dim_sum": "Dim sum", "chicken": "Pollo",
    "fast_food": "Comida rápida", "buffet": "Bufé", "breakfast_and_brunch": "Desayunos y brunch",
    "brunch": "Brunch", "bistro": "Bistró", "gastropub": "Gastrobar", "fine_dining": "Alta cocina",
    "sandwich": "Bocadillos", "bagel": "Bagels", "hot_dog": "Perritos", "creperie": "Crepería",
    "churreria": "Churrería", "ice_cream": "Heladería", "gelato": "Heladería", "dessert": "Postres",
    "bubble_tea": "Bubble tea", "juice_bar": "Zumos", "tea_room": "Salón de té",
    "cafe": "Cafetería", "coffee_shop": "Cafetería", "cafeteria": "Cafetería", "coffee": "Cafetería",
    "wine_bar": "Vinos", "cocktail_bar": "Cócteles", "beer_bar": "Cervezas", "beer_garden": "Cervezas",
    "brewpub": "Cervezas", "pub": "Pub", "irish_pub": "Pub", "sports_bar": "Bar deportivo",
    "tapas_bar": "Tapas", "bar": "Bar", "lounge": "Bar de copas", "tavern": "Taberna",
    "bodega": "Bodega", "chiringuito": "Chiringuito", "food_truck": "Food truck",
    "food_court": "Zona de restaurantes", "restaurant": "Restaurante",
}
BAR = re.compile(r"((^|_)bar($|_)|(^|_)pub($|_)|tavern|cocktail|wine|beer|brew|lounge|bodega|chiringuito)")
CAFE = re.compile(r"(cafe|coffee|tea_room|ice_cream|gelato|churr|creperie|dessert|bubble_tea|juice)")


def label(cat):
    if not cat:
        return "Restaurante"
    if cat in CUISINE:
        return CUISINE[cat]
    base = re.sub(r"_(restaurant|bar|shop|place|house)$", "", cat)
    if base in CUISINE:
        return CUISINE[base]
    if BAR.search(cat):
        return "Bar"
    if CAFE.search(cat):
        return "Cafetería"
    return "Restaurante"


def kind(cat, basic):
    v = f"{cat or ''} {basic or ''}"
    if CAFE.search(v):
        return "cafe"
    if BAR.search(v) and "restaurant" not in (cat or ""):
        return "bar"
    return "restaurant"


def norm(s):
    s = unicodedata.normalize("NFKD", s.lower())
    s = "".join(c for c in s if not unicodedata.combining(c))
    return re.sub(r"[^a-z0-9]+", "", s)


def dist_m(a, b):
    dy = (a[0] - b[0]) * 111_320
    dx = (a[1] - b[1]) * 111_320 * math.cos(math.radians(a[0]))
    return math.hypot(dx, dy)


drop = collections.Counter()
tiles = collections.defaultdict(list)
cats, cat_idx = [], {}
kinds = ["restaurant", "bar", "cafe"]
for (pid, name, lat, lon, cat, basic, conf, st, free, loc, pc, region, phone, web, srcs) in rows:
    if srcs and any(s and "foursquare" in s.lower() for s in srcs):
        drop["fuente Foursquare"] += 1
        continue
    if st and "closed" in str(st).lower():
        drop["cerrado"] += 1
        continue
    if conf is not None and conf < MIN_CONF:
        drop[f"confianza < {MIN_CONF}"] += 1
        continue
    lab = label(cat)
    if lab not in cat_idx:
        cat_idx[lab] = len(cats)
        cats.append(lab)
    address = ", ".join(x for x in [free, pc, loc] if x)
    zone = loc or region or ""
    rec = {
        "id": pid, "name": name.strip(), "lat": round(lat, 5), "lon": round(lon, 5),
        "c": cat_idx[lab], "k": kinds.index(kind(cat, basic)), "a": address, "z": zone,
        "ph": phone or "", "w": web or "", "conf": conf or 0, "n": norm(name),
    }
    key = f"{math.floor(lon / TILE)}_{math.floor(lat / TILE)}"
    tiles[key].append(rec)

# Duplicados: mismo nombre normalizado a menos de 60 m dentro de la zona.
kept = 0
for key, recs in tiles.items():
    recs.sort(key=lambda r: -r["conf"])
    out = []
    by_name = collections.defaultdict(list)
    for r in recs:
        if any(dist_m((r["lat"], r["lon"]), (o["lat"], o["lon"])) < 60 for o in by_name[r["n"]]):
            drop["duplicado"] += 1
            continue
        by_name[r["n"]].append(r)
        out.append(r)
    tiles[key] = out
    kept += len(out)

rep(f"\n## Resultado\n\nSitios en el catálogo: {kept:,} en {len(tiles):,} zonas")
rep("\nDescartados:")
for k, n in drop.most_common():
    rep(f"- {k}: {n:,}")
sizes = sorted(len(v) for v in tiles.values())
rep(f"\nSitios por zona: mediana {sizes[len(sizes)//2]}, máximo {sizes[-1]}")
rep("\nEtiquetas mostradas:")
cnt = collections.Counter()
for recs in tiles.values():
    for r in recs:
        cnt[cats[r["c"]]] += 1
for k, n in cnt.most_common(70):
    rep(f"- {k}: {n:,}")

# Comprobaciones en Madrid.
def find(name, lat=40.4168, lon=-3.7038, radius_km=25):
    n = norm(name)
    hits = []
    for recs in tiles.values():
        for r in recs:
            if n in r["n"] and dist_m((lat, lon), (r["lat"], r["lon"])) < radius_km * 1000:
                hits.append(r)
    return hits

rep("\n## Comprobación en Madrid")
for name in ["Casa Lucio", "Sala de Despiece", "Ramen Kagura", "La Tasquita de Enfrente", "Botín",
             "Casa Labra", "Lhardy", "StreetXO", "DiverXO", "Mercado de San Miguel", "La Bola",
             "Taberna La Concha", "El Brillante", "Casa Dani", "Sobrino de Botín"]:
    h = find(name)
    rep(f"- {name}: " + ("; ".join(f"{r['name']} ({cats[r['c']]}, {r['a'][:50]}, conf {r['conf']:.2f})" for r in h[:3]) if h else "NO ENCONTRADO"))

sol = (40.4168, -3.7038)
key = f"{math.floor(sol[1] / TILE)}_{math.floor(sol[0] / TILE)}"
near = sorted(tiles.get(key, []), key=lambda r: dist_m(sol, (r["lat"], r["lon"])))[:40]
rep(f"\nLos 40 más cercanos a la Puerta del Sol (zona {key}, {len(tiles.get(key, []))} sitios):")
for r in near:
    rep(f"- {r['name']} · {cats[r['c']]} · {kinds[r['k']]} · {r['a'][:60]} · {int(dist_m(sol, (r['lat'], r['lon'])))} m · conf {r['conf']:.2f}")

# ------------------------------------------------------------- 4. Escribir
os.makedirs(f"{REL_DIR}/t", exist_ok=True)
total_bytes = 0
for key, recs in tiles.items():
    data = {"v": 1, "p": [[r["id"], r["name"], r["lat"], r["lon"], r["c"], r["k"], r["a"], r["z"], r["ph"], r["w"]]
                          for r in recs]}
    s = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    total_bytes += len(s.encode())
    with open(f"{REL_DIR}/t/{key}.json", "w", encoding="utf-8") as f:
        f.write(s)

latest = {
    "v": 1, "release": RELEASE, "tile": TILE, "count": kept, "tiles": len(tiles),
    "cats": cats, "kinds": kinds,
    "fields": ["id", "name", "lat", "lon", "cat", "kind", "address", "zone", "phone", "website"],
    "built": datetime.datetime.utcnow().isoformat(timespec="seconds") + "Z",
    "attribution": "Datos de lugares: Overture Maps Foundation (CDLA Permissive 2.0)",
}
with open(f"{OUT}/catalog/latest.json", "w", encoding="utf-8") as f:
    json.dump(latest, f, ensure_ascii=False, separators=(",", ":"))
with open(f"{REL_DIR}/ATTRIBUTION.txt", "w", encoding="utf-8") as f:
    f.write(f"""Catálogo de lugares de DuelsEat ({RELEASE})

Datos derivados del tema "places" de Overture Maps Foundation (https://overturemaps.org),
publicados bajo la Community Data License Agreement – Permissive, Version 2.0
(https://cdla.dev/permissive-2-0/). Se excluyen registros de Foursquare y de OpenStreetMap.
Modificaciones: filtrado de hostelería en España, limpieza de cerrados y duplicados.
""")
rep(f"\nTamaño total de las zonas: {total_bytes/1e6:.1f} MB sin comprimir")

with open(f"{OUT}/report.md", "w", encoding="utf-8") as f:
    f.write("\n".join(report) + "\n")
