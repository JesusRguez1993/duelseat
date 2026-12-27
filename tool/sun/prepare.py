"""Paso 1 del sol en terrazas para toda España: reúne las terrazas y planifica el cálculo.

Fuentes de terrazas:
- Madrid: censo de terrazas del Ayuntamiento (CC BY 4.0).
- Barcelona: autorizaciones de terrazas del Ajuntament (CC BY 4.0).
- Resto: bares, restaurantes y cafeterías con terraza marcada en OpenStreetMap
  (outdoor_seating=yes; © colaboradores de OpenStreetMap, ODbL).
Cada terraza se asigna a su municipio (límites de OpenStreetMap) y este al fichero de
edificios del Catastro de ese municipio.

Salida: plan.json (por provincia: municipios, zip del Catastro y terrazas) y
provinces.json (lista para la matriz de GitHub Actions).
"""
import csv
import io
import glob
import json
import os
import re
import subprocess
import zipfile
import sys
from collections import Counter, defaultdict

import requests
from lxml import etree
from pyproj import Transformer
from shapely import STRtree
from shapely.geometry import Point, shape

sys.path.insert(0, os.path.dirname(__file__))
from sunlib import NO_CATASTRO, PROVINCES, dist_m, norm  # noqa: E402

UA = {"User-Agent": "DuelsEat/1.0 (github.com/JesusRguez1993/duelseat)"}
FOOD = {"bar", "pub", "cafe", "restaurant", "biergarten", "fast_food", "ice_cream", "food_court"}
log = []


def rep(s=""):
    log.append(s)
    print(s, flush=True)


def get(url, timeout=600, **kw):
    r = requests.get(url, headers=UA, timeout=timeout, **kw)
    r.raise_for_status()
    return r


def read_csv(raw):
    for enc in ("utf-8-sig", "latin-1"):
        try:
            text = raw.decode(enc)
            break
        except UnicodeDecodeError:
            continue
    first = text.splitlines()[0]
    delim = max([";", "|", ",", "\t"], key=first.count)
    return list(csv.DictReader(io.StringIO(text), delimiter=delim))


def pick(cols, *cands):
    low = {c.lower().strip(): c for c in cols}
    for cand in cands:
        for k, v in low.items():
            if k == cand or k.startswith(cand):
                return v
    return None


def fnum(v):
    try:
        return float((v or "").strip().replace(",", "."))
    except ValueError:
        return None


def inum(v):
    try:
        return int(float((v or "0").replace(",", ".")))
    except ValueError:
        return 0


def equipment(r):
    """Equipamiento declarado en el censo de Madrid: S sombrillas, T toldos, E estufas,
    N nebulizadores, C cerramiento (construcción ligera)."""
    def has(*names):
        for n in names:
            for k, v in r.items():
                if k and k.lower().startswith(n) and inum(v) > 0:
                    return True
        return False
    out = ""
    if has("sombrillas_es", "sombrillas_ra", "sombrillas_pavimento"):
        out += "S"
    if has("toldos_pavimento"):
        out += "T"
    if has("estufas_gas", "estufas_electricas"):
        out += "E"
    if has("nebulizadores"):
        out += "N"
    if has("construccion_ligera"):
        out += "C"
    return out


terraces = []
census_cities = set()
keep_prefixes = []  # censos que no se han podido leer: se conservan sus terrazas anteriores


def census(url, cache):
    """Descarga un censo; si la web no responde (algunas bloquean a GitHub), usa la última
    copia buena guardada en la release (inputs/). Guarda la nueva copia para la próxima vez."""
    os.makedirs("inputs", exist_ok=True)
    path = os.path.join("inputs", cache)
    try:
        raw = get(url, timeout=(30, 300)).content
        open(path, "wb").write(raw)
        return raw
    except Exception as e:  # noqa: BLE001
        if os.path.exists(path) and os.path.getsize(path) > 1000:
            rep(f"{cache}: la web no responde ({str(e)[:80]}); uso la copia guardada")
            return open(path, "rb").read()
        raise

