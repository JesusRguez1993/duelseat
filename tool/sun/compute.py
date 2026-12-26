"""Paso 2 del sol en terrazas: calcula el horizonte de las terrazas de una provincia.

Uso: python compute.py <provincia>   (lee plan.json; escribe results_<provincia>.jsonl)
Descarga los edificios del Catastro de cada municipio con terrazas y, para cada terraza,
la sitúa delante de su fachada y calcula la elevación de los edificios en cada dirección.
"""
import base64
import gzip
import json
import math
import multiprocessing as mp
import os
import sys
import time
import zipfile

import numpy as np
import requests
from pyproj import Proj, Transformer
from shapely.geometry import Point

sys.path.insert(0, os.path.dirname(__file__))
from sunlib import FORAL, H0, City, read_buildings  # noqa: E402

UA = {"User-Agent": "DuelsEat/1.0 (github.com/JesusRguez1993/duelseat)"}
prov = sys.argv[1]
plan = json.load(open("plan.json", encoding="utf-8"))["plan"].get(prov, [])
out = open(f"results_{prov}.jsonl", "w", encoding="utf-8")

CITY = None
FWD = None
BACK = None
PROJ = None


def work(t):
    """Se ejecuta en procesos hijos: solo shapely y numpy (pyproj se usa en el proceso
    principal, antes y después, porque no es seguro tras un fork y puede bloquearse)."""
    pt, how = CITY.place(Point(t["_x"], t["_y"]), t.get("ubic", ""), exact=t.get("exact", False))
    gamma = t["_g"]
    hz = CITY.horizon(pt, gamma)
    b = np.clip(np.round(hz * 2), 0, 180).astype(np.uint8).tobytes()
    tz = ""
    if t.get("_tp"):
        th = tree_horizon(pt, gamma, t["_tp"])
        if th.max() > 0:
            tz = base64.b64encode(np.clip(np.round(th * 2), 0, 180).astype(np.uint8).tobytes()).decode()
    # Local en esquina: la terraza puede estar en cualquiera de las dos fachadas.
    hz2 = tz2 = ""
    if not t.get("exact") and how in ("acera/calle", "fuera, se mantiene", "plaza"):
        p2 = CITY.corner(Point(t["_x"], t["_y"]), pt, t.get("ubic", ""))
        if p2 is not None:
            h2 = CITY.horizon(p2, gamma)
            hz2 = base64.b64encode(np.clip(np.round(h2 * 2), 0, 180).astype(np.uint8).tobytes()).decode()
            if t.get("_tp"):
                th2 = tree_horizon(p2, gamma, t["_tp"])
                if th2.max() > 0:
                    tz2 = base64.b64encode(np.clip(np.round(th2 * 2), 0, 180).astype(np.uint8).tobytes()).decode()
    r = {k: v for k, v in t.items() if k not in ("lat", "lon", "exact", "trees", "_x", "_y", "_g", "_tp")}
    r.update(_px=pt.x, _py=pt.y, hz=base64.b64encode(b).decode(), how=how, tz=tz, hz2=hz2, tz2=tz2, mv=2)
    return r


def tree_horizon(pt, gamma, trees):
    """Elevación de las copas de los árboles cercanos (x, y ya proyectados) en cada grado."""
    out = np.zeros(360)
    for x, y, h, rad in trees:
        dx, dy = x - pt.x, y - pt.y
        d = math.hypot(dx, dy)
        if d < 1.0 or d > 40 or h <= H0:
            continue
        az = (math.degrees(math.atan2(dx, dy)) + gamma) % 360
        elev = math.degrees(math.atan2(h - H0, d))
        half = math.degrees(math.atan2(rad, d))
        for a in range(int(math.floor(az - half)), int(math.ceil(az + half)) + 1):
            out[a % 360] = max(out[a % 360], elev)
    return np.clip(out, 0, 89.5)


