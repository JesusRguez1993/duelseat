"""Funciones comunes del cálculo de sol en terrazas (toda España)."""
import math
import re
import unicodedata

import numpy as np
from lxml import etree
from shapely import STRtree
from shapely.geometry import LineString, Point, Polygon
from shapely.ops import nearest_points, unary_union

H0 = 1.2           # altura de los ojos sentado en una terraza (m)
FLOOR_H = 3.2      # altura por planta (m)
ROOF_EXTRA = 1.0   # pretil, cubierta…
RADIUS = 300.0     # distancia máxima de los edificios que cuentan (m)
TILE = 0.02

# Provincias sin Catastro estatal (tienen catastro foral propio).
NO_CATASTRO = {"01": "Álava", "20": "Gipuzkoa", "48": "Bizkaia", "31": "Navarra"}

PROVINCES = {
    "01": "Álava", "02": "Albacete", "03": "Alicante", "04": "Almería", "05": "Ávila",
    "06": "Badajoz", "07": "Illes Balears", "08": "Barcelona", "09": "Burgos", "10": "Cáceres",
    "11": "Cádiz", "12": "Castellón", "13": "Ciudad Real", "14": "Córdoba", "15": "A Coruña",
    "16": "Cuenca", "17": "Girona", "18": "Granada", "19": "Guadalajara", "20": "Gipuzkoa",
    "21": "Huelva", "22": "Huesca", "23": "Jaén", "24": "León", "25": "Lleida", "26": "La Rioja",
    "27": "Lugo", "28": "Madrid", "29": "Málaga", "30": "Murcia", "31": "Navarra", "32": "Ourense",
    "33": "Asturias", "34": "Palencia", "35": "Las Palmas", "36": "Pontevedra", "37": "Salamanca",
    "38": "Santa Cruz de Tenerife", "39": "Cantabria", "40": "Segovia", "41": "Sevilla",
    "42": "Soria", "43": "Tarragona", "44": "Teruel", "45": "Toledo", "46": "Valencia",
    "47": "Valladolid", "48": "Bizkaia", "49": "Zamora", "50": "Zaragoza", "51": "Ceuta",
    "52": "Melilla",
}


def norm(s):
    s = unicodedata.normalize("NFKD", (s or "").lower())
    s = "".join(c for c in s if not unicodedata.combining(c))
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


# --------------------------------------------------------------- Edificios

# EPSG con los ejes norte-este (UTM ETRS89 "oficial") → su equivalente este-norte.
_SAME_UTM = {3041: 25829, 3042: 25830, 3043: 25831}


def _srs_of(node):
    for n in [node, *node.iterancestors()]:
        srs = n.get("srsName")
        if srs:
            m = re.search(r"(\d{4,5})\s*$", srs)
            return int(m.group(1)) if m else None
    return None


def read_buildings(fileobj, tag="BuildingPart", target=None):
    """Lee edificios INSPIRE (Catastro: buildingpart.gml; catastros forales: Building).
    Altura: heightAboveGround (m) si viene; si no, plantas × 3,2 m + 1 m.
    El sistema de coordenadas se toma de cada polígono. Devuelve (polígonos, alturas, epsg);
    con target (o si vienen en grados), todo pasa a ese EPSG en metros."""
    polys, heights, srss = [], [], []
    for _, el in etree.iterparse(fileobj, events=("end",), tag=f"{{*}}{tag}", huge_tree=True):
        h = None
        for hag in el.iter("{*}heightAboveGround"):
            for v in hag.iter("{*}value"):
                try:
                    x = float(v.text)
                    if 1.5 < x < 400:
                        h = x + 0.5
                except (TypeError, ValueError):
                    pass
            break
        if h is None:
            for fl in el.iter("{*}numberOfFloorsAboveGround"):
                try:
                    floors = int(float(fl.text))
                    if floors > 0:
                        h = floors * FLOOR_H + ROOF_EXTRA
                except (TypeError, ValueError):
                    pass
                break
        if h:
            for ext in el.iter("{*}exterior"):
                for pl in ext.iter("{*}posList"):
                    v = np.array(pl.text.split(), dtype=float)
                    dim = pl.get("srsDimension") or pl.get("dimension")
                    if dim is None:
                        for anc in pl.iterancestors():
                            dim = anc.get("srsDimension")
                            if dim:
                                break
                    dim = int(dim) if dim and str(dim).isdigit() else 2
                    if len(v) % dim:
                        continue
                    v = v.reshape(-1, dim)[:, :2]
                    if v[0, 0] > 1e6 > v[0, 1]:  # orden y x (norte primero)
                        v = v[:, ::-1]
                    elif 27 < v[0, 0] < 44.5 and -19 < v[0, 1] < 5:  # lat lon
                        v = v[:, ::-1]
                    if len(v) >= 4 and np.isfinite(v).all():
                        polys.append(v)
                        heights.append(h)
                        srs = _srs_of(pl)
                        srs = _SAME_UTM.get(srs, srs)
                        if srs is None and v[0, 0] > 1000:
                            srs = 25830
                        srss.append(srs or 4258)
                    break
        el.clear()
        while el.getprevious() is not None:
            del el.getparent()[0]
    if not polys:
        return polys, np.array(heights), target
    kinds = set(srss)
    dst = target or (srss[0] if len(kinds) == 1 and srss[0] not in (4258, 4326) else 25830)
    if kinds != {dst}:
        from pyproj import Transformer
        for k in kinds - {dst}:
            idx = [i for i, s in enumerate(srss) if s == k]
            tr = Transformer.from_crs(f"EPSG:{k}", f"EPSG:{dst}", always_xy=True)
            allv = np.concatenate([polys[i] for i in idx])
            x, y = tr.transform(allv[:, 0], allv[:, 1])
            allv = np.stack([x, y], axis=1)
            j = 0
            for i in idx:
                n = len(polys[i])
                polys[i] = allv[j:j + n]
                j += n
    keep = [i for i, p in enumerate(polys) if np.isfinite(p).all()]
    return [polys[i] for i in keep], np.array([heights[i] for i in keep]), dst


