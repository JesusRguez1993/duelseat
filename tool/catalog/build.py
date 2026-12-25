"""Genera el catálogo de bares y restaurantes (España y otros países) a partir de Overture Maps.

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
# Países del catálogo (sin sol: el cálculo del sol solo es de España).
COUNTRIES = [c.strip().upper() for c in os.environ.get("COUNTRIES", "ES,PT,FR,DE,GB,IT,US").split(",") if c.strip()]
# Recuadros para leer menos datos (el filtro real es el país de la dirección).
BBOX = {
    "ES": [(-18.5, 27.4, 4.6, 44.0)],
    "PT": [(-31.5, 32.4, -6.1, 42.2)],
    "FR": [(-5.5, 41.2, 9.8, 51.2)],
    "DE": [(5.8, 47.2, 15.1, 55.1)],
    "GB": [(-8.7, 49.8, 1.9, 60.9)],
    "IT": [(6.6, 35.4, 18.6, 47.1)],
    "US": [(-125.0, 24.4, -66.9, 49.5), (-170.0, 51.0, -129.0, 71.5), (-160.5, 18.8, -154.5, 22.4)],
}
COUNTRY_NAMES = {"ES": "España", "PT": "Portugal", "FR": "Francia", "DE": "Alemania", "GB": "Reino Unido",
                 "IT": "Italia", "US": "Estados Unidos"}
TILE = float(os.environ.get("TILE", "0.02"))
MIN_CONF = float(os.environ.get("MIN_CONF", "0.5"))
SRC = os.environ.get("SRC") or f"s3://overturemaps-us-west-2/release/{RELEASE}/theme=places/type=place/*"
OUT = "out"
REL_DIR = f"{OUT}/catalog/{RELEASE}"

report = []


def rep(line=""):
    report.append(line)
    print(line, flush=True)


con = duckdb.connect()
# DuckDB y Python comparten la memoria del servidor (16 GB): DuckDB con tope y el resto, a disco.
con.execute(f"SET memory_limit='{os.environ.get('DUCKDB_MEM', '4GB')}'")
con.execute("SET preserve_insertion_order=false")
con.execute("SET temp_directory='duck_tmp'")
if SRC.startswith('s3://'):
    con.execute("INSTALL httpfs; LOAD httpfs; SET s3_region='us-west-2';")
con.execute(f"SET threads={os.cpu_count() or 2};")

# ---------------------------------------------------------------- 1. Esquema
schema = con.execute(f"DESCRIBE SELECT * FROM read_parquet('{SRC}', hive_partitioning=1)").fetchall()
types = {r[0]: r[1] for r in schema}
rep(f"# Catálogo DuelsEat · Overture {RELEASE}")
rep()
rep(f"Generado: {datetime.datetime.now(datetime.UTC).strftime("%Y-%m-%dT%H:%M:%S")}Z · zona {TILE}° · confianza mínima {MIN_CONF}")
rep()
rep("## Esquema")
for k, v in types.items():
    rep(f"- `{k}`: {v[:300]}")
rep()

missing = [c for c in ["id", "names", "bbox", "addresses"] if c not in types]
if missing:
    sys.exit(f"Faltan columnas imprescindibles: {missing}")

con.execute("SET preserve_insertion_order=false; SET memory_limit='10GB'; SET temp_directory='duck_tmp';")


def has(col, sub=None):
    return col in types and (sub is None or sub in types[col])


if has("taxonomy", "primary"):
    cat_expr = "taxonomy.primary"
elif has("categories"):
    cat_expr = "categories.primary"
else:
    cat_expr = "NULL::VARCHAR"
sel = {
    "id": "id",
    "name": "names.primary",
    "cat": cat_expr,
    "basic": "basic_category" if has("basic_category") else "NULL::VARCHAR",
    "conf": "CAST(confidence AS DOUBLE)" if has("confidence") else "1.0",
    "st": "operating_status" if has("operating_status") else "NULL::VARCHAR",
    "free": "addresses[1].freeform",
    "loc": "addresses[1].locality",
    "pc": "addresses[1].postcode",
    "region": "addresses[1].region",
    "country": "upper(addresses[1].country)",
    "phone": "phones[1]" if has("phones") else "NULL::VARCHAR",
    "web": "websites[1]" if has("websites") else "NULL::VARCHAR",
    "srcs": "list_transform(sources, lambda s: s.dataset)" if has("sources") else "[]::VARCHAR[]",
    "lat": "CAST(bbox.ymin AS DOUBLE)",
    "lon": "CAST(bbox.xmin AS DOUBLE)",
}
rep(f"Categoría usada: `{cat_expr}`")

# ------------------------------------------------------- 2. Extraer los países
boxes = " OR ".join(f"(bbox.xmin BETWEEN {a} AND {c} AND bbox.ymin BETWEEN {b} AND {d})"
                    for cc in COUNTRIES for (a, b, c, d) in BBOX[cc])
in_list = ", ".join(f"'{c}'" for c in COUNTRIES)
con.execute(f"""
COPY (
  SELECT {', '.join(f'{v} AS {k}' for k, v in sel.items())}
  FROM read_parquet('{SRC}', hive_partitioning=1)
  WHERE ({boxes}) AND upper(addresses[1].country) IN ({in_list})
) TO 'raw.parquet' (FORMAT parquet)
""")
con.execute("CREATE VIEW raw AS SELECT * FROM read_parquet('raw.parquet')")
total = con.execute("SELECT count(*) FROM raw").fetchone()[0]
rep(f"## Extracción\n\nPaíses: {', '.join(COUNTRIES)} · lugares: {total:,}")


def q(sql):
    return con.execute(sql).fetchall()


rep("\nPaíses (primera dirección):")
for c, n in q("SELECT country, count(*) n FROM raw GROUP BY country ORDER BY n DESC LIMIT 8"):
    rep(f"- {c}: {n:,}")

FOOD = re.compile(
    r"(restaurant|(^|_)bar($|_)|(^|_)pub($|_)|tavern|cafe|coffee|tapas|bistro|brasserie|eatery|"
    r"diner|pizzeria|pizza|burger|steakhouse|steak_house|sushi|ramen|taqueria|food_court|fast_food|"
    r"ice_cream|gelato|creperie|churr|bodega|cocktail|beer_garden|beer_hall|brewpub|"
    r"tea_room|buffet|(^|_)grill|kebab|chiringuito|canteen|cafeteria|noodle|dim_sum|poke|"
    r"food_stand|food_truck|snack|bubble_tea|juice_bar|dessert|bagel|sandwich|"
    r"hot_dog|chicken_wings|fish_and_chips|gastropub|lounge|wine_bar|tapas_bar|sports_bar)")
NOT_FOOD = re.compile(
    r"(store|supplier|supply|wholesale|delivery_service|school|equipment|distribut|"
    r"manufactur|internet_cafe|repair|rental|consultant|agency|service$|_services|market$|barber|"
    r"vending|catering|bakery|candy|delicatessen|chocolatier|cupcake|pie_shop|butcher|winery$)")
# Tiendas que sí son para comer o tomar algo allí.
SHOP_OK = {"coffee_shop", "ice_cream_shop", "gelato_shop", "frozen_yogurt_shop", "sandwich_shop",
           "dessert_shop", "tea_shop", "bubble_tea_shop", "juice_shop", "churros_shop", "crepe_shop"}


def is_food(cat, basic):
    # Decide la categoría principal; la básica solo si no hay principal.
    v = cat or basic
    if not v:
        return False
    if v in SHOP_OK:
        return True
    if v.endswith("_shop") or NOT_FOOD.search(v):
        return False
    return bool(FOOD.search(v))


con.create_function("is_food", is_food, ["VARCHAR", "VARCHAR"], "BOOLEAN", null_handling="special")

rep("\nEstados de apertura:")
for s_, n in q("SELECT st, count(*) n FROM raw GROUP BY st ORDER BY n DESC LIMIT 10"):
    rep(f"- {s_}: {n:,}")

rep("\nFuentes (todas las categorías):")
for s_, n in q("SELECT s, count(*) n FROM (SELECT unnest(srcs) s FROM raw) GROUP BY s ORDER BY n DESC LIMIT 15"):
    rep(f"- {s_}: {n:,}")

con.execute("CREATE TABLE food AS SELECT * FROM raw WHERE is_food(cat, basic)")
nfood = q("SELECT count(*) FROM food")[0][0]
rep(f"\n## Hostelería (antes de filtrar)\n\nLugares: {nfood:,}")
for c, n in q("SELECT country, count(*) n FROM food GROUP BY country ORDER BY n DESC"):
    rep(f"- {COUNTRY_NAMES.get(c, c)}: {n:,}")
rep("\nCategorías básicas:")
for s_, n in q("SELECT basic, count(*) n FROM food GROUP BY basic ORDER BY n DESC LIMIT 60"):
    rep(f"- {s_}: {n:,}")
rep("\nCategorías principales:")
for s_, n in q("SELECT cat, count(*) n FROM food GROUP BY cat ORDER BY n DESC LIMIT 200"):
    rep(f"- {s_}: {n:,}")
rep("\nConfianza (percentiles 10/25/50/75/90):")
rep("- " + ", ".join(f"{v:.2f}" for v in q(
    "SELECT quantile_cont(conf, [0.1,0.25,0.5,0.75,0.9]) FROM food")[0][0]))
rep("\nCategorías principales descartadas más frecuentes (para revisar):")
for s_, n in q("""SELECT cat, count(*) n FROM raw WHERE NOT is_food(cat, basic)
               GROUP BY cat ORDER BY n DESC LIMIT 80"""):
    rep(f"- {s_}: {n:,}")

# ------------------------------------------------------- 3. Filtrar y limpiar
rows = q("""
SELECT id, name, lat, lon, cat, basic, conf, st, free, loc, pc, region, phone, web, srcs, country
FROM food WHERE name IS NOT NULL AND length(trim(name)) > 1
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
    "cafe": "Cafetería", "coffee_shop": "Cafetería", "tea_shop": "Salón de té", "frozen_yogurt": "Yogur helado", "cafeteria": "Cafetería", "coffee": "Cafetería",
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
for (pid, name, lat, lon, cat, basic, conf, st, free, loc, pc, region, phone, web, srcs, cc) in rows:
    if srcs and any(s and "foursquare" in s.lower() for s in srcs):
        drop["fuente Foursquare"] += 1
        continue
    if st and "closed" in str(st).lower():
        drop["cerrado"] += 1
        continue
    if conf is not None and conf < MIN_CONF:
        drop[f"confianza < {MIN_CONF}"] += 1
        continue
    if (conf or 0) < 0.8 and not (free and re.search(r"\d", free)):
        drop["dudoso (sin dirección completa y confianza < 0,8)"] += 1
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
        "ph": phone or "", "w": web or "", "conf": conf or 0, "n": norm(name), "cc": cc,
    }
    key = f"{math.floor(lon / TILE)}_{math.floor(lat / TILE)}"
    tiles[key].append(rec)

