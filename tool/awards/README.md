# Distinciones (Michelin y Repsol)

- `michelin-2026.txt` y `repsol-2026.txt`: nivel|nombre|municipio (Michelin: estrellas; Repsol: soles).
- `match.py <índice del catálogo>` cruza las listas con el catálogo (mismo municipio y nombre) y
  escribe `awards_ids.json` (id del catálogo → [[guía, nivel]]), que va a `assets/data/awards.json`.
- Se repite cada año: Michelin sale en noviembre y Repsol en febrero.
- Solo se citan como información (sin logos ni textos de las guías); ver web/legal/fuentes.html.