# Catastros forales: dónde están sus edificios (INSPIRE, CC BY 4.0).
FORAL = {
    "31": {"feed": "https://filescartografia.navarra.es/2_CARTOGRAFIA_TEMATICA/2_7_CATASTRO/"
                   "2_7_3_INSPIRE_ATOM/2_7_3_2_BU/Buildings_ServiceATOM_Navarra.xml"},
    "20": {"zips": ["https://b5m.gipuzkoa.eus/inspire/download/GML/ES.GFA.BU.zip"], "only": "ES.GFA.BU.gml"},
    "48": {"feed": "https://apli.bizkaia.eus/apps/Danok/INSPIRE/buildings.xml"},
    "01": {"zips": ["https://geo.araba.eus/deskargak/INSPIRE/BU/GML/25830/BU_25830_GML.zip"]},
}
FORAL_NAMES = {"31": "Registro de la Riqueza Territorial de Navarra", "20": "Diputación Foral de Gipuzkoa",
               "48": "Diputación Foral de Bizkaia", "01": "Diputación Foral de Álava"}


class City:
    """Edificios de un municipio con índice espacial."""

    def __init__(self, polys, heights):
        self.shapes = []
        keep_p, keep_h = [], []
        for p, h in zip(polys, heights):
            try:
                g = Polygon(p)
                g = g if g.is_valid else g.buffer(0)
                if g.is_empty or not np.isfinite(p).all():
                    continue
            except Exception:  # noqa: BLE001
                continue
            self.shapes.append(g)
            keep_p.append(p)
            keep_h.append(h)
        polys, heights = keep_p, np.array(keep_h)
        self.tree = STRtree(self.shapes)
        self.heights = heights
        self.edges_a = [p[:-1] for p in polys]
        self.edges_b = [p[1:] for p in polys]

    # -------------------------------------------------- situar la terraza
    def _open_distance(self, q, ux, uy):
        ray = LineString([(q.x + ux * 0.3, q.y + uy * 0.3), (q.x + ux * 80, q.y + uy * 80)])
        best = 80.0
        for i in self.tree.query(ray):
            inter = self.shapes[i].intersection(ray)
            if not inter.is_empty:
                best = min(best, Point(q.x, q.y).distance(inter))
        return best

    @staticmethod
    def offset_for(ubic, open_d):
        u = norm(ubic)
        if "plaza" in u or "bulevar" in u or "placa" in u:
            return max(3.0, min(open_d / 2, 15.0))
        if "peatonal" in u or "sin salida" in u:
            return max(2.0, min(open_d / 2, 8.0))
        return max(1.5, min(3.0, open_d / 2))

    def place(self, pt, ubic="", exact=False):
        """Sitúa la terraza fuera del edificio, delante de la fachada.
        exact=True: la coordenada ya es la de la terraza (solo se saca si cae dentro)."""
        near = self.tree.query(pt.buffer(60))
        if len(near) == 0:
            return pt, "sin edificios cerca"
        block = unary_union([self.shapes[i] for i in near])
        inside = block.contains(pt)
        if exact and not inside:
            return pt, "posición exacta"
        q, _ = nearest_points(block.boundary, pt)
        dx, dy = (q.x - pt.x, q.y - pt.y) if inside else (pt.x - q.x, pt.y - q.y)
        d = math.hypot(dx, dy)
        if d < 1e-6:
            return pt, "sin dirección"
        ux, uy = dx / d, dy / d
        off = self.offset_for(ubic, self._open_distance(q, ux, uy))
        if not inside and d >= off:
            return pt, "fuera, se mantiene"
        cand = Point(q.x + ux * off, q.y + uy * off)
        if block.contains(cand):
            return pt, "dentro (sin acera cerca)"
        u = norm(ubic)
        return cand, ("plaza" if ("plaza" in u or "bulevar" in u or "placa" in u) else "acera/calle")

    def corner(self, pt, first, ubic=""):
        """Si el local hace esquina (otra fachada a la calle, girada 60° o más y a pocos metros),
        devuelve un segundo punto de terraza en esa otra fachada; si no, None."""
        near = self.tree.query(pt.buffer(40))
        if len(near) == 0:
            return None
        block = unary_union([self.shapes[i] for i in near])
        own = min(near, key=lambda i: self.shapes[i].distance(pt))
        if self.shapes[own].distance(pt) > 12:
            return None
        ring = list(self.shapes[own].exterior.coords) if self.shapes[own].geom_type == "Polygon" else []
        faces = []
        for (ax, ay), (bx, by) in zip(ring[:-1], ring[1:]):
            L = math.hypot(bx - ax, by - ay)
            if L < 2.0:
                continue
            nx, ny = (by - ay) / L, -(bx - ax) / L
            mx, my = (ax + bx) / 2, (ay + by) / 2
            if self.shapes[own].contains(Point(mx + nx * 0.5, my + ny * 0.5)):
                nx, ny = -nx, -ny
            if block.contains(Point(mx + nx * 2.5, my + ny * 2.5)):
                continue  # fachada pegada a otro edificio: no da a la calle
            seg = LineString([(ax, ay), (bx, by)])
            faces.append((seg.distance(pt), seg, nx, ny))
        if len(faces) < 2:
            return None
        # La primera fachada es la que ya se usó; la otra, a pocos metros más del local.
        faces.sort(key=lambda f: f[1].distance(first))
        d1, s1, n1x, n1y = faces[0]
        for d2, s2, n2x, n2y in sorted(faces[1:], key=lambda f: f[0]):
            ang = math.degrees(math.acos(max(-1.0, min(1.0, n1x * n2x + n1y * n2y))))
            if ang >= 60 and d2 <= min(d1 + 6, 10):
                q, _ = nearest_points(s2, pt)
                off = self.offset_for(ubic, self._open_distance(q, n2x, n2y))
                cand = Point(q.x + n2x * off, q.y + n2y * off)
                if not block.contains(cand) and cand.distance(first) > 3:
                    return cand
        return None

    # --------------------------------------------------------- horizonte
    def horizon(self, pt, gamma):
        """Elevación (grados) de los edificios en cada grado de azimut verdadero."""
        idx = self.tree.query(pt.buffer(RADIUS))
        if len(idx) == 0:
            return np.zeros(360)
        A = np.concatenate([self.edges_a[i] for i in idx])
        B = np.concatenate([self.edges_b[i] for i in idx])
        H = np.concatenate([np.full(len(self.edges_a[i]), self.heights[i]) for i in idx]) - H0
        P = np.array([pt.x, pt.y])
        g = np.radians(np.arange(360)) - math.radians(gamma)
        D = np.stack([np.sin(g), np.cos(g)], axis=1)
        E = B - A
        AP = A - P
        den = D[:, None, 0] * E[None, :, 1] - D[:, None, 1] * E[None, :, 0]
        with np.errstate(divide="ignore", invalid="ignore"):
            t = (AP[None, :, 0] * E[None, :, 1] - AP[None, :, 1] * E[None, :, 0]) / den
            u = (AP[None, :, 0] * D[:, None, 1] - AP[None, :, 1] * D[:, None, 0]) / den
            ok = (np.abs(den) > 1e-9) & (t > 0.5) & (t < RADIUS) & (u >= 0) & (u <= 1)
            elev = np.where(ok, np.degrees(np.arctan2(H[None, :], t)), 0.0)
        return np.clip(elev.max(axis=1), 0, 89.5)


