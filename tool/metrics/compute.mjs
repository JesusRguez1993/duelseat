// Cálculo diario de métricas de DuelsEat.
//
// Lee Firestore y Auth con el Admin SDK y escribe SOLO datos agregados:
//   stats/latest                      métricas del día (lo lee la pantalla Métricas de admin)
//   stats/history/days/{AAAA-MM-DD}    histórico diario
//   restaurantStats/{osm_id}           medias anónimas por restaurante (mínimo K personas)
//   admins/{uid}                       administradores (de la variable ADMIN_EMAILS)
// y deja una copia en out/latest-<env>.json.
//
// Uso: GOOGLE_APPLICATION_CREDENTIALS=sa.json PROJECT_ID=duelseat-dev ENV=dev node compute.mjs

import { mkdirSync, writeFileSync } from 'node:fs';
import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';

const PROJECT_ID = process.env.PROJECT_ID;
const ENV = process.env.ENV || 'dev';
const K_MIN_PEOPLE = Math.max(5, Number(process.env.K_MIN_PEOPLE || 5)); // nunca menos de 5
const ADMIN_EMAILS = (process.env.ADMIN_EMAILS || '')
  .split(',')
  .map((e) => e.trim().toLowerCase())
  .filter(Boolean);

if (!PROJECT_ID) throw new Error('Falta PROJECT_ID');

initializeApp({ credential: applicationDefault(), projectId: PROJECT_ID });
const db = getFirestore();
const auth = getAuth();

const DAY = 86400000;
const now = new Date();
const dayKey = (d) => d.toISOString().slice(0, 10);
const today = dayKey(now);
const daysAgo = (n) => new Date(now.getTime() - n * DAY);
const toDate = (v) => (v instanceof Timestamp ? v.toDate() : v instanceof Date ? v : null);
const avg = (xs) => {
  const v = xs.filter((x) => typeof x === 'number' && Number.isFinite(x));
  return v.length ? v.reduce((a, b) => a + b, 0) / v.length : null;
};
const ratio = (a, b) => (b > 0 ? a / b : null);
const round = (x, n = 3) => (x == null ? null : Math.round(x * 10 ** n) / 10 ** n);
const addDays = (key, n) => dayKey(new Date(Date.parse(key + 'T00:00:00Z') + n * DAY));

const CATEGORIES = [
  'comida', 'bebida', 'precio', 'calidad_precio', 'atencion',
  'ambiente', 'recomendaciones', 'postres', 'espera',
];

async function all(query) {
  const snap = await query.get();
  return snap.docs;
}

// ------------------------------------------------------------------ Lectura
console.log(`Proyecto ${PROJECT_ID} (${ENV}) · ${now.toISOString()}`);

const authUsers = [];
let pageToken;
do {
  const page = await auth.listUsers(1000, pageToken);
  authUsers.push(...page.users);
  pageToken = page.pageToken;
} while (pageToken);

const [profiles, activity, friendships, lists, restaurants, ratings, privateDocs, eventsRaw, anonRatings, deletionRequests] =
  await Promise.all([
    all(db.collection('users')),
    all(db.collection('activity').where('day', '>=', dayKey(daysAgo(130)))),
    all(db.collection('friendships')),
    all(db.collection('lists')),
    all(db.collectionGroup('restaurants')),
    all(db.collectionGroup('ratings')),
    all(db.collectionGroup('private')),
    all(db.collection('events').where('at', '>=', Timestamp.fromDate(daysAgo(30)))),
    all(db.collection('anonRatings')),
    all(db.collection('deletionRequests')),
  ]);

// ------------------------------------------------------------ Seguridad
// Cuentas de confianza: email verificado (o Google) o los bots de prueba. Cuentan desde el
// primer momento; las cuentas sin verificar no cuentan en medias, cifras de restaurantes ni
// avisos de cierre (para que nadie manipule la Media DuelsEat creando cuentas falsas). Las
// cuentas nuevas sí cuentan, pero si varias nuevas puntúan el mismo sitio se avisa en el
// panel para revisarlo.
const newAccount = (uid) => {
  const u = authById.get(uid);
  return !!u && Date.parse(u.metadata.creationTime) > now.getTime() - 2 * DAY;
};
const BOT_BASE = (process.env.BOT_BASE_EMAIL || ADMIN_EMAILS[0] || '').split('@');
const isBot = (email) => !!email && BOT_BASE.length === 2
  && new RegExp(`^${BOT_BASE[0].replace(/[.+]/g, '\\$&')}\\+bot\\d+@${BOT_BASE[1].replace(/\./g, '\\.')}$`, 'i').test(email);
const authById = new Map(authUsers.map((u) => [u.uid, u]));
const untrusted = new Set();
for (const u of authUsers) {
  const google = (u.providerData || []).some((p) => p.providerId === 'google.com');
  if (isBot(u.email)) continue;
  if (!(u.emailVerified || google)) untrusted.add(u.uid);
}
const knownUid = (uid) => authById.has(uid);

// Eventos: como mucho 3 por persona, día, tipo y sitio, y 300 por persona y día. Lo que
// pase de ahí no cuenta (y se avisa en el panel).
const evCount = new Map();
const evPerDay = new Map();
const events = [];
for (const e of eventsRaw) {
  const m = e.data();
  const at = toDate(m.at);
  if (!m.uid || !at || at > new Date(now.getTime() + 60000)) continue; // sin fecha o en el futuro
  const d = dayKey(at);
  const k1 = `${m.uid}|${d}|${m.type}|${m.props?.osmId || ''}`;
  const k2 = `${m.uid}|${d}`;
  evCount.set(k1, (evCount.get(k1) || 0) + 1);
  evPerDay.set(k2, (evPerDay.get(k2) || 0) + 1);
  if (evCount.get(k1) > 3 || evPerDay.get(k2) > 300) continue;
  events.push(e);
}

console.log(
  `auth=${authUsers.length} perfiles=${profiles.length} actividad=${activity.length} ` +
    `amistades=${friendships.length} listas=${lists.length} restaurantes=${restaurants.length} ` +
    `notas=${ratings.length} eventos=${events.length}`,
);

// ---------------------------------------------------------------- Usuarios
const signup = new Map(); // uid -> 'AAAA-MM-DD'
for (const u of authUsers) signup.set(u.uid, dayKey(new Date(u.metadata.creationTime)));
const createdWithin = (n) => [...signup.values()].filter((d) => d >= dayKey(daysAgo(n - 1))).length;

