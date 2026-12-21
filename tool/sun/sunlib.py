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

def read_buildings(fileobj):
    """Lee buildingpart.gml del Catastro. Devuelve (polígonos, alturas, epsg)."""
    polys, heights, epsg = [], [], None
    for _, el in etree.iterparse(fileobj, events=("end",), tag="{*}BuildingPart"):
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
        if epsg is None:
            for node in el.iter():
                srs = node.get("srsName")
                if srs:
                    m = re.search(r"(\d{4,5})\s*$", srs)
                    if m:
                        epsg = int(m.group(1))
                    break
        if floors and floors > 0 and pos:
            v = np.array(pos.split(), dtype=float).reshape(-1, 2)
            if v[0, 0] > 1e6 > v[0, 1]:  # orden y x
                v = v[:, ::-1]
            if len(v) >= 4:
                polys.append(v)
                heights.append(floors * FLOOR_H + ROOF_EXTRA)
        el.clear()
        while el.getprevious() is not None:
            del el.getparent()[0]
    return polys, np.array(heights), epsg


class City:
    """Edificios de un municipio con índice espacial."""

    def __init__(self, polys, heights):
        self.shapes = []
        for p in polys:
            g = Polygon(p)
            self.shapes.append(g if g.is_valid else g.buffer(0))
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


def dist_m(lat1, lon1, lat2, lon2):
    dy = (lat1 - lat2) * 111320
    dx = (lon1 - lon2) * 111320 * math.cos(math.radians(lat1))
    return math.hypot(dx, dy)