# -------------------------------------------------------------- Nombres

STOP = {"bar", "cafe", "cafeteria", "restaurante", "restaurant", "taberna", "cerveceria", "el",
        "la", "los", "las", "de", "del", "y", "i", "meson", "s", "l", "terraza", "terrassa", "the",
        "casa", "cal", "can"}


def similar(a, b):
    import difflib
    ta = [w for w in norm(a).split() if w not in STOP]
    tb = [w for w in norm(b).split() if w not in STOP]
    if not ta or not tb:
        return 0.0
    if set(ta) == set(tb):
        return 1.0
    return difflib.SequenceMatcher(None, "".join(ta), "".join(tb)).ratio()


# Palabras que no distinguen un sitio de otro al comparar nombres de terraza y de catálogo.
GENERIC = STOP | {"pub", "gastrobar", "gastro", "bodega", "bodegas", "sidreria", "heladeria", "pizzeria",
                  "marisqueria", "chiringuito", "kiosco", "kiosko", "quiosco", "asador", "vinoteca", "tapas",
                  "da", "do", "o", "a", "sa", "es", "ca", "en", "by", "al", "and", "d", "du", "le", "les", "lo",
                  "un", "una", "n", "grill", "coffee", "bistro", "cocteleria", "snack", "churreria",
                  "hamburgueseria", "braseria", "freiduria", "creperia", "cafes", "tasca", "taverna",
                  "cantina", "sl"}