const activeDays = new Map(); // uid -> Set(days)
const usersByDay = new Map(); // day -> Set(uid)
for (const a of activity) {
  const { uid, day } = a.data();
  if (!uid || !day) continue;
  if (!activeDays.has(uid)) activeDays.set(uid, new Set());
  activeDays.get(uid).add(day);
  if (!usersByDay.has(day)) usersByDay.set(day, new Set());
  usersByDay.get(day).add(uid);
}
const activeWithin = (n) => {
  const from = dayKey(daysAgo(n - 1));
  const set = new Set();
  for (const [day, uids] of usersByDay) if (day >= from) uids.forEach((u) => set.add(u));
  return set.size;
};
const dau = usersByDay.get(today)?.size ?? 0;
const wau = activeWithin(7);
const mau = activeWithin(30);

const dauSeries = [];
for (let i = 29; i >= 0; i--) {
  const d = dayKey(daysAgo(i));
  dauSeries.push({ day: d, value: usersByDay.get(d)?.size ?? 0 });
}

// Retención: de los registrados hace lo bastante, cuántos vuelven.
// D1 = activo el día siguiente; D7 = activo en los días 7–13; D30 = activo en los días 30–36.
function retention(fromDay, toDay) {
  let eligible = 0;
  let back = 0;
  for (const [uid, s] of signup) {
    if (addDays(s, toDay) > today) continue; // aún no ha pasado el plazo
    if (s < dayKey(daysAgo(120))) continue; // solo cohortes recientes
    eligible++;
    const days = activeDays.get(uid);
    if (!days) continue;
    for (let i = fromDay; i <= toDay; i++) {
      if (days.has(addDays(s, i))) {
        back++;
        break;
      }
    }
  }
  return { rate: round(ratio(back, eligible)), eligible };
}
const r1 = retention(1, 1);
const r7 = retention(7, 13);
const r30 = retention(30, 36);

// ------------------------------------------------------------------ Social
const accepted = friendships.filter((f) => f.data().status === 'accepted');
const withFriends = new Set();
for (const f of accepted) (f.data().users || []).forEach((u) => withFriends.add(u));

// ----------------------------------------------------------- Listas y duelos
const listInfo = new Map(); // listId -> {type, status, members}
let created30 = 0, started30 = 0, finished30 = 0, activeDuels = 0, lobbyDuels = 0, sharedLists = 0;
const participants30 = [];
const since30 = daysAgo(30);
for (const l of lists) {
  const m = l.data();
  const members = (m.memberIds || []).length;
  listInfo.set(l.id, { type: m.type, status: m.status, members });
  if (m.type !== 'duel') {
    sharedLists++;
    continue;
  }
  if (m.status === 'active') activeDuels++;
  if (m.status === 'lobby') lobbyDuels++;
  if ((toDate(m.createdAt) || 0) >= since30) created30++;
  if ((toDate(m.startedAt) || 0) >= since30) {
    started30++;
    participants30.push(members);
  }
  if ((toDate(m.finishedAt) || 0) >= since30) finished30++;
}

// ------------------------------------------------------------ Embudo de duelos
// Dónde se atasca cada duelo (últimos 90 días): creado → con rival → empezado → primera
// propuesta → primera visita → primera nota → terminado. Y si el grupo repite: cuántos
// grupos que terminaron un duelo empiezan otro en 30 días.
const duelFunnel = (() => {
  const since90 = daysAgo(90);
  const duelDocs = lists.filter((l) => l.data().type === 'duel');
  const recent = duelDocs.filter((l) => (toDate(l.data().createdAt) || 0) >= since90);
  const byList = new Map();
  for (const r of restaurants) {
    const lid = r.ref.parent.parent?.id;
    if (r.ref.parent.parent?.parent?.id !== 'lists') continue;
    if (!byList.has(lid)) byList.set(lid, { props: [], visits: [], rates: [] });
    const x = r.data();
    const c = toDate(x.createdAt);
    if (c) byList.get(lid).props.push(c);
    if (x.plan === 'visited' || x.status === 'visited') byList.get(lid).visits.push(toDate(x.visitedAt) || c || new Date());
  }
  for (const r of ratings) {
    const lid = r.ref.parent.parent?.id;
    if (!byList.has(lid)) byList.set(lid, { props: [], visits: [], rates: [] });
    const u = toDate(r.data().updatedAt);
    if (u) byList.get(lid).rates.push(u);
  }
  const steps = { created: 0, rival: 0, started: 0, proposal: 0, visit: 0, rating: 0, finished: 0, express: 0, retired: 0, ownerClosed: 0 };
  const daysTo = { proposal: [], rating: [], finish: [] };
  const first = (arr) => (arr.length ? arr.reduce((a, b) => (a < b ? a : b)) : null);
  for (const l of recent) {
    const m = l.data();
    const info = byList.get(l.id) || { props: [], visits: [], rates: [] };
    steps.created++;
    if (m.express) steps.express++;
    if ((m.retiredIds || []).length) steps.retired++;
    if (m.closedBy === 'owner') steps.ownerClosed++;
    if ((m.memberIds || []).length >= 2) steps.rival++;
    const start = toDate(m.startedAt);
    if (!start) continue;
    steps.started++;
    const p = first(info.props), v = first(info.visits), r = first(info.rates);
    if (p) { steps.proposal++; daysTo.proposal.push((p - start) / 864e5); }
    if (v) steps.visit++;
    if (r) { steps.rating++; daysTo.rating.push((r - start) / 864e5); }
    const fin = toDate(m.finishedAt);
    if (m.status === 'finished' && fin) { steps.finished++; daysTo.finish.push((fin - start) / 864e5); }
  }
  const median = (a) => { if (!a.length) return null; const b = [...a].sort((x, y) => x - y); return round(b[Math.floor(b.length / 2)], 1); };
  // ¿Repite el grupo? Duelos terminados hace más de 30 días (o ya con otro empezado).
  let finishedGroups = 0, repeated = 0;
  for (const l of duelDocs) {
    const m = l.data();
    const fin = toDate(m.finishedAt);
    if (m.status !== 'finished' || !fin) continue;
    const group = m.memberIds || [];
    const again = duelDocs.some((o) => {
      if (o.id === l.id) return false;
      const c = toDate(o.data().createdAt);
      return c && c > fin && c - fin <= 30 * 864e5 && (o.data().memberIds || []).filter((u) => group.includes(u)).length >= 2;
    });
    if (!again && Date.now() - fin < 30 * 864e5) continue; // aún puede repetir
    finishedGroups++;
    if (again) repeated++;
  }
  return {
    steps,
    medianDays: { toFirstProposal: median(daysTo.proposal), toFirstRating: median(daysTo.rating), toFinish: median(daysTo.finish) },
    repeat30: { groups: finishedGroups, repeated, rate: round(ratio(repeated, finishedGroups)) },
  };
})();