# Foursquare (opcional): se añaden los que no están ya en Overture.
fsq_added = 0
if os.path.exists("fsq_es.parquet"):
    def fsq_cat(label):
        # "Dining and Drinking > Restaurant > Spanish Restaurant" -> "spanish_restaurant"
        last = (label or "").split(">")[-1].strip().lower()
        return re.sub(r"[^a-z0-9]+", "_", last).strip("_")

    fsq_cols = [r[0] for r in con.execute("DESCRIBE SELECT * FROM read_parquet('fsq_es.parquet')").fetchall()]
    cc_col = "cc" if "cc" in fsq_cols else "'ES'"
    # Índice por zona y nombre de lo que ya hay (Overture), para comprobar duplicados rápido.
    name_idx = collections.defaultdict(lambda: collections.defaultdict(list))
    for k_, recs_ in tiles.items():
        for r_ in recs_:
            name_idx[k_][r_["n"]].append((r_["lat"], r_["lon"]))

    def fsq_rows():
        # Por bloques (millones de filas): sin cargarlo todo en memoria de golpe.
        cur = con.execute(
            "SELECT id, name, CAST(lat AS DOUBLE), CAST(lon AS DOUBLE), address, locality, region, postcode, tel, website, label, "
            f"{cc_col} FROM read_parquet('fsq_es.parquet') WHERE name IS NOT NULL AND lat IS NOT NULL")
        while True:
            chunk = cur.fetchmany(200_000)
            if not chunk:
                return
            yield from chunk

    for (pid, name, lat, lon, addr, loc, region, pc, tel, web, lab, fcc) in fsq_rows():
        if (fcc or "ES").upper() not in COUNTRIES:
            continue
        cat = fsq_cat(lab)
        if "bakery" in cat or cat.endswith("_store") or cat.endswith("_shop") and cat not in SHOP_OK:
            continue
        key = f"{math.floor(lon / TILE)}_{math.floor(lat / TILE)}"
        n = norm(name)
        if any(dist_m(p, (lat, lon)) < 80 for p in name_idx[key].get(n, ())):
            drop["Foursquare ya en Overture"] += 1
            continue
        lab_es = label(cat)
        if lab_es not in cat_idx:
            cat_idx[lab_es] = len(cats)
            cats.append(lab_es)
        tiles[key].append({
            "id": f"fsq:{pid}", "name": name.strip(), "lat": round(lat, 5), "lon": round(lon, 5),
            "c": cat_idx[lab_es], "k": kinds.index(kind(cat, None)),
            "a": ", ".join(x for x in [addr, pc, loc] if x), "z": loc or region or "",
            "ph": tel or "", "w": web or "", "conf": 0.7, "n": n, "cc": (fcc or "ES").upper(),
        })
        fsq_added += 1
    del name_idx
    rep(f"\nFoursquare: {fsq_added:,} sitios añadidos")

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
    data = {"v": 1, "p": [[r["id"], r["name"], r["lat"], r["lon"], r["c"], r["k"], r["a"], r["z"], r["ph"], r["w"], r["cc"]]
                          for r in recs]}
    s = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    total_bytes += len(s.encode())
    with open(f"{REL_DIR}/t/{key}.json", "w", encoding="utf-8") as f:
        f.write(s)