# ----------------------------------------------------------------- Madrid
try:
    rows = read_csv(census("https://datos.madrid.es/dataset/200085-0-censo-locales/resource/"
                           "200085-6-censo-locales/download/200085-6-censo-locales.csv", "madrid.csv"))
    cols = list(rows[0].keys())
    c = {k: pick(cols, *v) for k, v in {
        "id": ["id_terraza"], "local": ["id_local"], "x": ["coordenada_x_local"],
        "y": ["coordenada_y_local"], "xa": ["coordenada_x_agrupacion"], "ya": ["coordenada_y_agrupacion"],
        "name": ["rotulo"], "st": ["id_situacion_terraza"], "lst": ["id_situacion_local"],
        "ubic": ["desc_ubicacion_terraza"], "mesas": ["mesas_es"], "mesas_ra": ["mesas_ra"],
        "vial": ["desc_nombre", "desc_vial_edificio"], "num": ["nom_num", "num_edificio"],
        "clase": ["desc_clase", "clase_vial_edificio"], "hfin": ["hora_fin_lj_es"],
        "hfin_vs": ["hora_fin_vs_es"], "per": ["desc_periodo_terraza"]}.items()}
    to_wgs = Transformer.from_crs("EPSG:25830", "EPSG:4326", always_xy=True)
    seen, n0 = set(), len(terraces)
    for r in rows:
        if c["st"] and (r.get(c["st"]) or "").strip() not in ("1", ""):
            continue
        if c["lst"] and (r.get(c["lst"]) or "").strip() not in ("1", ""):
            continue
        x, y = fnum(r.get(c["x"])), fnum(r.get(c["y"]))
        if not x or x < 1000:
            x, y = fnum(r.get(c["xa"])), fnum(r.get(c["ya"]))
        if not x or x < 1000 or not y:
            continue
        key = (r.get(c["local"]) or "").strip()
        if key in seen:
            continue
        seen.add(key)
        name = (r.get(c["name"]) or "").strip()
        if norm(name) in {"rotulo no informado", "s r", "sr", "sin rotulo", "no informado"}:
            name = ""
        lon, lat = to_wgs.transform(x, y)
        terraces.append({
            "id": f"M:{(r.get(c['id']) or key).strip()}", "src": "madrid",
            "name": name.title() if name.isupper() else name, "lat": lat, "lon": lon,
            "ubic": (r.get(c["ubic"]) or "").strip().capitalize(),
            "mesas": max(inum(r.get(c["mesas"])), inum(r.get(c["mesas_ra"]))),
            "addr": " ".join(v for v in [(r.get(c["clase"]) or "").strip().title(),
                                         (r.get(c["vial"]) or "").strip().title(),
                                         (r.get(c["num"]) or "").strip().lstrip("0")] if v),
            "close": (r.get(c["hfin"]) or "")[:5], "close_vs": (r.get(c["hfin_vs"]) or "")[:5],
            "season": (r.get(c["per"]) or "").strip().capitalize(), "exact": False,
            "eq": equipment(r),
        })
    census_cities.add("28079")
    rep(f"Madrid (censo): {len(terraces) - n0:,} terrazas")
except Exception as e:  # noqa: BLE001
    rep(f"Madrid (censo): ERROR {e} · se conservan las terrazas de Madrid de la versión anterior")
    keep_prefixes.append("M")

