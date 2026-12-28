// Datos de demostración de los 5 bots en la app de PRUEBA, para ver el panel de
// administración con cifras (notas, visitas, fichas vistas, Reservar…) y probar la app con
// datos parecidos a los reales. Pasa por las reglas de seguridad reales, como la app.
//
// - Solo toca los datos de los bots. Sus sitios llevan demo: true y sus listas empiezan por
//   "Demo · ", y las pruebas de los agentes no los borran.
// - Es repetible: primero borra la demostración anterior de los bots y la vuelve a crear.
// - Sitios reales del catálogo de Madrid (para que también se vea la Media DuelsEat en la app).
// - Nunca escribe correos ni contraseñas en el registro.
//
// Uso (GitHub Actions, "Datos de demostración"): BOT1..5_PASSWORD y ADMIN_EMAILS.
import { initializeApp } from 'firebase/app';
import { getAuth, signInWithEmailAndPassword } from 'firebase/auth';
import {
  getFirestore, doc, getDoc, setDoc, updateDoc, deleteDoc, addDoc, collection, getDocs, query, where,
  writeBatch, arrayUnion, arrayRemove, serverTimestamp, Timestamp, terminate,
} from 'firebase/firestore';

const CONFIG = {
  apiKey: 'AIzaSyAugf7ZuiLfb4H-CcSuSSTEL-73EN2KjOA',
  authDomain: 'duelseat-dev.firebaseapp.com',
  projectId: 'duelseat-dev',
  messagingSenderId: '316257964681',
  appId: '1:316257964681:web:2426ba27d0674708712c58',
};
const DATA = 'https://duelseat-dev-data.web.app';
const N = 5;
// STORE=1: nombres y textos bonitos para las capturas de la ficha de Google Play (datos ficticios).
const STORE = process.env.STORE === '1';
const STORE_ALIASES = ['Lucía', 'Marcos', 'Ana', 'Dani', 'Sara'];
const STORE_BIOS = ['Cazadora de croquetas y terrazas al sol ☀️', 'Si tiene brasa, voy', 'Ramen > todo', 'Probando un sitio nuevo cada semana', 'Brunch los domingos, sin excusas'];
const L_SHARED = STORE ? 'Cenas con amigos' : 'Demo · Cenas de los bots';
const L_DUEL = STORE ? 'Duelo de tapas' : 'Demo · Duelo de tapas';
const isDemoList = (n) => String(n || '').startsWith('Demo · ') || ['Cenas con amigos', 'Duelo de tapas'].includes(n);
const PLACES = Number(process.env.SEED_PLACES || 24);

const base = (process.env.BOT_BASE_EMAIL || (process.env.ADMIN_EMAILS || '').split(/[,\s]+/)[0] || '').trim();
if (!base.includes('@')) { console.error('Falta el email base (ADMIN_EMAILS).'); process.exit(2); }
const [local, domain] = base.split('@');
const emailOf = (i) => `${local}+bot${i}@${domain}`;