// ------------------------------------------------------------ Restaurantes
const optOut = new Set(); // quien ha pedido no contar + cuentas que aún no son de confianza
for (const p of privateDocs) {
  if (p.id === 'settings' && p.data().statsOptOut === true) {
    optOut.add(p.ref.parent.parent.id);
  }
}
const optOutReal = optOut.size;
for (const u of untrusted) optOut.add(u);
// Datos de cuentas que ya no existen (pendientes de anonimizar y borrar): no cuentan.
for (const r of restaurants) {
  const parent = r.ref.parent.parent;
  if (parent?.parent?.id === 'users' && !authById.has(parent.id)) optOut.add(parent.id);
}
for (const r of ratings) if (r.data().uid && !authById.has(r.data().uid)) optOut.add(r.data().uid);

let saved = 0, visited = 0, withLocation = 0, personalTotal = 0, personalRated = 0;
const nameByOsm = new Map();
const listRestaurant = new Map(); // `${listId}/${rid}` -> {osmId}
// osmId -> { people: Map(uid -> [vectores]), lists: Set, duels: Set }
const agg = new Map();
const bucket = (osmId) => {
  if (!agg.has(osmId)) agg.set(osmId, { people: new Map(), lists: new Set(), duels: new Set() });
  return agg.get(osmId);
};
// Notas válidas: números de 0 a 5. Lo demás se ignora (nadie puede meter un 1000).
const cleanScores = (s) => {
  if (!s || typeof s !== 'object') return null;
  const out = {};
  for (const [k, v] of Object.entries(s)) if (typeof v === 'number' && v >= 0 && v <= 5) out[k] = v;
  return Object.keys(out).length ? out : null;
};
const addVector = (osmId, uid, rawScores) => {
  const scores = cleanScores(rawScores);
  if (!osmId || optOut.has(uid) || !scores) return;
  const b = bucket(osmId);
  if (!b.people.has(uid)) b.people.set(uid, []);
  b.people.get(uid).push(scores);
};

for (const r of restaurants) {
  const m = r.data();
  const parent = r.ref.parent.parent; // users/{uid} o lists/{id}
  if (!parent) continue;
  if (m.osmId && m.name) nameByOsm.set(m.osmId, m.name);
  if (parent.parent.id === 'users') {
    personalTotal++;
    if (m.status === 'visited') visited++;
    else saved++;
    if (m.status === 'visited' && cleanScores(m.scores)) personalRated++;
    if (typeof m.lat === 'number') withLocation++;
    if (m.status === 'visited') addVector(m.osmId, parent.id, m.scores);
  } else if (parent.parent.id === 'lists') {
    listRestaurant.set(`${parent.id}/${r.id}`, { osmId: m.osmId || '' });
  }
}

let ratingsTotal = 0;
for (const r of ratings) {
  const m = r.data();
  const listId = r.ref.parent.parent?.id;
  const info = listInfo.get(listId);
  if (!info) continue;
  ratingsTotal++;
  // Las notas de un duelo son secretas hasta que termina.
  if (info.type === 'duel' && info.status !== 'finished') continue;
  const lr = listRestaurant.get(`${listId}/${m.restaurantId}`);
  if (!lr || !lr.osmId) continue;
  addVector(lr.osmId, m.uid, m.scores);
  const b = bucket(lr.osmId);
  b.lists.add(listId);
  if (info.type === 'duel') b.duels.add(listId);
}
// Notas anónimas que dejaron cuentas verificadas al borrarse (sin nada que identifique).
for (const a of anonRatings) {
  const m = a.data();
  if (m.osmId) addVector(m.osmId, `anon:${a.id}`, m.scores);
}

const restaurantStats = [];
for (const [osmId, b] of agg) {
  if (b.people.size < K_MIN_PEOPLE) continue;
  const perPerson = [...b.people.values()];
  const categories = {};
  for (const c of CATEGORIES) {
    const v = avg(perPerson.map((vs) => avg(vs.map((s) => s?.[c]))));
    if (v != null) categories[c] = round(v, 2);
  }
  const overall = avg(perPerson.map((vs) => avg(vs.map((s) => avg(Object.values(s || {}))))));
  const groups = [...b.lists].map((l) => listInfo.get(l)?.members).filter(Boolean);
  restaurantStats.push({
    id: osmId.replaceAll('/', '_'),
    data: {
      osmId,
      name: nameByOsm.get(osmId) || '',
      people: b.people.size,
      overall: round(overall, 2),
      categories,
      avgGroupSize: round(avg(groups), 1),
      inDuels: b.duels.size,
      updatedAt: FieldValue.serverTimestamp(),
    },
  });
}

// ------------------------------------------------------------- Monetización
const byType = (t) => events.filter((e) => e.data().type === t);
const bookingCounts = new Map();
for (const e of byType('booking_click')) {
  const id = e.data().props?.osmId || '(sin ficha)';
  bookingCounts.set(id, (bookingCounts.get(id) || 0) + 1);
}
const topBooked = [...bookingCounts.entries()]
  .sort((a, b) => b[1] - a[1])
  .slice(0, 10)
  .map(([osmId, count]) => ({ osmId, name: nameByOsm.get(osmId) || osmId, count }));
const voucher = byType('voucher_interest');


// ------------------------------------------------------- Panel de administración
// Todo agregado. Por restaurante solo con K_MIN_PEOPLE personas distintas o más, y sin
// quien haya pedido no contar en estadísticas (opt-out).
const monthKey = (d) => d.toISOString().slice(0, 7);
const from90 = dayKey(daysAgo(89));
const from30 = dayKey(daysAgo(29));
const dayOf = (v) => {
  const d = toDate(v);
  return d ? dayKey(d) : null;
};
const inc = (map, k, n = 1) => map.set(k, (map.get(k) || 0) + n);

// Series diarias (90 días): altas, activos, visitas apuntadas, notas en listas y duelos.
const signupsByDay = new Map();
for (const d of signup.values()) if (d >= from90) inc(signupsByDay, d);
const visitsByDay = new Map();
const listRatingsByDay = new Map();

// Por restaurante.
const panel = new Map(); // osmId -> datos
const P = (osmId) => {
  if (!panel.has(osmId)) {
    panel.set(osmId, {
      people: new Set(), saved: new Set(), visited: new Set(), favorites: new Set(),
      visits: 0, months: new Map(), lists: new Set(), duels: new Set(),
      name: '', cuisine: '', zone: '', views: new Set(), viewsN: 0, bookings: 0,
      contact: new Map(), recoOpen: 0, recoSave: 0, recoHide: 0,
    });
  }
  return panel.get(osmId);
};
const usersWithSaved = new Set();
const usersWithVisit = new Set();
const cuisineUsers = new Map(); // cocina -> Set(uid)
const from12m = monthKey(new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - 11, 1)));