# -------------------------------------------------------------- Barcelona
BCN_LOCAL = os.path.join(os.path.dirname(__file__), "data", "barcelona.csv")
try:
    if os.path.exists(BCN_LOCAL):
        # Copia descargada a mano (la web del Ajuntament bloquea las descargas desde GitHub).
        url = BCN_LOCAL
        rows = read_csv(open(BCN_LOCAL, "rb").read())
    else:
        pkg = get("https://opendata-ajuntament.barcelona.cat/data/api/3/action/package_show"
                  "?id=terrasses-comercos-vigents").json()["result"]
        res = [r for r in pkg["resources"] if (r.get("format") or "").lower() == "csv"]
        res.sort(key=lambda r: r.get("name") or r.get("url"))
        url = res[-1]["url"]
        rows = read_csv(get(url).content)
    cols = list(rows[0].keys())
    rep(f"Barcelona: {url.split('/')[-1]} · columnas: {', '.join(cols)}")
    c_lat = pick(cols, "latitud", "lat")
    c_lon = pick(cols, "longitud", "lon")
    c_x = pick(cols, "x_etrs89", "x_utm_etrs89", "coord_x", "x")
    c_y = pick(cols, "y_etrs89", "y_utm_etrs89", "coord_y", "y")
    # Coincidencia exacta: "nom" o "codi" a secas casarían con NOM_DISTRICTE o CODI_BARRI.
    exact = lambda *cs: next((c for c in cols for k in cs if c.lower().strip() == k), None)  # noqa: E731
    c_name = exact("emplacament_nom", "nom_establiment", "nom_comercial", "establiment",
                   "rao_social", "nom")
    c_addr = exact("emplacament_adreca", "adreca", "emplacament", "carrer", "nom_via")
    c_num = exact("num_policia", "numero")
    c_id = exact("id_terrassa", "id")
    c_season = exact("vigencia")
    c_t = pick(cols, "taules", "num_taules", "taula")
    c_tipus = pick(cols, "emplacament_tipus", "tipus_emplacament", "tipus_via", "ubicacio")
    to_wgs31 = Transformer.from_crs("EPSG:25831", "EPSG:4326", always_xy=True)
    n0, seen = len(terraces), set()
    for i, r in enumerate(rows):
        lat = fnum(r.get(c_lat)) if c_lat else None
        lon = fnum(r.get(c_lon)) if c_lon else None
        if not (lat and lon and 40 < lat < 43):
            x, y = (fnum(r.get(c_x)) if c_x else None), (fnum(r.get(c_y)) if c_y else None)
            if x and y and x > 1000:
                lon, lat = to_wgs31.transform(x, y)
            else:
                continue
        key = f"{round(lat, 5)},{round(lon, 5)}"
        if key in seen:
            continue
        seen.add(key)
        name = (r.get(c_name) or "").strip() if c_name else ""
        terraces.append({
            "id": f"B:{r.get(c_id)}" if c_id and r.get(c_id) else f"B:{round(lat, 5)},{round(lon, 5)}", "src": "barcelona",
            "name": name.title() if name.isupper() else name, "lat": lat, "lon": lon,
            "ubic": (r.get(c_tipus) or "").strip().capitalize() if c_tipus else "",
            "mesas": inum(r.get(c_t)) if c_t else 0,
            "addr": " ".join(v for v in [(r.get(c_addr) or "").strip().title() if c_addr else "",
                                         (r.get(c_num) or "").strip() if c_num else ""] if v),
            "close": "", "close_vs": "",
            "season": (r.get(c_season) or "").strip().capitalize() if c_season else "",
            # Las coordenadas de Barcelona son de la propia terraza.
            "exact": True,
        })
    if len(terraces) - n0 > 0:
        census_cities.add("08019")
    rep(f"Barcelona (autorizaciones): {len(terraces) - n0:,} terrazas "
        f"(lat={c_lat} lon={c_lon} x={c_x} y={c_y} nombre={c_name})")
except Exception as e:  # noqa: BLE001
    rep(f"Barcelona: ERROR {e}")

# ---------------------------------------------------------- OpenStreetMap
# España peninsular y Baleares (Geofabrik "spain") + Canarias (Geofabrik la pone en África).
PBFS = []
for fname, url in [("spain.osm.pbf", "https://download.geofabrik.de/europe/spain-latest.osm.pbf"),
                   ("canarias.osm.pbf", "https://download.geofabrik.de/africa/canary-islands-latest.osm.pbf")]:
    try:
        if not os.path.exists(fname):
            with get(url, stream=True) as r, open(fname, "wb") as f:
                for chunk in r.iter_content(1 << 22):
                    f.write(chunk)
        PBFS.append(fname)
        rep(f"OpenStreetMap {fname}: {os.path.getsize(fname) / 1e9:.2f} GB")
    except Exception as e:  # noqa: BLE001
        rep(f"OpenStreetMap {fname}: ERROR {e}")

# Sin OpenStreetMap de España no hay terrazas ni municipios: mejor parar que publicar a medias
# (pasó el 27-12-2026 con un corte de red en GitHub; el merge conservó lo anterior, pero sin enlaces).
if "spain.osm.pbf" not in PBFS:
    print("::error::No se pudo descargar OpenStreetMap de España: se para el cálculo sin tocar nada.")
    sys.exit(1)


def osmium(*args):
    subprocess.run(["osmium", *args], check=True)


