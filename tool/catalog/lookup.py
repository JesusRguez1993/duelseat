"""Busca en Overture (todo el mundo) los bares y restaurantes junto a una lista de puntos.
Uso privado de la precarga: los puntos llegan comprimidos en la variable POINTS y el
resultado se sube a una release privada temporal.
"""
import base64
import collections
import gzip
import json
import math
import os

import duckdb

RELEASE = os.environ["RELEASE"]
SRC = f"s3://overturemaps-us-west-2/release/{RELEASE}/theme=places/type=place/*"
pts = [tuple(map(float, p.split(","))) for p in
       gzip.decompress(base64.b64decode(os.environ["POINTS"])).decode().split(";") if p]
cells = collections.defaultdict(list)
for lat, lon in pts:
    cells[(math.floor(lat), math.floor(lon))].append((lat, lon))
con = duckdb.connect()
con.execute("INSTALL httpfs; LOAD httpfs; SET s3_region='us-west-2'; SET preserve_insertion_order=false;")
out = []
for (cl, cn), ps in cells.items():
    la0 = min(p[0] for p in ps) - 0.001; la1 = max(p[0] for p in ps) + 0.001
    lo0 = min(p[1] for p in ps) - 0.001; lo1 = max(p[1] for p in ps) + 0.001
    rows = con.execute(f"""
      SELECT id, names.primary, CAST(bbox.ymin AS DOUBLE), CAST(bbox.xmin AS DOUBLE),
             coalesce(taxonomy.primary, basic_category), basic_category, operating_status,
             addresses[1].freeform, addresses[1].locality, addresses[1].country, websites[1], phones[1]
      FROM read_parquet('{SRC}', hive_partitioning=1)
      WHERE bbox.xmin BETWEEN {lo0} AND {lo1} AND bbox.ymin BETWEEN {la0} AND {la1}
        AND names.primary IS NOT NULL
        AND (basic_category IN ('restaurant','bar','casual_eatery','cafe','fast_food_restaurant','lounge',
             'alcoholic_beverage_venue','coffee_shop','food_court','food_truck_stand')
             OR regexp_matches(coalesce(taxonomy.primary,''),
                'restaurant|(^|_)bar($|_)|pub|tavern|cafe|coffee|tapas|bistro|brasserie|eatery|pizz|burger|sushi|ramen|grill'))
    """).fetchall()
    for r in rows:
        for lat, lon in ps:
            dy = (r[2] - lat) * 111320
            dx = (r[3] - lon) * 111320 * math.cos(math.radians(lat))
            if math.hypot(dx, dy) <= 35:
                out.append(list(r))
                break
    print(f"celda {cl},{cn}: {len(ps)} puntos, {len(rows)} sitios en el recuadro", flush=True)
with gzip.open("lookup.json.gz", "wt", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False)
print(f"Sitios encontrados junto a los puntos: {len(out)}")
