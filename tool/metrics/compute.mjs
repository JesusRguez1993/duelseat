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

const [profiles, activity, friendships, lists, restaurants, ratings, privateDocs, events] =
  await Promise.all([
    all(db.collection('users')),
    all(db.collection('activity').where('day', '>=', dayKey(daysAgo(130)))),
    all(db.collection('friendships')),
    all(db.collection('lists')),
    all(db.collectionGroup('restaurants')),
    all(db.collectionGroup('ratings')),
    all(db.collectionGroup('private')),
    all(db.collection('events').where('at', '>=', Timestamp.fromDate(daysAgo(30)))),
  ]);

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

// ------------------------------------------------------------ Restaurantes
const optOut = new Set();
for (const p of privateDocs) {
  if (p.id === 'settings' && p.data().statsOptOut === true) {
    optOut.add(p.ref.parent.parent.id);
  }
}

let saved = 0, visited = 0, withLocation = 0, personalTotal = 0;
const nameByOsm = new Map();
const listRestaurant = new Map(); // `${listId}/${rid}` -> {osmId}
// osmId -> { people: Map(uid -> [vectores]), lists: Set, duels: Set }
const agg = new Map();
const bucket = (osmId) => {
  if (!agg.has(osmId)) agg.set(osmId, { people: new Map(), lists: new Set(), duels: new Set() });
  return agg.get(osmId);
};
const addVector = (osmId, uid, scores) => {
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
  },
  restaurants: {
    saved,
    visited,
    ratings: ratingsTotal + visited,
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