# Índice de nombres para buscar en toda España sin depender de servicios externos:
# n/<3 primeras letras de cada palabra del nombre>.json con las mismas filas que las zonas.
STOP = {"bar", "bares", "restaurante", "restaurant", "rest", "cafe", "cafeteria", "the", "los", "las",
        "del", "con", "and", "por", "san", "santa", "casa"}


def words(s):
    s = unicodedata.normalize("NFKD", (s or "").lower())
    s = "".join(c for c in s if not unicodedata.combining(c))
    return [w for w in re.split(r"[^a-z0-9]+", s) if len(w) >= 3]


# Por país: n/<país>/<primeras letras>.json. En países muy grandes, 4 letras (ficheros más pequeños).
per_cc = collections.Counter(r["cc"] for recs in tiles.values() for r in recs)
name_len = {cc: (4 if n > 600_000 else 3) for cc, n in per_cc.items()}
names = {}
for recs in tiles.values():
    for r in recs:
        row = [r["id"], r["name"], r["lat"], r["lon"], r["c"], r["k"], r["a"], r["z"], r["ph"], r["w"], r["cc"]]
        ws = words(r["name"])
        L = name_len[r["cc"]]
        keys = {w[:L] for w in ws if w not in STOP} or {w[:L] for w in ws}
        for k in keys:
            names.setdefault((r["cc"], k), []).append(row)
