"""Diagnóstico: Gipuzkoa (lectura) y WFS del Catastro por zona (Vigo)."""
import io
import sys
import zipfile

import requests
sys.path.insert(0, "tool/sun")
from pyproj import Transformer  # noqa: E402
from sunlib import read_buildings  # noqa: E402

UA = {"User-Agent": "DuelsEat/1.0 (github.com/JesusRguez1993/duelseat)"}
z = zipfile.ZipFile(io.BytesIO(requests.get("https://b5m.gipuzkoa.eus/inspire/download/GML/ES.GFA.BU.zip",
                                            headers=UA, timeout=600).content))
raw = z.read("ES.GFA.BU.gml")
i = raw.find(b"posList")
print("GIPUZKOA posList:", raw[i - 300:i + 300])
p, h, e = read_buildings(io.BytesIO(raw), tag="Building", target=25830)
print("GIPUZKOA", len(p), "edificios epsg", e, "ej", p[0][:2] if p else None, h[:5])
tr = Transformer.from_crs("EPSG:4326", "EPSG:25830", always_xy=True)
print("Donostia centro en 25830:", tr.transform(-1.9812, 43.3224))

x, y = tr.transform(-8.7226, 42.2376)  # Vigo centro
for q in ["GetBuildingPartByBBox", "GetBuildingByBBox"]:
    for v in ["2.0.0"]:
        url = ("http://ovc.catastro.meh.es/INSPIRE/wfsBU.aspx?service=WFS&version=" + v +
               "&request=GetFeature&STOREDQUERIE_ID=" + q +
               f"&srsname=EPSG::25829&bbox={x - 300:.0f},{y - 300:.0f},{x + 300:.0f},{y + 300:.0f}")
        r = requests.get(url, headers=UA, timeout=120)
        print("WFS", q, r.status_code, len(r.content), r.content[:300])
        tr29 = Transformer.from_crs("EPSG:4326", "EPSG:25829", always_xy=True)
        x2, y2 = tr29.transform(-8.7226, 42.2376)
        url2 = url.replace(f"{x - 300:.0f},{y - 300:.0f},{x + 300:.0f},{y + 300:.0f}",
                           f"{x2 - 300:.0f},{y2 - 300:.0f},{x2 + 300:.0f},{y2 + 300:.0f}")
        r = requests.get(url2, headers=UA, timeout=120)
        print("WFS29", q, r.status_code, len(r.content), r.content[:300])
        if r.status_code == 200 and b"posList" in r.content:
            tag = "BuildingPart" if "Part" in q else "Building"
            p, h, e = read_buildings(io.BytesIO(r.content), tag=tag)
            print("   leídos", len(p), "epsg", e, "alturas", h[:8])