def prepare_points(ts):
    """Proyecta en el proceso principal las terrazas y sus árboles (pyproj, en bloque)."""
    lons = np.array([t["lon"] for t in ts]); lats = np.array([t["lat"] for t in ts])
    xs, ys = FWD.transform(lons, lats)
    gam = PROJ.get_factors(lons, lats).meridian_convergence
    tl = [(i, tr) for i, t in enumerate(ts) for tr in (t.get("trees") or [])]
    if tl:
        tx, ty = FWD.transform(np.array([tr[0] for _, tr in tl]), np.array([tr[1] for _, tr in tl]))
    out = []
    for i, t in enumerate(ts):
        u = dict(t)
        u["_x"], u["_y"], u["_g"], u["_tp"] = float(xs[i]), float(ys[i]), float(np.atleast_1d(gam)[i]), []
        out.append(u)
    for k, (i, tr) in enumerate(tl):
        out[i]["_tp"].append((float(tx[k]), float(ty[k]), tr[2], tr[3]))
    return out


def finish(results):
    """Vuelve a lat/lon en el proceso principal."""
    if not results:
        return results
    lon, lat = BACK.transform(np.array([r["_px"] for r in results]), np.array([r["_py"] for r in results]))
    for r, lo, la in zip(results, lon, lat):
        r.pop("_px"); r.pop("_py")
        r["lat"], r["lon"] = round(float(la), 6), round(float(lo), 6)
    return results


def download(url, path):
    if url.startswith("release:"):  # subido a mano a la release "sun" de GitHub
        import subprocess
        subprocess.run(["gh", "release", "download", "sun", "-p", url[8:], "-O", path, "--clobber"], check=True)
        with open(path, "rb") as f:
            if f.read(2) != b"PK":
                raise RuntimeError(f"{url[8:]} no es un zip")
        return
    if os.path.exists(url):  # pruebas locales
        import shutil
        shutil.copy(url, path)
        return
    for attempt in range(4):
        try:
            # Conectar rápido o fallar (el Catastro a veces no responde); leer con calma.
            with requests.get(url, headers=UA, timeout=(20, 120), stream=True) as r:
                r.raise_for_status()
                start = time.time()
                with open(path, "wb") as f:
                    for chunk in r.iter_content(1 << 20):
                        f.write(chunk)
                        # Una descarga que se arrastra (bytes a cuentagotas) no se queda horas.
                        if time.time() - start > 900:
                            raise TimeoutError("descarga demasiado lenta (más de 15 min)")
            return
        except Exception:  # noqa: BLE001
            if attempt == 3:
                raise
            time.sleep(10 * (attempt + 1))


t0 = time.time()
done = 0
failed = []


def foral_buildings(prov):
    """Todos los edificios de una provincia con catastro foral, en EPSG:25830."""
    from lxml import etree
    cfg = FORAL[prov]
    zips = list(cfg.get("zips", []))
    if "feed" in cfg:
        r = requests.get(cfg["feed"], headers=UA, timeout=(20, 300))
        r.raise_for_status()
        for l in etree.fromstring(r.content).iter("{*}link"):
            h = l.get("href") or ""
            if h.lower().endswith(".zip") and h not in zips:
                zips.append(h)
    polys, heights = [], []
    for i, url in enumerate(zips):
        path = f"foral_{prov}_{i}.zip"
        download(url, path)
        zf = zipfile.ZipFile(path)
        for n in zf.namelist():
            if not n.lower().endswith(".gml") or (cfg.get("only") and n != cfg["only"]):
                continue
            with zf.open(n) as f:
                p, h, _ = read_buildings(f, tag="Building", target=25830)
            polys += p
            heights += list(h)
        os.remove(path)
    print(f"Catastro foral {prov}: {len(zips)} ficheros, {len(polys):,} edificios", flush=True)
    return polys, np.array(heights), 25830