// Aleatorio repetible (misma demostración en cada ejecución, salvo SEED).
let seed = Number(process.env.SEED || 20261225);
const rnd = () => ((seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648);
const pick = (xs) => xs[Math.floor(rnd() * xs.length)];
const DAY = 86400e3;
const ago = (days, hour = 13) => new Date(Date.now() - days * DAY - (Date.now() % DAY) + hour * 3600e3);
const ts = (d) => Timestamp.fromDate(d);
const dayKey = (d) => d.toISOString().slice(0, 10);
const clamp = (x) => Math.max(0, Math.min(5, Math.round(x * 2) / 2));
const log = (s) => console.log(s);

// ------------------------------------------------------------ Entrar
const bots = [];
for (let i = 1; i <= N; i++) {
  const app = initializeApp(CONFIG, `bot${i}`);
  const b = { i, alias: STORE ? STORE_ALIASES[i - 1] : `Bot${i}`, app, auth: getAuth(app), db: getFirestore(app) };
  const pw = process.env[`BOT${i}_PASSWORD`];
  if (!pw) { console.error(`Falta BOT${i}_PASSWORD`); process.exit(2); }
  try {
    b.uid = (await signInWithEmailAndPassword(b.auth, emailOf(i), pw)).user.uid;
  } catch (e) {
    console.error(`Bot${i} no puede entrar: ${e.code || e.message}`);
    process.exit(1);
  }
  bots.push(b);
}
const UIDS = bots.map((b) => b.uid);
const D = (b, ...p) => doc(b.db, ...p);
const C = (b, ...p) => collection(b.db, ...p);
log(`Han entrado los ${N} bots.`);

// ------------------------------------------------------------ Sitios del catálogo
const meta = await (await fetch(`${DATA}/catalog/latest.json`)).json();
const cats = meta.cats || [];
const kinds = meta.kinds || [];
const T = meta.tile || 0.02;
const center = { lat: 40.4168, lng: -3.7038 }; // Sol, Madrid
const cx = Math.floor(center.lng / T), cy = Math.floor(center.lat / T);
const pool = [];
for (let dx = -1; dx <= 1; dx++) {
  for (let dy = -1; dy <= 1; dy++) {
    const r = await fetch(`${DATA}/catalog/${meta.release}/t/${cx + dx}_${cy + dy}.json`);
    const body = await r.text();
    if (!body.startsWith('{')) continue;
    for (const row of JSON.parse(body).p || []) {
      const kind = kinds[row[5]] || 'restaurant';
      if (!row[1] || !['restaurant', 'bar', 'cafe'].includes(kind)) continue;
      pool.push({
        osmId: `ov/${row[0]}`, name: String(row[1]), lat: row[2], lng: row[3],
        cuisine: ['Restaurante', 'Bar', 'Cafetería', 'Comida rápida', 'Pub'].includes(cats[row[4]]) ? '' : (cats[row[4]] || ''),
        address: String(row[6] || ''), zone: String(row[7] || 'Madrid'), phone: String(row[8] || ''), website: String(row[9] || ''),
      });
    }
  }
}
// Los que tienen web y teléfono primero (más completos), y de ahí unos cuantos al azar.
pool.sort((a, b) => (b.website ? 1 : 0) + (b.phone ? 1 : 0) - (a.website ? 1 : 0) - (a.phone ? 1 : 0));
const chosen = [];
const top = pool.slice(0, 300);
while (chosen.length < Math.min(PLACES, top.length)) {
  const p = pick(top);
  if (!chosen.includes(p)) chosen.push(p);
}
if (chosen.length < 8) { console.error(`Catálogo: solo ${chosen.length} sitios; no sigo.`); process.exit(1); }
// Cada sitio tiene su "calidad" de base y su popularidad (cuántos bots lo conocen).
for (const [k, p] of chosen.entries()) {
  p.quality = 2.6 + rnd() * 2.2;
  p.popular = k < chosen.length * 0.5; // la mitad, conocidos por los 5 → salen en el panel
}
log(`Catálogo ${meta.release}: ${pool.length} sitios cerca de Sol, elegidos ${chosen.length}.`);

// ------------------------------------------------------------ Borrar la demostración anterior
for (const b of bots) {
  const s = await getDocs(query(C(b, 'users', b.uid, 'restaurants'), where('demo', '==', true)));
  for (const d of s.docs) await deleteDoc(d.ref);
  const ls = await getDocs(query(C(b, 'lists'), where('memberIds', 'array-contains', b.uid)));
  for (const l of ls.docs.filter((x) => x.data().ownerId === b.uid && isDemoList(x.data().name))) {
    for (const sub of ['ratings', 'restaurants']) {
      const ss = await getDocs(collection(b.db, 'lists', l.id, sub)).catch(() => null);
      for (const d of ss?.docs || []) await deleteDoc(d.ref).catch(() => {});
    }
    if (l.data().inviteCode) await deleteDoc(D(b, 'invites', l.data().inviteCode)).catch(() => {});
    await deleteDoc(l.ref).catch(() => {});
  }
}
log('Demostración anterior borrada.');

// ------------------------------------------------------------ Perfiles y amistades
const CUISINES = ['Tapas', 'Italiana', 'Japonesa', 'Española', 'Mexicana', 'Hamburguesas', 'Vegetariana', 'India'];
for (const b of bots) {
  // Perfil e índice de alias en el mismo lote (las reglas lo exigen para que el alias sea único).
  const key = b.alias.toLowerCase();
  const idx = await getDoc(D(b, 'aliasIndex', key));
  const owner = idx.data()?.uid;
  if (owner && owner !== b.uid) {
    if (!STORE) throw new Error(`El alias ${key} ya lo tiene otra cuenta`);
    log(`El alias ${b.alias} ya está cogido: Bot${b.i} sigue con su nombre`);
    b.alias = `Bot${b.i}`;
    continue;
  }
  const pb = writeBatch(b.db);
  pb.set(D(b, 'users', b.uid), {
    alias: b.alias, aliasLower: key, photo: '', photoUrl: '', bio: STORE ? STORE_BIOS[b.i - 1] : 'Cuenta de prueba (datos de demostración)',
    city: 'Madrid', cuisines: [pick(CUISINES), pick(CUISINES)], budget: pick(['€', '€€', '€€€']), updatedAt: serverTimestamp(),
  }, { merge: true });
  if (!owner) pb.set(D(b, 'aliasIndex', key), { uid: b.uid });
  await pb.commit();
  // Las pruebas de los agentes dejan a Bot1 fuera de las medias (opt-out): aquí cuentan todos.
  await setDoc(D(b, 'users', b.uid, 'private', 'settings'), { statsOptOut: false }, { merge: true });
}
const pairIds = (a, b) => [a.uid, b.uid].sort();
let friends = 0;
for (let x = 0; x < N; x++) {
  for (let y = x + 1; y < N; y++) {
    const [a, b] = [bots[x], bots[y]];
    if ((x + y) % 3 === 2) continue; // no todos son amigos de todos
    const id = pairIds(a, b).join('_');
    const ex = await getDoc(D(a, 'friendships', id)).catch(() => null);
    if (ex?.exists() && ex.data().status === 'accepted') { friends++; continue; }
    if (!ex?.exists()) {
      await setDoc(D(a, 'friendships', id), { users: pairIds(a, b), requester: a.uid, status: 'pending', createdAt: serverTimestamp() });
    }
    await updateDoc(D(b, 'friendships', id), { status: 'accepted', acceptedAt: serverTimestamp() });
    friends++;
  }
}
log(`Amistades entre bots: ${friends}.`);

// ------------------------------------------------------------ Mis sitios: visitas y notas
const CATS = ['comida', 'bebida', 'precio', 'calidad_precio', 'atencion', 'ambiente', 'postres', 'espera'];
const bias = Object.fromEntries(bots.map((b) => [b.uid, (rnd() - 0.5) * 1.2])); // exigentes y generosos
let saved = 0, visitedN = 0, visitsN = 0;
for (const b of bots) {
  for (const p of chosen) {
    if (!p.popular && rnd() < 0.55) continue;
    const went = rnd() < (p.popular ? 0.85 : 0.6);
    const visits = [];
    if (went) {
      const n = 1 + Math.floor(rnd() * (p.quality > 4 ? 4 : 2));
      for (let k = 0; k < n; k++) visits.push(ago(Math.floor(rnd() * 330), 13 + Math.floor(rnd() * 9)));
      visits.sort((a, c) => a - c);
    }
    const history = visits.map((v) => ({
      date: ts(v),
      scores: Object.fromEntries(CATS.map((c) => [c, rnd() < 0.08 ? null : clamp(p.quality + bias[b.uid] + (rnd() - 0.5) * 1.4)])),
    }));
    const scores = history.length ? history[history.length - 1].scores : {};
    await addDoc(C(b, 'users', b.uid, 'restaurants'), {
      name: p.name, zone: p.zone, cuisine: p.cuisine, notes: '', address: p.address, lat: p.lat, lng: p.lng,
      phone: p.phone, website: p.website, email: '', osmId: p.osmId,
      status: went ? 'visited' : 'pending', wantToGo: !went || rnd() < 0.15, favorite: went && p.quality > 4 && rnd() < 0.6,
      visits: visits.map(ts), ...(went ? { visitedAt: ts(visits[visits.length - 1]) } : {}),
      scores, history, createdAt: ts(went ? visits[0] : ago(Math.floor(rnd() * 120))), demo: true,
    });
    saved++;
    if (went) { visitedN++; visitsN += visits.length; }
  }
}
log(`Sitios guardados: ${saved} (con visita ${visitedN}, visitas ${visitsN}).`);

// ------------------------------------------------------------ Lista compartida y duelo
const newCode = (p) => p + Math.floor(rnd() * 36 ** 5).toString(36).toUpperCase().padStart(5, '0');
async function createList(owner, data) {
  const code = newCode(data.type === 'duel' ? 'T' : 'L');
  const ref = doc(C(owner, 'lists'));
  const batch = writeBatch(owner.db);
  batch.set(ref, { ownerId: owner.uid, memberIds: [owner.uid], members: { [owner.uid]: owner.alias }, inviteCode: code, createdAt: serverTimestamp(), ...data });
  batch.set(D(owner, 'invites', code), { listId: ref.id, type: data.type, name: data.name, createdBy: owner.uid, createdAt: serverTimestamp() });
  await batch.commit();
  return ref.id;
}
const join = (b, id) => updateDoc(D(b, 'lists', id), { memberIds: arrayUnion(b.uid), [`members.${b.uid}`]: b.alias });
const placeDoc = (b, p, extra = {}) => ({
  status: 'pending', name: p.name, zone: p.zone, cuisine: p.cuisine, notes: '', address: p.address, lat: p.lat, lng: p.lng,
  phone: p.phone, website: p.website, email: '', osmId: p.osmId, plan: 'idea', proposedBy: b.uid, ratedBy: [], createdAt: serverTimestamp(), ...extra,
});
const rate = (b, id, r, scores) => {
  const batch = writeBatch(b.db);
  batch.set(D(b, 'lists', id, 'ratings', `${r}_${b.uid}`), { restaurantId: r, uid: b.uid, scores, updatedAt: serverTimestamp() });
  batch.update(D(b, 'lists', id, 'restaurants', r), { ratedBy: arrayUnion(b.uid) });
  return batch.commit();
};
const scoresFor = (b, p, cats = CATS) => Object.fromEntries(cats.map((c) => [c, clamp(p.quality + bias[b.uid] + (rnd() - 0.5))]));

// Lista compartida entre los 5, con 6 sitios ya visitados y puntuados por todos.
try {
  const [owner, ...rest] = bots;
  const id = await createList(owner, { type: 'shared', name: L_SHARED });
  for (const b of rest) await join(b, id);
  for (const p of chosen.filter((x) => x.popular).slice(0, 6)) {
    const by = pick(bots);
    const r = (await addDoc(C(by, 'lists', id, 'restaurants'), placeDoc(by, p, { plan: 'visited', status: 'visited', visitedAt: ts(ago(Math.floor(rnd() * 60))) }))).id;
    for (const b of bots) await rate(b, id, r, scoresFor(b, p));
  }
  log('Lista compartida creada.');
} catch (e) { log(`AVISO lista compartida: ${e.code || e.message}`); }

// Duelo terminado entre los 5 (cada uno propone un sitio y todos puntúan los de los demás).
try {
  const [owner, ...rest] = bots;
  const id = await createList(owner, {
    type: 'duel', name: L_DUEL, status: 'lobby', endMode: 'count', durationDays: 14, perPerson: 1,
    categories: [{ id: 'comida', name: 'Comida' }, { id: 'atencion', name: 'Atención' }, { id: 'ambiente', name: 'Ambiente' }],
    prize: 'Paga la cena el último', winBy: 'others', invitedIds: rest.map((b) => b.uid),
  });
  for (const b of rest) {
    await updateDoc(D(b, 'lists', id), { memberIds: arrayUnion(b.uid), [`members.${b.uid}`]: b.alias, invitedIds: arrayRemove(b.uid) });
  }
  await updateDoc(D(owner, 'lists', id), { status: 'active', startedAt: serverTimestamp(), invitedIds: [] });
  const props = [];
  for (const [k, b] of bots.entries()) {
    const p = chosen[(k * 2) % chosen.length];
    const r = (await addDoc(C(b, 'lists', id, 'restaurants'), placeDoc(b, p, { plan: 'visited', status: 'visited', visitedAt: ts(ago(3 + k)) }))).id;
    props.push({ r, p, by: b.uid });
  }
  for (const { r, p, by } of props) {
    for (const b of bots) if (b.uid !== by) await rate(b, id, r, scoresFor(b, p, ['comida', 'atencion', 'ambiente']));
  }
  try {
    await updateDoc(D(bots[1], 'lists', id), { status: 'finished', finishedAt: serverTimestamp() });
    log('Duelo creado y terminado.');
  } catch (e) {
    log(`Duelo creado (en marcha; lo cerrará el proceso de duelos): ${e.code || e.message}`);
  }
} catch (e) { log(`AVISO duelo: ${e.code || e.message}`); }

// ------------------------------------------------------------ Uso: días activos y eventos
let act = 0, evs = 0;
for (const b of bots) {
  const platform = b.i % 2 ? 'android' : 'web';
  const days = new Set();
  for (let k = 0; k < 40; k++) days.add(Math.floor(rnd() * rnd() * 60)); // más días recientes
  days.add(0);
  for (const n of days) {
    const d = ago(n);
    await setDoc(D(b, 'activity', `${b.uid}_${dayKey(d)}`), { uid: b.uid, day: dayKey(d), at: ts(d), platform, build: 'demo' });
    act++;
  }
  const ev = (type, n, props = {}) => addDoc(C(b, 'events'), { type, uid: b.uid, at: ts(ago(n, 10 + Math.floor(rnd() * 12))), platform, props });
  for (let k = 0; k < 30; k++) {
    const p = pick(chosen.filter((x) => x.popular || rnd() < 0.3));
    const n = Math.floor(rnd() * 29);
    await ev('place_view', n, { osmId: p.osmId, src: pick(['reco', 'search', 'terrace']) });
    evs++;
    const roll = rnd();
    if (roll < 0.18) { await ev('booking_click', n, { osmId: p.osmId, hasWebsite: !!p.website, source: 'sheet' }); evs++; }
    else if (roll < 0.38) { await ev('contact_click', n, { kind: pick(['phone', 'web', 'map', 'map']), osmId: p.osmId, source: 'sheet' }); evs++; }
    else if (roll < 0.55) { await ev('reco_action', n, { a: pick(['open', 'open', 'save', 'hide']), cuisine: p.cuisine, osmId: p.osmId }); evs++; }
  }
  for (let k = 0; k < 12; k++) { await ev('place_search', Math.floor(rnd() * 29), { results: 1 + Math.floor(rnd() * 20) }); evs++; }
  for (let k = 0; k < 8; k++) { await ev('startup', Math.floor(rnd() * 29), {}); evs++; }
  if (rnd() < 0.6) { await ev('invite_copy', Math.floor(rnd() * 29), {}); evs++; }
  await ev('voucher_interest', Math.floor(rnd() * 29), { answer: rnd() < 0.7 ? 'yes' : 'no' });
  evs++;
}
log(`Días activos: ${act} · eventos: ${evs}.`);

for (const b of bots) await terminate(b.db).catch(() => {});
log('Listo. Lanza "Métricas diarias" para verlo en el panel.');
process.exit(0);
