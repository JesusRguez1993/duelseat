"""Restaurantes con distinción Michelin según Wikidata (CC0), en España.

Wikidata es de dominio público (CC0), así que se puede usar sin licencias ni pagos.
Salida: michelin-wd.json con [{qid, name, lat, lng, award, stars, start, end}].
"""
import json
import sys
import time
import urllib.parse
import urllib.request

Q = """
SELECT ?r ?rLabel ?coord ?aw ?awLabel ?start ?end ?city ?cityLabel WHERE {
  ?r p:P166 ?st . ?st ps:P166 ?aw .
  ?aw rdfs:label ?al . FILTER(LANG(?al) = "en" && CONTAINS(LCASE(?al), "michelin"))
  ?r wdt:P17 wd:Q29 .
  OPTIONAL { ?r wdt:P625 ?coord }
  OPTIONAL { ?st pq:P580 ?start } OPTIONAL { ?st pq:P582 ?end }
  OPTIONAL { ?r wdt:P131 ?city }
  SERVICE wikibase:label { bd:serviceParam wikibase:language "es,en". }
}
"""


def run(q):
    url = "https://query.wikidata.org/sparql?format=json&query=" + urllib.parse.quote(q)
    req = urllib.request.Request(url, headers={"User-Agent": "DuelsEat/1.0 (https://duelseat.web.app)"})
    for i in range(4):
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                return json.load(r)["results"]["bindings"]
        except Exception as e:  # noqa: BLE001
            print("reintento", e, file=sys.stderr)
            time.sleep(10 * (i + 1))
    raise SystemExit("Wikidata no responde")


rows = run(Q)
out = {}
awards = {}
for b in rows:
    qid = b["r"]["value"].rsplit("/", 1)[-1]
    aw = b["awLabel"]["value"]
    awards[aw] = awards.get(aw, 0) + 1
    e = out.setdefault(qid, {"qid": qid, "name": b["rLabel"]["value"], "awards": [],
                             "city": b.get("cityLabel", {}).get("value", "")})
    if "coord" in b:
        lng, lat = b["coord"]["value"].replace("Point(", "").rstrip(")").split()
        e["lat"], e["lng"] = float(lat), float(lng)
    e["awards"].append({"award": aw, "start": b.get("start", {}).get("value", "")[:10],
                        "end": b.get("end", {}).get("value", "")[:10]})
json.dump(list(out.values()), open("michelin-wd.json", "w"), ensure_ascii=False, indent=0)
print(f"Restaurantes: {len(out)} · con coordenadas: {sum('lat' in e for e in out.values())}")
for k, v in sorted(awards.items(), key=lambda kv: -kv[1]):
    print(f"  {v:5d}  {k}")
active = [e for e in out.values() if any(not a["end"] for a in e["awards"])]
print(f"Con alguna distinción sin fecha de fin: {len(active)}")
for e in list(out.values())[:15]:
    print(" ", e["name"], "|", e["city"], "|", [a["award"] for a in e["awards"]])