def osm_extract(filt, out, geoms, attrs=True):
    """Filtra todos los PBF y junta el resultado en un geojsonseq."""
    with open(out, "w", encoding="utf-8") as dst:
        for i, pbf in enumerate(PBFS):
            osmium("tags-filter", pbf, filt, "-o", f"f{i}.pbf", "--overwrite")
            args = ["export", f"f{i}.pbf", "-f", "geojsonseq", "-o", f"f{i}.geojsonseq", "--overwrite",
                    f"--geometry-types={geoms}"]
            if attrs:
                args += ["-a", "type,id"]
            osmium(*args)
            dst.write(open(f"f{i}.geojsonseq", encoding="utf-8").read())


osm_extract("nwr/outdoor_seating=yes", "os.geojsonseq", "point,polygon")
osm_food = []
for line in open("os.geojsonseq", encoding="utf-8"):
    line = line.strip().lstrip("\x1e")
    if not line:
        continue
    f = json.loads(line)
    p = f.get("properties") or {}
    if p.get("amenity") not in FOOD:
        continue
    try:
        g = shape(f["geometry"])
    except Exception:  # noqa: BLE001
        continue
    pt = g if g.geom_type == "Point" else g.representative_point()
    addr = " ".join(v for v in [p.get("addr:street", ""), p.get("addr:housenumber", "")] if v)
    osm_food.append({
        "id": f"O:{str(p.get('@type', 'x'))[:1]}{p.get('@id') or len(osm_food)}", "src": "osm",
        "name": p.get("name", ""), "lat": pt.y, "lon": pt.x, "ubic": "", "mesas": 0,
        "addr": addr, "close": "", "close_vs": "", "season": "",
        # Un punto de OSM suele estar en el local; un polígono de terraza sería exacto.
        "exact": False,
    })
rep(f"OpenStreetMap: {len(osm_food):,} bares y restaurantes con terraza marcada")

# ------------------------------------------------------------- Municipios
osm_extract("r/admin_level=8", "admin.geojsonseq", "polygon", attrs=False)
munis, mgeom = [], []
allnames = defaultdict(set)  # todos los nombres vistos para cada código INE
for line in open("admin.geojsonseq", encoding="utf-8"):
    line = line.strip().lstrip("\x1e")
    if not line:
        continue
    f = json.loads(line)
    p = f.get("properties") or {}
    ine = (p.get("ine:municipio") or p.get("ref:ine") or "").strip()[:5]
    if not re.fullmatch(r"\d{5}", ine):
        continue
    try:
        g = shape(f["geometry"])
    except Exception:  # noqa: BLE001
        continue
    own = {p[k] for k in ("name", "name:es", "name:ca", "name:gl", "name:eu", "official_name", "alt_name")
           if p.get(k)}
    munis.append({"ine": ine, "name": p.get("name", ""), "alt": p.get("name:es", ""), "area": g.area,
                  "names": own})
    mgeom.append(g)
    allnames[ine] |= own
mtree = STRtree(mgeom)
rep(f"Municipios con código INE: {len(munis):,}")

cat_places = []  # solo sitios con terraza conocida (censos y OpenStreetMap)
all_t = terraces + osm_food + cat_places
# ---------------------------------------------------------------- Árboles
# Árboles de OpenStreetMap (natural=tree) a menos de ~35 m de cada sitio: dan sombra en
# verano. Altura y copa si vienen en OSM; si no, 7 m de alto y 2,5 m de radio de copa.
def meters(v, default):
    try:
        x = float(str(v).lower().replace("m", "").replace(",", ".").strip())
        return x if 0.5 < x < 60 else default
    except ValueError:
        return default


tree_pts, tree_info = [], []
try:
    osm_extract("n/natural=tree", "trees.geojsonseq", "point", attrs=False)
    for line in open("trees.geojsonseq", encoding="utf-8"):
        line = line.strip().lstrip("\x1e")
        if not line:
            continue
        f = json.loads(line)
        p = f.get("properties") or {}
        lon, lat = f["geometry"]["coordinates"][:2]
        h = meters(p.get("height"), 7.0)
        r = meters(p.get("diameter_crown") or p.get("crown_diameter"), 5.0) / 2
        tree_pts.append(Point(lon, lat))
        tree_info.append([round(lon, 6), round(lat, 6), round(h, 1), round(r, 1)])
    ttree = STRtree(tree_pts) if tree_pts else None
    with_trees = 0
    for t in all_t:
        if ttree is None:
            break
        idx = ttree.query(Point(t["lon"], t["lat"]).buffer(0.0004))
        if len(idx):
            t["trees"] = [tree_info[int(i)] for i in idx[:40]]
            with_trees += 1
    rep(f"Árboles de OpenStreetMap: {len(tree_pts):,} · sitios con árboles cerca: {with_trees:,}")
    del tree_pts
