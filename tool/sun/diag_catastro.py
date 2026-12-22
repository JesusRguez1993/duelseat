"""Diagnóstico: nombres y códigos del Catastro en algunas provincias."""
import re
import sys
import requests
from lxml import etree

UA = {"User-Agent": "DuelsEat/1.0 (github.com/JesusRguez1993/duelseat)"}
main = requests.get("https://www.catastro.hacienda.gob.es/INSPIRE/buildings/ES.SDGC.BU.atom.xml",
                    headers=UA, timeout=120).content
links = [l.get("href") for l in etree.fromstring(main).iter("{*}link") if l.get("href")]
want = sys.argv[1:]
for prov in ["03", "29", "30", "33", "36", "12", "11", "46", "07", "28", "17"]:
    pl = [l for l in links if re.search(rf"atom_{prov}\.xml$", l)]
    xml = requests.get(pl[0], headers=UA, timeout=120).content
    ls = [l.get("href") for l in etree.fromstring(xml).iter("{*}link") if l.get("href")]
    ents = []
    for l in ls:
        m = re.search(r"/(\d{5})-([^/]+)/[^/]+\.zip$", l)
        if m:
            ents.append((m.group(1), requests.utils.unquote(m.group(2))))
    print(f"== {prov}: {len(ents)} municipios; ejemplo enlace: {ls[5] if len(ls) > 5 else ls}")
    bad = [l for l in ls if l.endswith('.zip') and not re.search(r"/(\d{5})-([^/]+)/[^/]+\.zip$", l)]
    print(f"   enlaces .zip que no encajan: {len(bad)}", bad[:6])
    codes = sorted(c for c, _ in ents)
    print("   códigos:", " ".join(codes))
    for c, n in ents:
        if any(w.lower() in n.lower() for w in want) or c in want or c.endswith("900"):
            print("  ", c, n)