def _tok_eq(a, b):
    import difflib
    return a == b or (len(a) >= 6 and len(b) >= 6 and difflib.SequenceMatcher(None, a, b).ratio() >= 0.88)


def name_score(a, b):
    """Parecido entre el nombre de una terraza y el de un sitio del catálogo (0 a 1).
    Además del parecido letra a letra, cuenta como casi igual que todas las palabras del nombre
    corto estén en el largo ("Pintamonas" ⊂ "Pintamonas Cafe Bar Vintage", "Faborit" ⊂ "Faborit
    Orense 22"), si el corto no es una palabra de menos de 4 letras."""
    import difflib
    if norm(a).replace(" ", "") == norm(b).replace(" ", "") != "":
        return 1.0  # "La Terrassa" = "La Terrassa", "Chess Cafe" = "Chesscafe"
    ta = [w for w in norm(a).split() if w not in GENERIC]
    tb = [w for w in norm(b).split() if w not in GENERIC]
    if not ta or not tb:
        return 0.0
    if set(ta) == set(tb):
        return 1.0
    j = difflib.SequenceMatcher(None, "".join(ta), "".join(tb)).ratio()
    short, long_ = (ta, tb) if len("".join(ta)) <= len("".join(tb)) else (tb, ta)
    if all(any(_tok_eq(w, v) for v in long_) for w in short):
        n = len("".join(short))
        j = max(j, 0.95 if (len(short) >= 2 or n >= 6) else 0.88 if n >= 4 else 0.0)
    return j


STREET = {"calle", "c", "cl", "avenida", "av", "avda", "avinguda", "plaza", "pl", "paseo", "po", "pso",
          "glorieta", "camino", "cmno", "ronda", "travesia", "carrer", "placa", "passeig", "rua", "carretera",
          "ctra", "de", "del", "la", "las", "los", "el", "y", "i", "d", "bajo", "local", "loc", "sn", "s", "n"}


def street_key(addr):
    """("diego leon", "7") de "Calle Diego De Leon 7" o de "C. de Diego de León, 7, 28006, Madrid"."""
    first = ",".join((addr or "").split(",")[:2])
    a = norm(first)
    nums = re.findall(r"\b\d+\b", a)
    words = frozenset(w for w in a.split() if not w.isdigit() and w not in STREET and len(w) > 1)
    return words, (nums[0] if nums else None)


def same_street_number(a, b):
    wa, na = street_key(a)
    wb, nb = street_key(b)
    return bool(na and na == nb and wa and wb and (wa <= wb or wb <= wa or len(wa & wb) >= 2))


def is_generic_name(name):
    """El censo a veces solo pone "Bar Restaurante", "Cafetería" o "----"."""
    return not [w for w in norm(name).split() if w not in GENERIC and not w.isdigit()]


def name_match_ok(score, d):
    """¿Basta este parecido a esta distancia (m)? Cuanto más se parece, más lejos se admite."""
    return (score >= 0.95 and d <= 100) or (score >= 0.85 and d <= 60) or (score >= 0.8 and d <= 30)


def dist_m(lat1, lon1, lat2, lon2):
    dy = (lat1 - lat2) * 111320
    dx = (lon1 - lon2) * 111320 * math.cos(math.radians(lat1))
    return math.hypot(dx, dy)