except Exception as e:  # noqa: BLE001
    rep(f"Árboles: ERROR {e}")

skip = Counter()
by_muni = defaultdict(list)
for t in all_t:
    hits = mtree.query(Point(t["lon"], t["lat"]), predicate="within")
    if len(hits) == 0:
        skip["fuera de España o sin municipio"] += 1
        continue
    # Si hay varios (municipio y una pedanía con el mismo código), el más grande.
    m = max((munis[int(h)] for h in hits), key=lambda x: x["area"])
    if t["src"] == "osm" and m["ine"] in census_cities:
        skip["OSM en ciudad con censo oficial"] += 1
        continue
    t["ine"] = m["ine"]
    by_muni[m["ine"]].append(t)
# Nombre "oficial" de cada código: el del polígono más grande con ese código.
names = {}
for m in sorted(munis, key=lambda x: x["area"]):
    names[m["ine"]] = m
for k, n in skip.most_common():
    rep(f"- descartadas: {k}: {n:,}")

# --------------------------------------------------- Catastro por provincia
ATOMS = ["http://www.catastro.hacienda.gob.es/INSPIRE/buildings/ES.SDGC.BU.atom.xml",
         "https://www.catastro.hacienda.gob.es/INSPIRE/buildings/ES.SDGC.BU.atom.xml"]
main = None
for u in ATOMS:
    try:
        main = get(u, timeout=(30, 180)).content
        break
    except Exception as e:  # noqa: BLE001
        rep(f"Índice del Catastro no responde ({u}): {e}")
ZONES_ONLY = main is None

# Ficheros de edificios subidos a mano a la release "sun" (cuando el Catastro bloquea a GitHub).
# Nombres admitidos: el original del Catastro "A.ES.SDGC.BU.08900.zip" (código del Catastro;
# las capitales llevan 900) o "bu-<INE>.zip". La lista la deja el flujo en inputs/manual_zips.txt.
CAPITAL_INE = {"08": "08019", "28": "28079", "46": "46250", "41": "41091", "29": "29067",
               "48": "48020", "50": "50297", "03": "03014", "07": "07040", "15": "15030"}
MANUAL = {}


def zip_ine(name):
    """Municipio (INE) de un zip de edificios del Catastro, por la posición de sus edificios."""
    try:
        os.makedirs("inputs/bu", exist_ok=True)
        path = f"inputs/bu/{name}"
        subprocess.run(["gh", "release", "download", "sun", "-p", name, "-O", path, "--clobber"],
                       check=True, capture_output=True)
        zf = zipfile.ZipFile(path)
        gml = [n for n in zf.namelist() if n.lower().endswith(".gml")]
        gml.sort(key=lambda n: ("part" in n.lower(), n))
        head = zf.open(gml[0]).read(4_000_000).decode("utf-8", "ignore")
        epsg = re.search(r"EPSG::?(\d{4,5})", head)
        tr = Transformer.from_crs(f"EPSG:{epsg.group(1) if epsg else 25830}", "EPSG:4326", always_xy=True)
        votes = Counter()
        for mm in re.finditer(r"<gml:pos(?:List)?[^>]*>\s*([-\d.]+)\s+([-\d.]+)", head):
            lon, lat = tr.transform(float(mm.group(1)), float(mm.group(2)))
            for h in mtree.query(Point(lon, lat), predicate="within"):
                votes[munis[int(h)]["ine"]] += 1
            if sum(votes.values()) >= 400:
                break
        os.remove(path)
        if votes:
            ine, n = votes.most_common(1)[0]
            rep(f"{name} → municipio {ine} ({n} de {sum(votes.values())} puntos)")
            return ine
    except Exception as e:  # noqa: BLE001
        rep(f"{name}: no se pudo leer ({e})")
    return None


