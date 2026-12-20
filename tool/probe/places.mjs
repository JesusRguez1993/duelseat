// Prueba del buscador: Photon (búsqueda) + Nominatim (detalles). Imprime resúmenes.
const UA = { 'User-Agent': 'DuelsEat-CI/1.0 (github.com/JesusRguez1993/duelseat)', Origin: 'https://duelseat-dev.web.app' };
const q = [
  ['sala de despiece', 40.4168, -3.7038],
  ['la tasquita de enfrente', 40.4168, -3.7038],
  ['ramen kagura', 40.4168, -3.7038],
  ['casa lucio', 40.4168, -3.7038],
];
const tags = ['amenity:restaurant','amenity:cafe','amenity:bar','amenity:pub','amenity:fast_food','amenity:ice_cream'];
for (const [text, lat, lon] of q) {
  const u = new URL('https://photon.komoot.io/api/');
  u.searchParams.set('q', text); u.searchParams.set('lat', lat); u.searchParams.set('lon', lon);
  u.searchParams.set('limit', '5'); u.searchParams.set('lang', 'default');
  for (const t of tags) u.searchParams.append('osm_tag', t);
  const r = await fetch(u, { headers: UA });
  const cors = r.headers.get('access-control-allow-origin');
  const j = await r.json();
  const feats = (j.features || []).map((f) => `${f.properties.name} | ${f.properties.osm_type}${f.properties.osm_id} | ${f.properties.street ?? ''} ${f.properties.city ?? ''} ${f.properties.state ?? ''}`);
  console.log(`::notice::PHOTON "${text}" status=${r.status} cors=${cors} n=${feats.length} :: ${feats.slice(0,3).join(' ;; ')}`);
  const first = j.features?.[0]?.properties;
  if (first) {
    const id = `${first.osm_type}${first.osm_id}`;
    const l = new URL('https://nominatim.openstreetmap.org/lookup');
    l.searchParams.set('osm_ids', id); l.searchParams.set('format', 'jsonv2');
    l.searchParams.set('extratags', '1'); l.searchParams.set('addressdetails', '1');
    const lr = await fetch(l, { headers: UA });
    const lj = await lr.json();
    const x = lj[0]?.extratags || {};
    console.log(`::notice::LOOKUP ${id} status=${lr.status} cors=${lr.headers.get('access-control-allow-origin')} phone=${x.phone || x['contact:phone'] || '-'} web=${x.website || x['contact:website'] || '-'} cuisine=${x.cuisine || '-'}`);
    await new Promise((res) => setTimeout(res, 1100));
  }
}