name_bytes = 0
for (cc, k), rows in names.items():
    os.makedirs(f"{REL_DIR}/n/{cc}", exist_ok=True)
    s_ = json.dumps({"v": 1, "p": rows}, ensure_ascii=False, separators=(",", ":"))
    name_bytes += len(s_.encode())
    with open(f"{REL_DIR}/n/{cc}/{k}.json", "w", encoding="utf-8") as f:
        f.write(s_)
big = sorted(names.items(), key=lambda kv: -len(kv[1]))[:5]
rep(f"\nÍndice de nombres: {len(names)} archivos, {name_bytes/1e6:.1f} MB; los más grandes: "
    + ", ".join(f"{cc}/{k} ({len(v)})" for (cc, k), v in big))

# Ciudades y pueblos (sacados de los propios sitios del catálogo) para "Elegir lugar":
# [nombre, lat, lng, nº de sitios]. Mismo nombre en sitios distintos = entradas distintas.
import math
groups = {}
for recs in tiles.values():
    for r in recs:
        z = (r["z"] or "").strip()
        if not z:
            continue
        key = (r["cc"], "".join(words(z)) or z.lower())
        clusters = groups.setdefault(key, [])
        for c in clusters:
            if abs(c["lat0"] - r["lat"]) < 0.25 and abs(c["lon0"] - r["lon"]) < 0.3:
                c["lats"].append(r["lat"]); c["lons"].append(r["lon"]); c["names"][z] = c["names"].get(z, 0) + 1
                break
        else:
            clusters.append({"lat0": r["lat"], "lon0": r["lon"], "lats": [r["lat"]], "lons": [r["lon"]],
                             "names": {z: 1}})