if os.path.exists("inputs/manual_zips.txt"):
    for name in open("inputs/manual_zips.txt").read().split():
        m1 = re.fullmatch(r"A\.ES\.SDGC\.BU\.(\d{2})(\d{3})\.zip", name)
        m2 = re.fullmatch(r"bu-(\d{5})\.zip", name)
        if m2:
            MANUAL[m2.group(1)] = name
        elif m1 and m1.group(2) == "900" and m1.group(1) in CAPITAL_INE:
            MANUAL[CAPITAL_INE[m1.group(1)]] = name
        elif m1:
            # El código del Catastro no es el del INE: se averigua el municipio mirando dónde
            # caen los edificios del fichero (sin tener que renombrarlo a mano).
            ine = zip_ine(name)
            if ine:
                MANUAL[ine] = name
            else:
                rep(f"No sé de qué municipio es {name}: se ignora")
    if MANUAL:
        rep(f"Edificios subidos a mano: {', '.join(f'{k} ({v})' for k, v in sorted(MANUAL.items()))}")
if ZONES_ONLY:
    # La web de descargas del Catastro no responde desde GitHub (pasa a veces): se calcula todo
    # con su servicio de consulta por zonas (WFS), más lento pero en otro servidor.
    rep("Catastro sin descargas: todo se calcula por zonas (WFS)")


def links(xml):
    return [l.get("href") for l in etree.fromstring(xml).iter("{*}link") if l.get("href")]


main_links = links(main) if main else []
ARTICLES = {"la", "las", "el", "els", "los", "l", "les", "lo", "o", "os", "a", "as", "sa", "ses",
            "es", "s", "d", "de", "del", "y", "i"}


def name_tokens(s):
    return {w for w in norm(s).split() if w not in ARTICLES}


def name_variants(*ss):
    out = []
    for s in ss:
        for part in re.split(r"[/\-]| - ", s or ""):
            if part.strip():
                out.append(name_tokens(part))
    return [v for v in out if v]


def match(ine, entries):
    """Municipio de OSM → fichero del Catastro.
    1) mismo código, si el nombre se parece (el del Catastro coincide con el INE salvo en
       las capitales, que son PP900, y en algunas provincias);
    2) todas las palabras del nombre del Catastro están en los nombres del municipio
       ("ALICANTE ALACANT" ⊆ "Alacant / Alicante"), con un único candidato;
    3) muy parecido sin espacios (el Catastro cambia la ç por un espacio: "POLLEN A").
    Solo con los nombres del polígono principal de ese código."""
    import difflib
    main = names[ine]
    own = main.get("names", set()) | {main["name"], main["alt"]}
    for pool in (own,):  # los nombres de pedanías llevaban a otros municipios: no se usan
        vs = name_variants(*pool)
        union = set().union(*vs) if vs else set()
        if not vs:
            continue
        # (El código del Catastro no coincide con el del INE en muchas provincias: no se usa.)
        # Todas las palabras del Catastro están en el nombre, y alguna variante completa del
        # nombre está en el del Catastro ("San Bartolomé de Tirajana" ≠ "SAN BARTOLOME").
        full = [e for e in entries if name_tokens(e["name"]) and name_tokens(e["name"]) <= union
                and any(v <= name_tokens(e["name"]) for v in vs)]
        if len(full) == 1:
            return full[0]
        if len(full) > 1:  # el que más palabras comparte
            full.sort(key=lambda e: -len(name_tokens(e["name"])))
            if len(name_tokens(full[0]["name"])) > len(name_tokens(full[1]["name"])):
                return full[0]
        best, best_s = None, 0.0
        for e in entries:
            ev = name_tokens(e["name"])
            for v in vs:
                s = difflib.SequenceMatcher(None, "".join(sorted(v)), "".join(sorted(ev))).ratio()
                if s > best_s:
                    best, best_s = e, s
        if best_s >= 0.86:
            return best
    return None