for (const r of restaurants) {
  const m = r.data();
  const parent = r.ref.parent.parent;
  if (!parent) continue;
  if (parent.parent.id === 'users') {
    const uid = parent.id;
    usersWithSaved.add(uid);
    const visits = (m.visits || []).map(toDate).filter(Boolean);
    if (m.status === 'visited' || visits.length) usersWithVisit.add(uid);
    for (const v of visits) {
      const k = dayKey(v);
      if (k >= from90 && k <= today) inc(visitsByDay, k);
    }
    const c = (m.cuisine || '').toString().trim().toLowerCase();
    if (c && !optOut.has(uid)) {
      if (!cuisineUsers.has(c)) cuisineUsers.set(c, new Set());
      cuisineUsers.get(c).add(uid);
    }
    if (!m.osmId || optOut.has(uid)) continue;
    const b = P(m.osmId);
    b.people.add(uid);
    if (m.status === 'visited' || visits.length) b.visited.add(uid);
    else b.saved.add(uid);
    if (m.wantToGo === true) b.saved.add(uid);
    if (m.favorite === true) b.favorites.add(uid);
    b.visits += visits.length;
    for (const v of visits) {
      const mk = monthKey(v);
      if (mk >= from12m) inc(b.months, mk);
    }
    if (!b.name && m.name) b.name = m.name;
    if (!b.cuisine && m.cuisine) b.cuisine = m.cuisine;
    if (!b.zone && m.zone) b.zone = m.zone;
  }
}
for (const r of ratings) {
  const m = r.data();
  const listId = r.ref.parent.parent?.id;
  const info = listInfo.get(listId);
  if (!info) continue;
  if (m.uid) usersWithVisit.add(m.uid);
  const k = dayOf(m.updatedAt);
  if (k && k >= from90) inc(listRatingsByDay, k);
  const lr = listRestaurant.get(`${listId}/${m.restaurantId}`);
  if (!lr || !lr.osmId || optOut.has(m.uid)) continue;
  const b = P(lr.osmId);
  b.people.add(m.uid);
  b.lists.add(listId);
  if (info.type === 'duel') b.duels.add(listId);
}

for (const a of anonRatings) {
  const m = a.data();
  if (!m.osmId) continue;
  const b = P(m.osmId);
  const id = `anon:${a.id}`;
  b.people.add(id);
  if (m.visited) b.visited.add(id);
  if (m.favorite) b.favorites.add(id);
  for (const [mk, n] of Object.entries(m.visitsByMonth || {})) {
    b.visits += n;
    if (mk >= from12m) inc(b.months, mk, n);
  }
  if (!b.name && m.name) b.name = m.name;
}

// Eventos de los últimos 30 días.
const eventsByType = {};
const eventsByDay = new Map(); // día -> {tipo: n}
const bookingUsers = new Set();
const platformUsers = new Map(); // plataforma -> Set(uid)
for (const e of events) {
  const m = e.data();
  eventsByType[m.type] = (eventsByType[m.type] || 0) + 1;
  const k = dayOf(m.at);
  if (k) {
    if (!eventsByDay.has(k)) eventsByDay.set(k, {});
    const o = eventsByDay.get(k);
    o[m.type] = (o[m.type] || 0) + 1;
  }
  if (m.type === 'booking_click') bookingUsers.add(m.uid);
  const osm = m.props?.osmId;
  if (!osm || optOut.has(m.uid)) continue;
  const b = P(osm);
  if (m.type === 'place_view') { b.views.add(m.uid); b.viewsN++; }
  if (m.type === 'booking_click') b.bookings++;
  if (m.type === 'contact_click') inc(b.contact, m.props?.kind || 'otro');
  if (m.type === 'reco_action') {
    if (m.props?.a === 'open') b.recoOpen++;
    if (m.props?.a === 'save') b.recoSave++;
    if (m.props?.a === 'hide') b.recoHide++;
  }
}
for (const a of activity) {
  const { uid, day, platform } = a.data();
  if (!uid || !day || day < from30) continue;
  const pl = platform || 'otro';
  if (!platformUsers.has(pl)) platformUsers.set(pl, new Set());
  platformUsers.get(pl).add(uid);
}

const series = [];
for (let i = 89; i >= 0; i--) {
  const d = dayKey(daysAgo(i));
  const ev = eventsByDay.get(d) || {};
  series.push({
    day: d,
    signups: signupsByDay.get(d) || 0,
    dau: usersByDay.get(d)?.size ?? 0,
    visits: visitsByDay.get(d) || 0,
    listRatings: listRatingsByDay.get(d) || 0,
    bookings: ev.booking_click || 0,
    views: ev.place_view || 0,
    searches: ev.place_search || 0,
  });
}

// Cohortes semanales (lunes a domingo): de los que se dieron de alta esa semana,
// qué parte estuvo activa en cada una de las semanas siguientes.
const mondayOf = (key) => {
  const d = new Date(key + 'T00:00:00Z');
  return addDays(key, -((d.getUTCDay() + 6) % 7));
};
const thisMonday = mondayOf(today);
const cohorts = [];
for (let w = 7; w >= 0; w--) {
  const start = addDays(thisMonday, -7 * w);
  const end = addDays(start, 6);
  const members = [...signup].filter(([, d]) => d >= start && d <= end).map(([u]) => u);
  const weeks = [];
  for (let k = 0; k <= w; k++) {
    const ws = addDays(start, 7 * k);
    if (ws > today) break;
    if (!members.length) { weeks.push(null); continue; }
    let back = 0;
    for (const u of members) {
      const days = activeDays.get(u);
      if (!days) continue;
      for (let i = 0; i < 7; i++) if (days.has(addDays(ws, i))) { back++; break; }
    }
    weeks.push(round(back / members.length));
  }
  cohorts.push({ week: start, size: members.length, weeks });
}

// Embudo (todos los registrados).
const inDuel = new Set();
for (const l of lists) {
  const m = l.data();
  if (m.type === 'duel') (m.memberIds || []).forEach((u) => inDuel.add(u));
}
const funnel = [
  { step: 'Registrados', n: authUsers.length },
  { step: 'Guardan algún sitio', n: usersWithSaved.size },
  { step: 'Valoran algún sitio', n: usersWithVisit.size },
  { step: 'Tienen amigos', n: withFriends.size },
  { step: 'Juegan un duelo', n: inDuel.size },
  { step: 'Pulsan Reservar (30 días)', n: bookingUsers.size },
];

const topCuisines = [...cuisineUsers]
  .map(([c, u]) => ({ cuisine: c, users: u.size }))
  .filter((x) => x.users >= K_MIN_PEOPLE)
  .sort((a, b) => b.users - a.users)
  .slice(0, 12);