cities = []
for (gcc, _), clusters in groups.items():
    # Une grupos del mismo nombre que han quedado partidos (ciudades grandes).
    merged = []
    for c in sorted(clusters, key=lambda c: -len(c["lats"])):
        mlat = sorted(c["lats"])[len(c["lats"]) // 2]; mlon = sorted(c["lons"])[len(c["lons"]) // 2]
        for m in merged:
            if abs(m["mlat"] - mlat) < 0.3 and abs(m["mlon"] - mlon) < 0.4:
                m["lats"] += c["lats"]; m["lons"] += c["lons"]
                for k, v in c["names"].items():
                    m["names"][k] = m["names"].get(k, 0) + v
                break
        else:
            merged.append({**c, "mlat": mlat, "mlon": mlon})
    for c in merged:
        n = len(c["lats"])
        if n < 3:
            continue
        lats = sorted(c["lats"]); lons = sorted(c["lons"])
        name = max(c["names"].items(), key=lambda kv: kv[1])[0]
        cities.append([name, round(lats[n // 2], 5), round(lons[n // 2], 5), n, gcc])
# Ciudades con dos nombres (Alicante/Alacant, Donostia/San Sebastián, A Coruña/La Coruña):
# grupos de nombres distintos con el centro casi en el mismo punto (< ~2 km) son la misma.
cities.sort(key=lambda c: -c[3])
_joined = []
for c in cities:
    for j in _joined:
        if j[4] == c[4] and abs(j[1] - c[1]) < 0.018 and abs(j[2] - c[2]) < 0.024:
            if c[3] >= 0.2 * j[3] and c[0].lower() not in j[0].lower():
                j[0] = f"{j[0]} / {c[0]}"
            j[3] += c[3]
            break
    else:
        _joined.append(list(c))
rep(f"Ciudades unidas por tener dos nombres: {len(cities) - len(_joined)}")
cities = sorted(_joined, key=lambda c: -c[3])
os.makedirs(f"{REL_DIR}/cities", exist_ok=True)
for cc in per_cc:
    with open(f"{REL_DIR}/cities/{cc}.json", "w", encoding="utf-8") as f:
        json.dump({"v": 1, "c": [c[:4] for c in cities if c[4] == cc]}, f, ensure_ascii=False, separators=(",", ":"))
# Lista corta de todos los países (ciudades con 10 sitios o más) para buscar un destino.
with open(f"{REL_DIR}/cities-all.json", "w", encoding="utf-8") as f:
    json.dump({"v": 1, "c": [c for c in cities if c[3] >= 10]}, f, ensure_ascii=False, separators=(",", ":"))
rep(f"\nCiudades para elegir lugar: {len(cities)} (las más grandes: "
    + ", ".join(f"{c[0]} {c[3]}" for c in cities[:5]) + ")")
rep("\nSitios por país: " + ", ".join(f"{COUNTRY_NAMES.get(c, c)} {n:,}" for c, n in per_cc.most_common()))

latest = {
    "v": 2, "release": RELEASE, "tile": TILE, "count": kept, "tiles": len(tiles), "names": 3, "cities": 1,
    "countries": {cc: {"name": COUNTRY_NAMES.get(cc, cc), "count": n, "names": name_len[cc]}
                  for cc, n in per_cc.most_common()},
    "cats": cats, "kinds": kinds,
    "fields": ["id", "name", "lat", "lon", "cat", "kind", "address", "zone", "phone", "website", "country"],
    "built": datetime.datetime.now(datetime.UTC).strftime("%Y-%m-%dT%H:%M:%S") + "Z",
    "attribution": "Datos de lugares: Overture Maps Foundation (CDLA Permissive 2.0)"
                   + (" y Foursquare OS Places (Apache 2.0)" if fsq_added else ""),
}
with open(f"{OUT}/catalog/latest.json", "w", encoding="utf-8") as f:
    json.dump(latest, f, ensure_ascii=False, separators=(",", ":"))
with open(f"{REL_DIR}/ATTRIBUTION.txt", "w", encoding="utf-8") as f:
    f.write(f"""Catálogo de lugares de DuelsEat ({RELEASE})

Datos derivados del tema "places" de Overture Maps Foundation (https://overturemaps.org),
publicados bajo la Community Data License Agreement – Permissive, Version 2.0
(https://cdla.dev/permissive-2-0/). Se excluyen registros de Foursquare y de OpenStreetMap.
Modificaciones: filtrado de hostelería (España, Portugal, Francia, Alemania, Reino Unido, Italia
y Estados Unidos), limpieza de cerrados y duplicados.
""")
rep(f"\nTamaño total de las zonas: {total_bytes/1e6:.1f} MB sin comprimir")

with open(f"{OUT}/report.md", "w", encoding="utf-8") as f:
    f.write("\n".join(report) + "\n")