def guess(prov, ine):
    """Municipios que no salen en el índice: probamos la dirección directamente."""
    for n in sorted(allnames.get(ine, ()) | {names[ine]["name"], names[ine]["alt"]} - {""}, key=len):
        for part in re.split(r"[/\-]| - ", n):
            up = norm(part).upper().strip()
            if not up:
                continue
            url = (f"https://www.catastro.hacienda.gob.es/INSPIRE/Buildings/{prov}/{ine}-"
                   f"{requests.utils.quote(up)}/A.ES.SDGC.BU.{ine}.zip")
            try:
                # Debe ser un zip de verdad (el Catastro responde 200 con una página de error).
                with requests.get(url, headers=UA, timeout=(20, 60), stream=True) as r:
                    if r.status_code == 200 and next(r.iter_content(4), b"")[:2] == b"PK":
                        return {"code": ine, "name": up, "zip": url}
            except Exception:  # noqa: BLE001
                pass
    return None


# ------------------------------------------- Reutilizar la versión anterior
# El horizonte de una terraza solo depende de los edificios de alrededor, así que lo
# calculado vale de un año a otro. Se reutiliza si la terraza ya estaba (mismo id, a menos
# de 30 m) y se calculó con el método actual (con la segunda fachada de las esquinas).
# Se recalcula todo con FULL=1 o si cambian los edificios del municipio (fecha del Catastro).
METHOD = 2  # 2 = con la segunda fachada de las esquinas (campo 17 de cada fila)
prev = {}
prev_rows = []
for f in glob.glob("previous/sun/*/t/*.json"):
    for row in json.load(open(f, encoding="utf-8"))["p"]:
        prev_rows.append(row)
        if os.environ.get("FULL", "") != "1" and len(row) > 17 and (row[17] or 0) >= METHOD and row[4]:
            prev[str(row[0])] = row
prev_ine = {}
for row in prev_rows:
    hits = mtree.query(Point(row[3], row[2]), predicate="within")
    if len(hits):
        prev_ine[str(row[0])] = max((munis[int(h)] for h in hits), key=lambda x: x["area"])["ine"]
have_any = {str(r[0]) for r in prev_rows if len(r) > 4 and r[4]}
del prev_rows
rep(f"Versión anterior: {len(prev_ine):,} terrazas, {len(prev):,} reutilizables")
# Municipios con terrazas que aún no tienen sol calculado (para saber qué zips bajar a mano).
missing = sorted(((ine, sum(1 for t in ts if str(t["id"]) not in have_any)) for ine, ts in by_muni.items()),
                 key=lambda x: -x[1])
missing = [(i, n) for i, n in missing if n > 0]
rep(f"Sin sol calculado: {sum(n for _, n in missing):,} terrazas en {len(missing):,} municipios")
for ine, n in missing:
    rep(f"Sin dato: {ine} {names[ine]['name'] if ine in names else ''} · {n}")
reuse = []


def split_reuse(ts):
    todo = []
    for t in ts:
        row = prev.get(str(t["id"]))
        if row and dist_m(t["lat"], t["lon"], row[2], row[3]) <= 30:
            r = {k: v for k, v in t.items() if k not in ("trees", "exact")}
            r.update(lat=row[2], lon=row[3], hz=row[4], cat=row[5] or t.get("cat", ""), name=t.get("name") or row[1],
                     tz=row[14], hz2=row[15], tz2=row[16], mv=row[17], how="anterior", _prev=bool(row[5]))
            reuse.append(r)
        else:
            todo.append(t)
    return todo


plan = defaultdict(list)
stats = defaultdict(Counter)
unmatched = []
for ine in list(by_muni):
    n0 = len(by_muni[ine])
    by_muni[ine] = split_reuse(by_muni[ine])
    stats[ine[:2]]["reutilizadas"] += n0 - len(by_muni[ine])
    if not by_muni[ine]:
        del by_muni[ine]