// Fichas del panel por restaurante (colección restaurantPanel, solo administradores).
const statsById = new Map(restaurantStats.map((r) => [r.data.osmId, r.data]));
const panelDocs = [];
const people10 = new Map(); // histograma de notas por sitio
for (const [osmId, b] of agg) {
  const hist = new Array(6).fill(0); // estrellas 0–5
  for (const vs of b.people.values()) {
    const o = avg(vs.map((s) => avg(Object.values(s || {}))));
    if (o != null) hist[Math.max(0, Math.min(5, Math.round(o)))]++;
  }
  people10.set(osmId, hist);
}
for (const [osmId, b] of panel) {
  const reach = new Set([...b.people, ...b.views]);
  if (reach.size < K_MIN_PEOPLE) continue;
  const st = statsById.get(osmId);
  const months = [];
  for (let i = 11; i >= 0; i--) {
    const mk = monthKey(new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - i, 1)));
    months.push({ month: mk, visits: b.months.get(mk) || 0 });
  }
  const name = b.name || nameByOsm.get(osmId) || '';
  panelDocs.push({
    id: osmId.replaceAll('/', '_'),
    data: {
      osmId,
      name,
      nameLower: name.toLowerCase(),
      cuisine: b.cuisine,
      zone: b.zone,
      people: b.people.size,
      reach: reach.size,
      saved: b.saved.size,
      visited: b.visited.size,
      favorites: b.favorites.size,
      visits: b.visits,
      months,
      lists: b.lists.size,
      duels: b.duels.size,
      views30: b.viewsN,
      viewers30: b.views.size,
      bookings30: b.bookings,
      contact30: Object.fromEntries(b.contact),
      reco30: { open: b.recoOpen, save: b.recoSave, hide: b.recoHide },
      // Notas: solo si hay K personas que lo han valorado (si no, null).
      overall: st?.overall ?? null,
      categories: st?.categories ?? null,
      raters: st?.people ?? 0,
      histogram: st ? people10.get(osmId) : null,
      updatedAt: FieldValue.serverTimestamp(),
    },
  });
}
const pick = (d) => ({ osmId: d.osmId, name: d.name, zone: d.zone, people: d.people, saved: d.saved,
  visited: d.visited, overall: d.overall, views30: d.views30, bookings30: d.bookings30 });
const topBy = (k, n = 15) => [...panelDocs].map((x) => x.data).sort((a, b) => (b[k] ?? -1) - (a[k] ?? -1))
  .filter((d) => (d[k] ?? 0) > 0).slice(0, n).map(pick);

const admin = {
  series,
  cohorts,
  funnel,
  platforms: Object.fromEntries([...platformUsers].map(([k, v]) => [k, v.size])),
  events30: eventsByType,
  topCuisines,
  panelCount: panelDocs.length,
  top: {
    people: topBy('people'),
    visited: topBy('visited'),
    saved: topBy('saved'),
    rated: topBy('overall'),
    viewed: topBy('views30'),
    booked: topBy('bookings30'),
  },
  totals: {
    lists: lists.length,
    sharedLists,
    personalRestaurants: personalTotal,
    listRatings: ratingsTotal,
    optOut: optOutReal,
    untrusted: untrusted.size,
  },
};

// -------------------------------------------------------------- Resultado
const stats = {
  env: ENV,
  day: today,
  users: {
    total: authUsers.length,
    profiles: profiles.length,
    new1: createdWithin(1),
    new7: createdWithin(7),
    new30: createdWithin(30),
    dau,
    wau,
    mau,
    stickiness: round(ratio(dau, mau)),
  },
  retention: {
    d1: r1.rate, d1Eligible: r1.eligible,
    d7: r7.rate, d7Eligible: r7.eligible,
    d30: r30.rate, d30Eligible: r30.eligible,
  },
  duels: {
    created30,
    started30,
    finished30,
    completionRate: round(ratio(finished30, started30)),
    avgParticipants: round(avg(participants30), 1),
    active: activeDuels,
    lobby: lobbyDuels,
    funnel: duelFunnel,
  },
  restaurants: {
    saved,
    visited,
    // Votaciones hechas: notas a tus sitios visitados + notas en listas y duelos.
    ratings: personalRated + ratingsTotal,
    personalRatings: personalRated,
    listRatings: ratingsTotal,
    withLocationPct: round(ratio(withLocation, personalTotal)),
    withCommunityScore: restaurantStats.length,
  },
  social: {
    friendships: accepted.length,
    pendingRequests: friendships.length - accepted.length,
    withFriendsPct: round(ratio(withFriends.size, authUsers.length)),
    joins30: byType('join_code').length,
    inviteCopies30: byType('invite_copy').length,
    sharedLists,
  },
  monetization: {
    bookingClicks30: byType('booking_click').length,
    contactClicks30: byType('contact_click').length,
    placeSearches30: byType('place_search').length,
    voucherYes30: voucher.filter((e) => e.data().props?.answer === 'yes').length,
    voucherNo30: voucher.filter((e) => e.data().props?.answer === 'no').length,
    topBooked,
  },
  dauSeries,
  admin,
};

// --------------------------------------------------------------- Escritura
const batchWrites = async (ops) => {
  for (let i = 0; i < ops.length; i += 400) {
    const batch = db.batch();
    ops.slice(i, i + 400).forEach((op) => op(batch));
    await batch.commit();
  }
};

await db.collection('stats').doc('latest').set({ ...stats, generatedAt: FieldValue.serverTimestamp() });
await db.collection('stats').doc('history').collection('days').doc(today)
  .set({ ...stats, generatedAt: FieldValue.serverTimestamp() });

// Medias por restaurante: se reescriben y se borran las que ya no llegan al mínimo.
const existing = await all(db.collection('restaurantStats'));
const keep = new Set(restaurantStats.map((r) => r.id));
await batchWrites([
  ...restaurantStats.map((r) => (b) => b.set(db.collection('restaurantStats').doc(r.id), r.data)),
  ...existing.filter((d) => !keep.has(d.id)).map((d) => (b) => b.delete(d.ref)),
]);

// Fichas del panel por restaurante: se reescriben y se borran las que ya no llegan.
{
  const current = await all(db.collection('restaurantPanel'));
  const keep = new Set(panelDocs.map((d) => d.id));
  await batchWrites([
    ...panelDocs.map((r) => (b) => b.set(db.collection('restaurantPanel').doc(r.id), r.data)),
    ...current.filter((d) => !keep.has(d.id)).map((d) => (b) => b.delete(d.ref)),
  ]);
  console.log(`Fichas de panel: ${panelDocs.length}`);
}

