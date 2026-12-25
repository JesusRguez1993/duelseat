"""Descarga los bares y restaurantes de España de Foursquare OS Places (Apache 2.0).

Solo se ejecuta si existe el secreto FSQ_TOKEN (cuenta gratuita en el Places Portal
de Foursquare → dataset OS Places → Access Data → generar token).
Deja fsq_es.parquet para que build.py lo una al catálogo de Overture.
"""
import os
import sys

import duckdb

token = os.environ.get("FSQ_TOKEN", "").strip()
if not token:
    print("Sin FSQ_TOKEN: no se usa Foursquare.")
    sys.exit(0)

con = duckdb.connect()
con.execute("INSTALL iceberg; LOAD iceberg; INSTALL httpfs; LOAD httpfs;")
con.execute("SET preserve_insertion_order=false; SET memory_limit='10GB';")
con.execute(f"CREATE SECRET fsq (TYPE ICEBERG, TOKEN '{token}')")
con.execute("""
ATTACH 'places' AS fsq (
  TYPE iceberg,
  SECRET fsq,
  ENDPOINT 'https://catalog.h3-hub.foursquare.com/iceberg'
)""")
COUNTRIES = [c.strip().upper() for c in os.environ.get("COUNTRIES", "ES,PT,FR,DE,GB,IT,US").split(",") if c.strip()]
COUNTRIES_SQL = ", ".join(f"'{c}'" for c in COUNTRIES)
con.execute(f"""
COPY (
  SELECT fsq_place_id AS id, name, CAST(latitude AS DOUBLE) AS lat, CAST(longitude AS DOUBLE) AS lon,
         address, locality, region, postcode, tel, website,
         fsq_category_labels[1] AS label, country AS cc
  FROM fsq.datasets.places_os
  WHERE country IN ({COUNTRIES_SQL}) AND date_closed IS NULL
    AND fsq_category_labels[1] LIKE 'Dining and Drinking%'
    -- Solo sitios revisados en los últimos 3 años (muchos antiguos ya no existen) y con algún
    -- dato de contacto o dirección: menos sitios fantasma y menos memoria al generar.
    AND TRY_CAST(date_refreshed AS DATE) >= current_date - INTERVAL 3 YEAR
    AND (address IS NOT NULL OR tel IS NOT NULL OR website IS NOT NULL)
    AND NOT regexp_matches(lower(fsq_category_labels[1]), 'bakery|store|shop|market')
) TO 'fsq_es.parquet' (FORMAT parquet)
""")
n = con.execute("SELECT count(*) FROM read_parquet('fsq_es.parquet')").fetchone()[0]
print(f"Foursquare: {n:,} sitios de hostelería en {', '.join(COUNTRIES)}")
