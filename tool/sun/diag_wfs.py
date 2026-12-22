"""Diagnóstico: WFS de edificios del Catastro por zona (Vigo)."""
import io
import sys
import time

import requests
sys.path.insert(0, "tool/sun")
from pyproj import Transformer  # noqa: E402
from sunlib import read_buildings  # noqa: E402

UA = {"User-Agent": "DuelsEat/1.0 (github.com/JesusRguez1993/duelseat)"}
x, y = Transformer.from_crs("EPSG:4326", "EPSG:25829", always_xy=True).transform(-8.7226, 42.2376)
bb = f"{x - 250:.0f},{y - 250:.0f},{x + 250:.0f},{y + 250:.0f}"
base = "http://ovc.catastro.meh.es/INSPIRE/wfsBU.aspx"
tries = [
    f"{base}?service=WFS&version=2.0.0&request=GetFeature&typeNames=BU:BuildingPart&bbox={bb}&srsName=EPSG::25829",
    f"{base}?service=WFS&version=2.0.0&request=GetFeature&typeNames=BU:Building&bbox={bb}&srsName=EPSG::25829",
    f"{base}?service=WFS&version=2.0.0&request=GetFeature&STOREDQUERY_ID=GetBuildingPartByBBox&bbox={bb}&srsName=EPSG::25829",
    f"{base}?service=WFS&version=2&request=getfeature&STOREDQUERIE_ID=GetBuildingPartByBBOX&bbox={bb}&SRSname=EPSG::25829",
    f"{base}?service=wfs&version=2&request=getfeature&typenames=bu:BuildingPart&bbox={bb}&SRSname=EPSG::25829",
]
for u in tries:
    for attempt in range(3):
        try:
            r = requests.get(u, headers=UA, timeout=120)
            print("URL", u[len(base):][:160], r.status_code, len(r.content), r.content[:200])
            if b"posList" in r.content:
                for tag in ("BuildingPart", "Building"):
                    p, h, e = read_buildings(io.BytesIO(r.content), tag=tag)
                    print("   leídos", tag, len(p), "epsg", e, "alturas", list(h[:8]))
            break
        except Exception as ex:  # noqa: BLE001
            print("   error", ex)
            time.sleep(5)
