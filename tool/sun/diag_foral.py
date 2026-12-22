"""Diagnóstico de los catastros forales (INSPIRE Buildings): índices y un fichero de ejemplo."""
import io
import re
import zipfile

import requests
from lxml import etree

UA = {"User-Agent": "DuelsEat/1.0 (github.com/JesusRguez1993/duelseat)"}
FEEDS = {
    "navarra": "https://filescartografia.navarra.es/2_CARTOGRAFIA_TEMATICA/2_7_CATASTRO/2_7_3_INSPIRE_ATOM/2_7_3_2_BU/Buildings_ServiceATOM_Navarra.xml",
    "gipuzkoa": "https://b5m.gipuzkoa.eus/inspire/download/buildings.xml",
    "bizkaia": "https://apli.bizkaia.eus/apps/Danok/INSPIRE/buildings.xml",
    "araba": "https://geo.araba.eus/atom/es.afa.bu.atom.xml",
    "araba2": "https://geo.araba.eus/atom/inspire_atom.xml",
}


def links(xml):
    return [(l.get("href"), l.get("type"), l.get("title")) for l in etree.fromstring(xml).iter("{*}link")]


def show_gml(raw, label):
    text = raw[:400000].decode("utf-8", "replace")
    tags = sorted(set(re.findall(r"<([a-zA-Z0-9_]+:[a-zA-Z0-9_]+)", text)))
    print(f"   [{label}] etiquetas: {' '.join(tags)[:1500]}")
    i = text.find("Building")
    print("   muestra:", re.sub(r"\s+", " ", text[i:i + 2500]))


for name, url in FEEDS.items():
    print(f"\n===== {name}: {url}")
    try:
        xml = requests.get(url, headers=UA, timeout=120).content
        ls = links(xml)
        print(f"   {len(ls)} enlaces; primeros:", ls[:8])
        # Bajar el primer feed de dataset o fichero que encontremos
        sub = [h for h, t, _ in ls if h and (h.endswith(".xml") and h != url)]
        files = [h for h, t, _ in ls if h and re.search(r"\.(zip|gml|gz)$", h, re.I)]
        if not files and sub:
            for s in sub[:3]:
                try:
                    x2 = requests.get(s, headers=UA, timeout=120).content
                    l2 = links(x2)
                    print(f"   subfeed {s}: {len(l2)} enlaces; ej:", l2[:6])
                    files += [h for h, t, _ in l2 if h and re.search(r"\.(zip|gml|gz)$", h, re.I)]
                    if files:
                        break
                except Exception as e:  # noqa: BLE001
                    print("   subfeed error", s, e)
        print(f"   ficheros: {len(files)}; ej: {files[:5]}")
        if files:
            small = files[min(3, len(files) - 1)]
            r = requests.get(small, headers=UA, timeout=300)
            print(f"   descargado {small}: {len(r.content):,} bytes")
            if small.lower().endswith(".zip"):
                zf = zipfile.ZipFile(io.BytesIO(r.content))
                print("   zip:", zf.namelist()[:10])
                for n in zf.namelist():
                    if n.lower().endswith(".gml"):
                        show_gml(zf.read(n), n)
            else:
                show_gml(r.content, small)
    except Exception as e:  # noqa: BLE001
        print("   ERROR", e)