// Apuntados a la prueba desde la web: solo cuántos y en qué estado (nunca emails en el log).
{
  const pre = (await db.collection('preregistrations').get()).docs;
  const by = {};
  const dev = {};
  for (const d of pre) {
    const st = d.data().status || 'new';
    by[st] = (by[st] || 0) + 1;
    const dv = d.data().device || '?';
    dev[dv] = (dev[dv] || 0) + 1;
  }
  console.log(`Apuntados a la prueba: ${pre.length} · por estado ${JSON.stringify(by)} · por móvil ${JSON.stringify(dev)}`);
}

// Sugerencias de prueba de los agentes ("Sugerir un cambio" con placeId test/…): se borran.
{
  const tests = (await db.collection('placeSuggestions').where('placeId', '>=', 'test/').where('placeId', '<', 'test0').get()).docs;
  for (const d of tests) await d.ref.delete();
  const pending = (await db.collection('placeSuggestions').where('status', '==', 'pending').count().get()).data().count;
  await db.collection('stats').doc('latest').set({ suggestionsPending: pending }, { merge: true });
  if (tests.length) console.log(`Sugerencias de prueba borradas: ${tests.length}`);
}

// ------------------------------------------------- Limpieza y alertas de seguridad
// Restos de cuentas que ya no existen (lo que la app no puede borrar sola) e índices de
// email sin verificar. Por defecto SOLO cuenta lo que borraría; con CLEANUP=1 lo borra.
const security = { alerts: [], orphans: {}, cleanup: process.env.CLEANUP === '1' ? 'borrado' : 'solo contar' };
{
  const reqUids = new Set(deletionRequests.map((d) => d.id)); // esos se tratan abajo
  const gone = (uid) => uid && !knownUid(uid) && !reqUids.has(uid);
  const del = [];
  const note = (k, ref) => { security.orphans[k] = (security.orphans[k] || 0) + 1; del.push(ref); };
  for (const p of profiles) if (gone(p.id)) note('perfiles', p.ref);
  for (const r of restaurants) {
    const parent = r.ref.parent.parent;
    if (parent?.parent?.id === 'users' && gone(parent.id)) note('sitios', r.ref);
  }
  for (const f of friendships) if ((f.data().users || []).some(gone)) note('amistades', f.ref);
  for (const r of ratings) if (gone(r.data().uid)) note('notas en listas', r.ref);
  const [aliasIdx, emailIdx, closures] = await Promise.all([
    all(db.collection('aliasIndex')), all(db.collection('emailIndex')), all(db.collection('closureReports')),
  ]);
  for (const a of aliasIdx) if (gone(a.data().uid)) note('alias', a.ref);
  // Alias únicos: cuántos perfiles comparten alias (sin mayúsculas ni "@") o muestran uno
  // que no tienen reservado (perfiles de antes de las reglas). Solo cuenta, no toca nada.
  {
    const aliasKey = (a) => String(a || '').toLowerCase().trim().replace(/^@+/, '').replace(/\//g, '_');
    const owner = new Map(aliasIdx.map((a) => [a.id, a.data().uid]));
    const byKey = new Map();
    let unreserved = 0;
    for (const p of profiles) {
      if (gone(p.id)) continue;
      const k = aliasKey(p.data().alias);
      if (!k) continue;
      byKey.set(k, (byKey.get(k) || 0) + 1);
      if (owner.get(k) !== p.id) unreserved++;
    }
    const shared = [...byKey.values()].filter((n) => n > 1).reduce((t, n) => t + n, 0);
    security.aliases = { repetidos: shared, sinReservar: unreserved };
    if (shared > 0) security.alerts.push({ kind: 'alias', n: shared });
    console.log(`Alias: ${shared} perfiles con alias repetido, ${unreserved} sin reservar`);
  }
  for (const e of emailIdx) {
    const u = authById.get(e.data().uid);
    const google = (u?.providerData || []).some((p) => p.providerId === 'google.com');
    const ok = u && (u.email || '').toLowerCase() === e.id && (u.emailVerified || google || isBot(u.email));
    if (!ok) note('emails sin verificar o ajenos', e.ref);
  }
  for (const c of closures) if (gone(c.data().uid)) note('avisos de cierre', c.ref);
  for (const sub of ['reservations', 'notifications', 'suggestions']) {
    const docs = await all(db.collectionGroup(sub));
    for (const d of docs) {
      const parent = d.ref.parent.parent;
      if (parent?.parent?.id === 'users' && gone(parent.id)) note(sub, d.ref);
    }
  }
  for (const p of privateDocs) {
    const parent = p.ref.parent.parent;
    if (parent?.parent?.id === 'users' && gone(parent.id)) note('ajustes', p.ref);
  }
  // Peticiones de borrado (la persona lo pidió desde la app): se hace siempre. Si la cuenta
  // estaba verificada, sus notas y visitas se guardan ANÓNIMAS (sin uid, sin textos, solo el
  // mes de cada visita) para que sigan contando en la Media DuelsEat. Después se borra todo.
  let anonymized = 0, erased = 0;
  for (const req of deletionRequests) {
    const uid = req.id;
    if (knownUid(uid)) continue; // la cuenta aún existe: se hará cuando se borre
    const verifiedReq = req.data().verified === true;
    const mine = restaurants.filter((r) => r.ref.parent.parent?.id === uid && r.ref.parent.parent?.parent?.id === 'users');
    const writes = [];
    if (verifiedReq) {
      for (const r of mine) {
        const m = r.data();
        const sc = cleanScores(m.scores);
        if (!m.osmId || (!sc && !(m.visits || []).length)) continue;
        const byMonth = {};
        for (const v of (m.visits || []).map(toDate).filter(Boolean)) {
          const mk = v.toISOString().slice(0, 7);
          byMonth[mk] = (byMonth[mk] || 0) + 1;
        }
        writes.push((b) => b.set(db.collection('anonRatings').doc(), {
          osmId: m.osmId, name: (m.name || '').slice(0, 200), cuisine: (m.cuisine || '').slice(0, 60),
          scores: m.status === 'visited' ? sc : null, visited: m.status === 'visited' || !!(m.visits || []).length,
          favorite: m.favorite === true, visitsByMonth: byMonth, source: 'personal', at: FieldValue.serverTimestamp(),
        }));
        anonymized++;
      }
      for (const r of ratings) {
        const m = r.data();
        if (m.uid !== uid) continue;
        const lr = listRestaurant.get(`${r.ref.parent.parent?.id}/${m.restaurantId}`);
        const sc = cleanScores(m.scores);
        if (!lr?.osmId || !sc) continue;
        writes.push((b) => b.set(db.collection('anonRatings').doc(), {
          osmId: lr.osmId, name: nameByOsm.get(lr.osmId) || '', scores: sc, visited: true,
          visitsByMonth: {}, source: 'list', at: FieldValue.serverTimestamp(),
        }));
        anonymized++;
      }
    }
    const gone = [
      ...mine.map((r) => r.ref),
      ...ratings.filter((r) => r.data().uid === uid).map((r) => r.ref),
      ...activity.filter((a) => a.data().uid === uid).map((a) => a.ref),
      ...events.filter((e) => e.data().uid === uid).map((e) => e.ref),
      req.ref,
    ];
    erased += gone.length;
    await batchWrites([...writes, ...gone.map((ref) => (b) => b.delete(ref))]);
  }
  security.deletions = { requests: deletionRequests.length, anonymized, erased };
  if (deletionRequests.length) console.log(`Borrados pedidos: ${JSON.stringify(security.deletions)}`);

  if (process.env.CLEANUP === '1' && del.length) {
    await batchWrites(del.map((ref) => (b) => b.delete(ref)));
  }
  console.log(`Restos de cuentas borradas (${security.cleanup}): ${JSON.stringify(security.orphans)}`);

  // Alertas: mucha actividad de una sola cuenta o muchas altas de golpe.
  for (const [k, n] of evPerDay) {
    if (n > 300) security.alerts.push({ kind: 'eventos', uid: k.split('|')[0], day: k.split('|')[1], n });
  }
  const perUser = new Map();
  for (const r of restaurants) {
    const parent = r.ref.parent.parent;
    if (parent?.parent?.id === 'users') perUser.set(parent.id, (perUser.get(parent.id) || 0) + 1);
  }
  for (const [uid, n] of perUser) if (n > 2000) security.alerts.push({ kind: 'sitios', uid, n });
  const newRaters = new Map(); // sitio -> cuentas nuevas que lo han puntuado
  for (const r of restaurants) {
    const parent = r.ref.parent.parent;
    const m = r.data();
    if (parent?.parent?.id !== 'users' || !m.osmId || !m.scores || !newAccount(parent.id)) continue;
    if (!newRaters.has(m.osmId)) newRaters.set(m.osmId, { name: m.name || '', uids: new Set() });
    newRaters.get(m.osmId).uids.add(parent.id);
  }
  for (const [osmId, v] of newRaters) {
    if (v.uids.size >= 3) security.alerts.push({ kind: 'nuevas', osmId, name: v.name, n: v.uids.size });
  }
  const new24 = authUsers.filter((u) => Date.parse(u.metadata.creationTime) > now.getTime() - DAY).length;
  if (new24 > 50) security.alerts.push({ kind: 'altas', n: new24 });
  // Formularios y medición de la web pública (escritura sin sesión): aviso si llegan en masa.
  const day1 = Timestamp.fromDate(new Date(now.getTime() - 24 * 3600000));
  const count = async (col) => (await db.collection(col).where('at', '>=', day1).count().get()).data().count;
  const [web24, open24, pre24] = await Promise.all([count('webEvents'), count('openings'), count('preregistrations')]);
  security.web24 = { webEvents: web24, openings: open24, preregistrations: pre24 };
  if (web24 > 8000) security.alerts.push({ kind: 'web', n: web24 });
  if (open24 > 30) security.alerts.push({ kind: 'formulario', n: open24 });
  if (pre24 > 200) security.alerts.push({ kind: 'preregistro', n: pre24 });
  security.untrusted = untrusted.size;
  await db.collection('stats').doc('latest').set({ security }, { merge: true });
  if (security.alerts.length) console.log(`::warning::Alertas de seguridad: ${security.alerts.length}`);
}

// Administradores.
if (ADMIN_EMAILS.length) {
  const adminUids = new Set();
  for (const u of authUsers) {
    if (u.email && ADMIN_EMAILS.includes(u.email.toLowerCase())) adminUids.add(u.uid);
  }
  const current = await all(db.collection('admins'));
  await batchWrites([
    ...[...adminUids].map((uid) => (b) =>
      b.set(db.collection('admins').doc(uid), { since: FieldValue.serverTimestamp() }, { merge: true })),
    ...current.filter((d) => !adminUids.has(d.id)).map((d) => (b) => b.delete(d.ref)),
  ]);
  console.log(`Administradores: ${adminUids.size}`);
} else {
  console.log('ADMIN_EMAILS vacío: no se cambian los administradores.');
}

// Avisos de "Ha cerrado". Reglas:
// - Cuenta un aviso por persona y sitio, de los últimos 180 días.
// - 2 personas distintas: "puede que haya cerrado" (se avisa, no se oculta).
// - 3 o más: "cerrado según la comunidad" (se oculta de recomendaciones y búsquedas cercanas).
// - Si alguien registra una visita al sitio después del último aviso, se anula.
{
  const reports = await all(db.collection('closureReports'));
  const byPlace = new Map();
  for (const r of reports) {
    const d = r.data();
    const at = toDate(d.at);
    if (!d.placeId || !d.uid || !at || at < daysAgo(180)) continue;
    const e = byPlace.get(d.placeId) || { uids: new Set(), last: at };
    if (untrusted.has(d.uid) || !knownUid(d.uid)) continue; // solo cuentas de confianza
    e.uids.add(d.uid);
    if (at > e.last) e.last = at;
    byPlace.set(d.placeId, e);
  }
  const lastVisit = new Map();
  for (const r of restaurants) {
    const d = r.data();
    if (!d.osmId) continue;
    const vs = [...(d.visits || []).map(toDate), toDate(d.visitedAt)].filter(Boolean);
    for (const v of vs) {
      if (!lastVisit.has(d.osmId) || v > lastVisit.get(d.osmId)) lastVisit.set(d.osmId, v);
    }
  }
  const status = new Map();
  for (const [pid, e] of byPlace) {
    const lv = lastVisit.get(pid);
    if (lv && lv > e.last) continue;
    const n = e.uids.size;
    if (n >= 2) status.set(pid.replaceAll('/', '_'), { placeId: pid, status: n >= 3 ? 'closed' : 'maybe', reports: n });
  }
  const current = await all(db.collection('placeStatus'));
  await batchWrites([
    ...[...status].map(([k, v]) => (b) => b.set(db.collection('placeStatus').doc(k), { ...v, updated: FieldValue.serverTimestamp() })),
    ...current.filter((d) => !status.has(d.id)).map((d) => (b) => b.delete(d.ref)),
  ]);
  console.log(`Sitios con avisos de cierre: ${status.size}`);
}

// Altas de la comunidad: sitios añadidos a mano (sin ficha del catálogo) por al menos dos
// personas de confianza distintas. Se publican en communityPlaces para que el buscador los
// encuentre antes de que lleguen a Overture/OpenStreetMap. Solo nombre, zona, dirección y
// posición del local: nada de quién lo añadió ni sus notas.
{
  const norm = (s) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
    .replace(/[^a-z0-9ñ]+/g, ' ').replace(/\b(restaurante|restaurant|bar|cafeteria|cafe|taberna|el|la|los|las|de|del)\b/g, ' ')
    .replace(/\s+/g, ' ').trim();
  const km = (a, b) => {
    const r = 6371, dLat = (b.lat - a.lat) * Math.PI / 180, dLng = (b.lng - a.lng) * Math.PI / 180;
    const x = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * Math.PI / 180) * Math.cos(b.lat * Math.PI / 180) * Math.sin(dLng / 2) ** 2;
    return 2 * r * Math.asin(Math.sqrt(x));
  };
  const byName = new Map();
  for (const r of restaurants) {
    const d = r.data();
    if (d.osmId || !d.name || d.demo) continue;
    const parent = r.ref.parent.parent;
    const uid = parent?.parent?.id === 'users' ? parent.id : d.proposedBy;
    if (!uid || optOut.has(uid) || !authById.has(uid)) continue;
    const key = norm(d.name);
    if (key.length < 3) continue;
    const ok = (v) => typeof v === 'number' && Number.isFinite(v) && v !== 0;
    const e = {
      uid, name: String(d.name).trim().slice(0, 120), zone: String(d.zone || '').trim().slice(0, 80),
      address: String(d.address || '').trim().slice(0, 200),
      lat: ok(d.lat) ? d.lat : null, lng: ok(d.lng) ? d.lng : null,
      at: toDate(d.createdAt) || toDate(d.visitedAt) || now,
    };
    if (!byName.has(key)) byName.set(key, []);
    byName.get(key).push(e);
  }
  const zoneWords = (e) => new Set(norm(`${e.zone} ${e.address}`).split(' ').filter((w) => w.length >= 4 && !/^\d+$/.test(w)));
  const places = new Map();
  for (const [key, list] of byName) {
    // Mismo nombre: mismo sitio si están a menos de 500 m o comparten ciudad/barrio.
    const groups = [];
    for (const e of list) {
      const g = groups.find((g) => g.some((o) =>
        (e.lat != null && o.lat != null) ? km(e, o) < 0.5 : [...zoneWords(e)].some((w) => zoneWords(o).has(w))));
      if (g) g.push(e); else groups.push([e]);
    }
    for (const g of groups) {
      const uids = new Set(g.map((e) => e.uid));
      if (uids.size < 2) continue;
      const pick = (f) => {
        const c = new Map();
        for (const e of g) if (e[f]) c.set(e[f], (c.get(e[f]) || 0) + 1);
        return [...c].sort((a, b) => b[1] - a[1])[0]?.[0] || '';
      };
      const pts = g.filter((e) => e.lat != null);
      const mid = (arr) => { const s = [...arr].sort((a, b) => a - b); return s[Math.floor(s.length / 2)]; };
      const zone = pick('zone');
      const id = `${key}-${norm(zone).split(' ')[0] || 'x'}`.replace(/[^a-z0-9ñ-]+/g, '-').slice(0, 80);
      places.set(id, {
        name: pick('name'), zone, address: pick('address'),
        lat: pts.length ? mid(pts.map((e) => e.lat)) : null,
        lng: pts.length ? mid(pts.map((e) => e.lng)) : null,
        words: [...new Set(norm(`${pick('name')} ${zone}`).split(' ').filter((w) => w.length >= 3))].slice(0, 12),
        since: Timestamp.fromDate(new Date(Math.min(...g.map((e) => +e.at)))),
        people: uids.size >= 5 ? '5+' : 'varias',
      });
    }
  }
  // Altas enviadas desde la web ("¿Abres un restaurante?") que el administrador ha aprobado.
  for (const o of await all(db.collection('openings').where('status', '==', 'approved'))) {
    const d = o.data();
    places.set(`op-${o.id}`.slice(0, 80), {
      name: String(d.name || '').slice(0, 120), zone: String(d.city || '').slice(0, 80), address: String(d.address || '').slice(0, 200),
      lat: null, lng: null, cuisine: String(d.cuisine || '').slice(0, 60), web: String(d.web || '').slice(0, 200),
      opening: String(d.opening || ''), owner: true,
      words: [...new Set(norm(`${d.name} ${d.city}`).split(' ').filter((w) => w.length >= 3))].slice(0, 12),
      since: d.at || Timestamp.now(), people: 'restaurante',
    });
  }
  const current = await all(db.collection('communityPlaces'));
  await batchWrites([
    ...[...places].map(([k, v]) => (b) => b.set(db.collection('communityPlaces').doc(k), { ...v, updated: FieldValue.serverTimestamp() })),
    ...current.filter((d) => !places.has(d.id)).map((d) => (b) => b.delete(d.ref)),
  ]);
  stats.communityPlaces = places.size;
  console.log(`Altas de la comunidad publicadas: ${places.size}`);
}