for prov in sorted({ine[:2] for ine in by_muni}):
    munis_p = [ine for ine in by_muni if ine[:2] == prov]
    n = sum(len(by_muni[i]) for i in munis_p)
    stats[prov]["terrazas"] = n
    stats[prov]["sin confirmar"] = sum(1 for i in munis_p for t in by_muni[i] if t.get("u"))
    for ine in [i for i in munis_p if i in MANUAL]:
        plan[prov].append({"code": ine, "name": names[ine]["name"], "zip": "release:" + MANUAL[ine],
                           "ine": ine, "terraces": by_muni[ine]})
        stats[prov]["a calcular"] += len(by_muni[ine])
        munis_p.remove(ine)
    if not munis_p:
        continue
    if prov in NO_CATASTRO:
        # Catastro foral: un único bloque con toda la provincia (compute.py baja sus edificios).
        plan[prov].append({"code": prov, "name": PROVINCES.get(prov, prov), "zip": "", "ine": "",
                           "foral": prov, "terraces": [t for i in munis_p for t in by_muni[i]]})
        stats[prov]["a calcular"] += n
        continue
    if ZONES_ONLY:
        for ine in munis_p:
            plan[prov].append({"code": ine, "name": names[ine]["name"], "zip": "", "ine": ine,
                               "wfs": True, "budget": 9000, "terraces": by_muni[ine]})
            stats[prov]["a calcular"] += len(by_muni[ine])
        continue
    plinks = [l for l in main_links if re.search(rf"atom_{prov}\.xml$", l)]
    if not plinks:
        stats[prov]["sin índice provincial"] = n
        continue
    try:
        entries = []
        for l in links(get(plinks[0]).content):
            m = re.search(r"/(\d{5})-([^/]+)/[^/]+\.zip$", l)
            if m:
                entries.append({"code": m.group(1), "name": requests.utils.unquote(m.group(2)), "zip": l})
    except Exception as e:  # noqa: BLE001
        rep(f"{PROVINCES.get(prov, prov)}: índice provincial con error {e}")
        stats[prov]["sin índice provincial"] = n
        continue
    for ine in munis_p:
        e = match(ine, entries) or guess(prov, ine)
        if e is None:
            # Sin fichero del municipio: edificios por zonas con el WFS del Catastro.
            plan[prov].append({"code": ine, "name": names[ine]["name"], "zip": "", "ine": ine,
                               "wfs": True, "terraces": by_muni[ine]})
            stats[prov]["a calcular"] += len(by_muni[ine])
            unmatched.append(f"{names[ine]['name']} ({PROVINCES.get(prov, prov)}, {len(by_muni[ine])}) → por zonas")
            continue
        plan[prov].append({"code": e["code"], "name": e["name"], "zip": e["zip"], "ine": ine,
                           "terraces": by_muni[ine]})
        stats[prov]["a calcular"] += len(by_muni[ine])

# Por zonas (WFS) es lento: los municipios grandes se reparten en trozos de ~350 terrazas
# cercanas entre sí, cada uno en un trabajo en paralelo ("08", "08-2", "08-3"…).
SHARD = 350
for prov in list(plan):
    keep, extra = [], []
    for m in plan[prov]:
        if not m.get("wfs") or len(m["terraces"]) <= SHARD:
            keep.append(m)
            continue
        ts = sorted(m["terraces"], key=lambda t: (round(t["lat"] / 0.01), t["lon"]))
        parts = [ts[i:i + SHARD] for i in range(0, len(ts), SHARD)]
        keep.append({**m, "terraces": parts[0]})
        extra += [{**m, "terraces": p} for p in parts[1:]]
    plan[prov] = keep
    for i, m in enumerate(extra):
        plan[f"{prov}-{i + 2}"] = [m]
rep(f"Reutilizadas de la versión anterior: {len(reuse):,} · a calcular: {sum(len(m['terraces']) for p in plan.values() for m in p):,}")
provs = sorted(plan.keys(), key=lambda p: -sum(len(m["terraces"]) for m in plan[p]))
only = [p.strip().zfill(2) for p in os.environ.get("ONLY_PROVINCES", "").split(",") if p.strip()]
if only:
    provs = [p for p in provs if p[:2] in only]
    rep(f"Solo se repiten las provincias: {', '.join(provs)}")
json.dump({"plan": plan, "stats": stats, "unmatched": unmatched, "log": log, "reuse": reuse,
           "keep_prefixes": keep_prefixes, "computed": provs, "prev_ine": prev_ine},
          open("plan.json", "w", encoding="utf-8"), ensure_ascii=False)
json.dump(provs, open("provinces.json", "w"))
rep(f"Provincias a calcular: {len(provs)} · terrazas: {sum(s['a calcular'] for s in stats.values()):,}")
rep(f"Municipios sin enlazar con el Catastro: {len(unmatched)}")
