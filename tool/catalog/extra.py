"""Sitios de hostelería de España que NO entran en el catálogo público (cerrados, de Foursquare,
de baja confianza o sin dirección). Solo para cruzar la precarga de visitas; no se publica.
Salida: extra-es.json.gz  [[id, nombre, lat, lon, categoría, dirección, motivo], ...]
"""
import gzip
import json
import os
import re

import duckdb

RELEASE = os.environ["RELEASE"]
SRC = f"s3://overturemaps-us-west-2/release/{RELEASE}/theme=places/type=place/*"
con = duckdb.connect()
con.execute("INSTALL httpfs; LOAD httpfs; SET s3_region='us-west-2'; SET preserve_insertion_order=false;")
rows = con.execute(f"""
SELECT id, names.primary, CAST(bbox.ymin AS DOUBLE), CAST(bbox.xmin AS DOUBLE), taxonomy.primary,
       basic_category, CAST(confidence AS DOUBLE), operating_status,
       addresses[1].freeform, addresses[1].postcode, addresses[1].locality,
       list_transform(sources, lambda s: s.dataset)
FROM read_parquet('{SRC}', hive_partitioning=1)
WHERE bbox.xmin BETWEEN -18.5 AND 4.6 AND bbox.ymin BETWEEN 27.4 AND 44.0
  AND addresses[1].country = 'ES' AND names.primary IS NOT NULL
  AND (basic_category IN ('restaurant','bar','casual_eatery','cafe','fast_food_restaurant','lounge',
                          'alcoholic_beverage_venue','coffee_shop','food_court','food_truck_stand')
       OR regexp_matches(coalesce(taxonomy.primary,''), 'restaurant|(^|_)bar($|_)|pub|tavern|cafe|coffee|tapas|bistro|brasserie|eatery|pizz|burger|sushi|ramen|grill'))
""").fetchall()
out = []
for (pid, name, lat, lon, cat, basic, conf, st, free, pc, loc, srcs) in rows:
    reasons = []
    if st and "closed" in st:
        reasons.append("cerrado")
    if srcs and any(s and "foursquare" in s.lower() for s in srcs):
        reasons.append("foursquare")
    if conf is not None and conf < 0.5:
        reasons.append("confianza baja")
    if (conf or 0) < 0.8 and not (free and re.search(r"\d", free)):
        reasons.append("dudoso")
    if not reasons:
        continue  # ya está en el catálogo
    out.append([pid, name, round(lat, 6), round(lon, 6), cat or basic or "",
                ", ".join(x for x in [free, pc, loc] if x), ",".join(reasons)])
with gzip.open("extra-es.json.gz", "wt", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
print(f"Sitios fuera del catálogo: {len(out):,}")