// Precarga de visitas (reservas y cronología): solo para quien esté autorizado.
// Emails de PRELOAD_EMAILS (variable de GitHub) y los administradores.
{
  const allowed = new Set([
    ...(process.env.PRELOAD_EMAILS || '').split(',').map((s) => s.trim().toLowerCase()).filter(Boolean),
    ...ADMIN_EMAILS,
  ]);
  const uids = new Set();
  for (const u of authUsers) {
    if (u.email && allowed.has(u.email.toLowerCase())) uids.add(u.uid);
  }
  const current = await all(db.collection('features'));
  await batchWrites([
    ...[...uids].map((uid) => (b) =>
      b.set(db.collection('features').doc(uid), { preload: true, since: FieldValue.serverTimestamp() }, { merge: true })),
    ...current.filter((d) => !uids.has(d.id)).map((d) => (b) => b.delete(d.ref)),
  ]);
  console.log(`Precarga de visitas autorizada: ${uids.size}`);
}

// Retención de datos de uso (13 meses) y limpieza de cuentas borradas.
const authUids = new Set(authUsers.map((u) => u.uid));
const cutoffDay = dayKey(daysAgo(400));
const oldActivity = await all(db.collection('activity').where('day', '<', cutoffDay));
const oldEvents = await all(db.collection('events').where('at', '<', Timestamp.fromDate(daysAgo(400))));
const orphanActivity = activity.filter((a) => !authUids.has(a.data().uid));
const orphanEvents = events.filter((e) => !authUids.has(e.data().uid));
const toDelete = [...oldActivity, ...oldEvents, ...orphanActivity, ...orphanEvents];
await batchWrites(toDelete.map((d) => (b) => b.delete(d.ref)));
console.log(`Registros de uso borrados: ${toDelete.length}`);

mkdirSync('out', { recursive: true });
writeFileSync(`out/latest-${ENV}.json`, JSON.stringify({ ...stats, generatedAt: now.toISOString() }, null, 2));
console.log(JSON.stringify({ users: stats.users, duels: stats.duels, restaurantStats: restaurantStats.length }));