def wfs_buildings(ts, budget=1500):
    """Edificios alrededor de las terrazas, por cuadrados de 500 m (+300 m de margen),
    con el WFS de edificios del Catastro (para municipios sin fichero de descarga)."""
    import io
    lon0 = float(np.mean([t["lon"] for t in ts]))
    epsg = 25829 if lon0 < -6 else (25831 if lon0 > 0 else 25830)
    tr = Transformer.from_crs("EPSG:4326", f"EPSG:{epsg}", always_xy=True)
    xs, ys = tr.transform(np.array([t["lon"] for t in ts]), np.array([t["lat"] for t in ts]))
    cells = sorted({(int(x // 500), int(y // 500)) for x, y in zip(xs, ys)})
    polys, heights = [], []
    t_start = time.time()
    # Cada zona descargada se guarda (comprimida) en wfs_cache/, que se conserva entre
    # ejecuciones: si el Catastro corta a mitad, la siguiente vez solo se piden las que faltan.
    # Los edificios casi no cambian, así que la copia vale de un año a otro.
    os.makedirs("wfs_cache", exist_ok=True)
    fails_in_row, fetched, cached = 0, 0, 0
    for cx, cy in cells:
        path = os.path.join("wfs_cache", f"{epsg}_{cx}_{cy}.gml.gz")
        if os.path.exists(path):
            raw = gzip.open(path).read()
            cached += 1
        else:
            if time.time() - t_start > budget:
                raise TimeoutError(f"WFS demasiado lento ({fetched} de {len(cells)} zonas descargadas, guardadas)")
            bb = f"{cx * 500 - 300},{cy * 500 - 300},{cx * 500 + 800},{cy * 500 + 800}"
            url = ("http://ovc.catastro.meh.es/INSPIRE/wfsBU.aspx?service=WFS&version=2.0.0&request=GetFeature"
                   f"&typeNames=BU:BuildingPart&bbox={bb}&srsName=EPSG::{epsg}")
            raw = None
            for attempt in range(3):
                try:
                    time.sleep(float(os.environ.get("WFS_PAUSE", "1.5")))  # sin saturar al Catastro
                    r = requests.get(url, headers=UA, timeout=(15, 90))
                    r.raise_for_status()
                    raw = r.content
                    break
                except Exception:  # noqa: BLE001
                    time.sleep(10 * (attempt + 1))
            if raw is None:
                fails_in_row += 1
                # Varias zonas seguidas sin respuesta: el Catastro nos ha cortado. Se para aquí
                # (lo descargado queda guardado) en vez de seguir insistiendo.
                if fails_in_row >= 3:
                    raise RuntimeError(f"El Catastro no responde: parado tras {fetched} zonas nuevas "
                                       f"({cached} ya guardadas de {len(cells)})")
                continue
            fails_in_row = 0
            fetched += 1
            with gzip.open(path, "wb") as f:
                f.write(raw)
        p, h, _ = read_buildings(io.BytesIO(raw), target=epsg)
        polys += p
        heights += list(h)
    print(f"WFS: {len(cells)} zonas ({cached} guardadas, {fetched} nuevas), {len(polys):,} edificios", flush=True)
    return polys, np.array(heights), epsg


def fetch_cell(epsg, cx, cy):
    """Edificios de un cuadrado de 500 m (+300 m de margen): de la copia guardada o del WFS.
    Devuelve (polígonos, alturas, era_nueva) o None si el Catastro no responde."""
    import io
    os.makedirs("wfs_cache", exist_ok=True)
    path = os.path.join("wfs_cache", f"{epsg}_{cx}_{cy}.gml.gz")
    new = False
    raw = gzip.open(path).read() if os.path.exists(path) else None
    if raw is not None and b"FeatureCollection" not in raw[:3000]:
        raw = None  # copia mala de antes: se vuelve a pedir
    if raw is None:
        bb = f"{cx * 500 - 300},{cy * 500 - 300},{cx * 500 + 800},{cy * 500 + 800}"
        url = ("http://ovc.catastro.meh.es/INSPIRE/wfsBU.aspx?service=WFS&version=2.0.0&request=GetFeature"
               f"&typeNames=BU:BuildingPart&bbox={bb}&srsName=EPSG::{epsg}")
        raw = None
        for attempt in range(3):
            try:
                time.sleep(float(os.environ.get("WFS_PAUSE", "1.5")))
                r = requests.get(url, headers=UA, timeout=(15, 90))
                r.raise_for_status()
                # Solo vale una respuesta WFS de verdad (puede venir vacía en el campo). Cuando el
                # Catastro bloquea devuelve una página HTML, a veces con código 200: eso NO se
                # guarda ni se toma por "no hay edificios".
                if b"FeatureCollection" not in r.content[:3000]:
                    raise RuntimeError("respuesta que no es del WFS (bloqueo del Catastro)")
                raw = r.content
                break
            except Exception:  # noqa: BLE001
                time.sleep(10 * (attempt + 1))
        if raw is None:
            return None
        with gzip.open(path, "wb") as f:
            f.write(raw)
        new = True
    p, h, _ = read_buildings(io.BytesIO(raw), target=epsg)
    return p, h, new


def run_wfs(m, last):
    """Por zonas, alternando: descargar un cuadrado → calcular sus terrazas → guardar el
    resultado → siguiente. Así las consultas al Catastro quedan espaciadas por el propio
    cálculo, y si corta a mitad lo hecho ya está escrito y las zonas guardadas."""
    global CITY, FWD, BACK, PROJ, done
    lon0 = float(np.mean([t["lon"] for t in m["terraces"]]))
    epsg = 25829 if lon0 < -6 else (25831 if lon0 > 0 else 25830)
    FWD = Transformer.from_crs("EPSG:4326", f"EPSG:{epsg}", always_xy=True)
    BACK = Transformer.from_crs(f"EPSG:{epsg}", "EPSG:4326", always_xy=True)
    PROJ = Proj(f"EPSG:{epsg}")
    by_cell = {}
    for t in m["terraces"]:
        x, y = FWD.transform(t["lon"], t["lat"])
        by_cell.setdefault((int(x // 500), int(y // 500)), []).append(t)
    fails, new, n_done, skipped = 0, 0, 0, 0
    for (cx, cy), cell_ts in sorted(by_cell.items()):
        got = fetch_cell(epsg, cx, cy)
        if got is None:
            skipped += len(cell_ts)
            fails += 1
            if fails >= 3:
                raise RuntimeError(f"El Catastro no responde: parado con {n_done} terrazas calculadas "
                                   f"({len(by_cell)} zonas en total; lo descargado queda guardado)")
            continue
        fails = 0
        polys, heights, was_new = got
        new += was_new
        if not polys:
            # Zona sin edificios en 300 m (campo, playa…): sol sin obstáculos, como hace el
            # cálculo normal ("sin edificios cerca"). No se pierde la terraza.
            zero = base64.b64encode(bytes(360)).decode()
            results = [{**{k: v for k, v in t.items() if k not in ("exact", "trees")},
                        "hz": zero, "how": "sin edificios cerca", "tz": "", "hz2": "", "tz2": "", "mv": 2}
                       for t in cell_ts]
        else:
            CITY = City(polys, np.array(heights))
            ts = prepare_points(cell_ts)
            results = finish([work(t) for t in ts])
        for r in results:
            out.write(json.dumps(r, ensure_ascii=False) + "\n")
        out.flush()
        n_done += len(results)
        done += len(results)
    print(f"{m['name']}: {n_done} sitios por zonas ({len(by_cell)} zonas, {new} descargadas) · "
          f"EPSG:{epsg} · {time.time() - t0:.0f}s", flush=True)
    if skipped:
        # Alguna zona no respondió: el municipio queda "a medias" para que merge conserve lo
        # anterior de esas terrazas (y la próxima vez se piden solo las zonas que faltan).
        raise RuntimeError(f"{skipped} terrazas sin calcular: alguna zona del Catastro no respondió")


def mark(kind, m):
    # Marcas de inicio y fin por municipio: si el trabajo se corta (tiempo máximo), merge ve
    # que quedó a medias y conserva lo anterior de ese municipio.
    out.write(json.dumps({kind: m.get("ine", ""), "muni": m["name"]}) + "\n")
    out.flush()


WFS_DOWN = 0  # municipios seguidos en los que el Catastro no respondió


def run(m, last):
    global CITY, FWD, BACK, PROJ, done, WFS_DOWN
    if m.get("wfs") and WFS_DOWN >= 3:
        # El Catastro está bloqueando: no se insiste (empeoraría el bloqueo). Se marca como
        # error para que merge conserve lo anterior y se intente en otra ejecución.
        out.write(json.dumps({"error": "Catastro bloqueado: no se ha pedido", "muni": m["name"], "prov": prov[:2],
                              "ine": m.get("ine", ""), "n": len(m["terraces"])}, ensure_ascii=False) + "\n")
        out.flush()
        return
    if m.get("wfs"):
        mark("started", m)
        try:
            run_wfs(m, last)
            mark("finished", m)
            WFS_DOWN = 0
            return
        except Exception as e:  # noqa: BLE001
            if "Catastro" in str(e):
                WFS_DOWN += 1
            # Lo calculado ya está escrito; las zonas, guardadas. No se reintenta a los 3 minutos
            # (si el Catastro ha cortado, insistir empeora): la próxima ejecución sigue desde aquí.
            out.write(json.dumps({"error": str(e)[:200], "muni": m["name"], "prov": prov[:2],
                                  "ine": m.get("ine", ""), "n": len(m["terraces"])}, ensure_ascii=False) + "\n")
            out.flush()
            print(f"ERROR {m['name']}: {e}", flush=True)
            return
    mark("started", m)
    try:
        if m.get("foral"):
            polys, heights, epsg = foral_buildings(m["foral"])
        elif m.get("wfs"):
            polys, heights, epsg = wfs_buildings(m["terraces"], m.get("budget", 1500))
        else:
            path = f"bu_{m['code']}.zip"
            download(m["zip"], path)
            zf = zipfile.ZipFile(path)
            part = next(n for n in zf.namelist() if "buildingpart" in n.lower() and n.lower().endswith(".gml"))
            with zf.open(part) as f:
                polys, heights, epsg = read_buildings(f)
            if path != m["zip"]:
                os.remove(path)
        if not polys:
            raise RuntimeError("sin edificios con plantas")
        epsg = epsg or 25830
        CITY = City(polys, heights)
        FWD = Transformer.from_crs("EPSG:4326", f"EPSG:{epsg}", always_xy=True)
        BACK = Transformer.from_crs(f"EPSG:{epsg}", "EPSG:4326", always_xy=True)
        PROJ = Proj(f"EPSG:{epsg}")
        ts = prepare_points(m["terraces"])
        if len(ts) > 40:
            with mp.get_context("fork").Pool(os.cpu_count() or 2) as pool:
                # Con tiempo máximo: si algo se bloquea, se reintenta al final en vez de colgarse.
                results = pool.map_async(work, ts, chunksize=20).get(timeout=max(1200, len(ts) * 2))
        else:
            results = [work(t) for t in ts]
        results = finish(results)
        urban = [r for r in results if not r.get("u")]  # en el campo es normal no tener edificios
        far = sum(1 for r in urban if r["how"] == "sin edificios cerca")
        if len(urban) >= 5 and far > 0.8 * len(urban):
            # Casi ningún sitio tiene edificios alrededor: el fichero del Catastro no es de
            # este municipio (emparejamiento erróneo). Mejor sin dato que con uno falso.
            if not m.get("wfs") and not m.get("foral"):
                # El fichero no era de este municipio: se repite por zonas con el WFS.
                print(f"{m['name']}: edificios de otro municipio, se repite por zonas", flush=True)
                return run({**m, "wfs": True}, last)
            raise RuntimeError(f"edificios de otro municipio ({far}/{len(urban)} sin edificios cerca)")
        for r in results:
            out.write(json.dumps(r, ensure_ascii=False) + "\n")
        done += len(results)
        mark("finished", m)
        print(f"{m['name']}: {len(results)} sitios · {len(polys):,} edificios · "
              f"EPSG:{epsg} · {time.time() - t0:.0f}s", flush=True)
    except Exception as e:  # noqa: BLE001
        if not last:
            mark("retry", m)  # se vuelve a empezar al final (cuenta como cerrado este intento)
            failed.append(m)
            print(f"Fallo (se reintentará al final) {m['name']}: {e}", flush=True)
            return
        out.write(json.dumps({"error": str(e)[:200], "muni": m["name"], "prov": prov[:2],
                              "ine": m.get("ine", ""), "n": len(m["terraces"])}, ensure_ascii=False) + "\n")
        print(f"ERROR {m['name']}: {e}", flush=True)
    out.flush()


for m in sorted(plan, key=lambda m: -len(m["terraces"])):
    run(m, last=False)
if failed:
    print(f"Reintentando {len(failed)} municipios dentro de 3 minutos…", flush=True)
    time.sleep(180)
    for m in failed:
        run(m, last=True)
print(f"Provincia {prov}: {done} terrazas en {time.time() - t0:.0f}s")
