// Agentes de prueba: 5 cuentas (tuemail+bot1 … +bot5) usan la app de PRUEBA entre ellas,
// con las mismas operaciones que hace la app y pasando por las reglas de seguridad reales.
// Solo tocan sus propios datos y al final los borran. Nunca la app definitiva.
// Salida: report.md (resumen para el cuaderno) y results.json.
import fs from 'node:fs';
import { initializeApp } from 'firebase/app';
import { getAuth, signInWithEmailAndPassword, signOut } from 'firebase/auth';
import {
  getFirestore, doc, getDoc, setDoc, updateDoc, deleteDoc, addDoc, collection, getDocs, query,
  where, writeBatch, arrayUnion, arrayRemove, serverTimestamp, deleteField, Timestamp, terminate,
} from 'firebase/firestore';

const CONFIG = {
  apiKey: 'AIzaSyAugf7ZuiLfb4H-CcSuSSTEL-73EN2KjOA',
  authDomain: 'duelseat-dev.firebaseapp.com',
  projectId: 'duelseat-dev',
  messagingSenderId: '316257964681',
  appId: '1:316257964681:web:2426ba27d0674708712c58',
};

// Email base: el primero de ADMIN_EMAILS (o BOT_BASE_EMAIL). Nunca se imprime.
const base = (process.env.BOT_BASE_EMAIL || (process.env.ADMIN_EMAILS || '').split(/[,\s]+/)[0] || '').trim();
if (!base.includes('@')) { console.error('Falta el email base (ADMIN_EMAILS).'); process.exit(2); }
const [local, domain] = base.split('@');
const N = 5;

const results = [];
let section = '';
const sec = (s) => { section = s; };
async function check(name, fn, { expectDenied = false } = {}) {
  const t0 = Date.now();
  try {
    const detail = await fn();
    if (expectDenied) results.push({ section, name, ok: false, detail: 'Se permitió y debería estar prohibido', ms: Date.now() - t0 });
    else results.push({ section, name, ok: true, detail: typeof detail === 'string' ? detail : '', ms: Date.now() - t0 });
  } catch (e) {
    const code = e?.code || e?.message || String(e);
    const denied = String(code).includes('permission-denied') || String(code).includes('PERMISSION_DENIED');
    if (expectDenied && denied) results.push({ section, name, ok: true, detail: 'Bloqueado, como debe', ms: Date.now() - t0 });
    else results.push({ section, name, ok: false, detail: String(code).slice(0, 200), ms: Date.now() - t0 });
  }
}
const assert = (c, msg) => { if (!c) throw new Error(msg); };

// ------------------------------------------------------------ Entrar
const bots = [];
sec('Acceso');
for (let i = 1; i <= N; i++) {
  const app = initializeApp(CONFIG, `bot${i}`);
  const b = { i, alias: `Bot${i}`, app, auth: getAuth(app), db: getFirestore(app) };
  await check(`Bot${i} entra con email y contraseña`, async () => {
    const pw = process.env[`BOT${i}_PASSWORD`];
    assert(pw, `Falta el secreto BOT${i}_PASSWORD`);
    const cred = await signInWithEmailAndPassword(b.auth, `${local}+bot${i}@${domain}`, pw);
    b.uid = cred.user.uid;
  });
  if (b.uid) bots.push(b);
}
const [b1, b2, b3, b4, b5] = bots;
if (bots.length < 3) {
  write();
  console.log(`Solo han entrado ${bots.length} de ${N} cuentas: no se puede seguir.`);
  process.exit(0);
}

// ------------------------------------------------------------ Limpieza previa
async function cleanup() {
  for (const b of bots) {
    const { db, uid } = b;
    for (const col of ['restaurants', 'notifications']) {
      const s = await getDocs(collection(db, 'users', uid, col)).catch(() => null);
      for (const d of s?.docs || []) await deleteDoc(d.ref).catch(() => {});
    }
    // (Las reglas solo dejan consultar las listas de las que eres miembro.)
    const lists = await getDocs(query(collection(db, 'lists'), where('memberIds', 'array-contains', uid))).catch(() => null);
    for (const l of (lists?.docs || []).filter((x) => x.data().ownerId === uid)) {
      for (const sub of ['ratings', 'restaurants']) {
        const s = await getDocs(collection(db, 'lists', l.id, sub)).catch(() => null);
        for (const d of s?.docs || []) await deleteDoc(d.ref).catch(() => {});
      }
      if (l.data().inviteCode) await deleteDoc(doc(db, 'invites', l.data().inviteCode)).catch(() => {});
      await deleteDoc(l.ref).catch(() => {});
    }
    const fr = await getDocs(query(collection(db, 'friendships'), where('users', 'array-contains', uid))).catch(() => null);
    for (const d of fr?.docs || []) {
      const other = d.data().users.find((u) => u !== uid);
      if (bots.some((x) => x.uid === other)) await deleteDoc(d.ref).catch(() => {});
    }
  }
}
await cleanup();

const notify = (from, to, type, title, body, link = '') =>
  setDoc(doc(collection(from.db, 'users', to.uid, 'notifications')), {
    type, title, body, link, from: from.uid, read: false, at: serverTimestamp(),
  });

// ------------------------------------------------------------ Perfiles
sec('Perfil y alias');
for (const b of bots) {
  await check(`${b.alias} guarda su perfil y su alias`, async () => {
    const key = b.alias.toLowerCase();
    const idx = await getDoc(doc(b.db, 'aliasIndex', key));
    const owner = idx.data()?.uid;
    assert(!owner || owner === b.uid, `El alias ${key} ya lo tiene otra cuenta`);
    await setDoc(doc(b.db, 'users', b.uid), {
      alias: b.alias, aliasLower: key, photo: '', photoUrl: '', bio: 'Cuenta de prueba automática',
      city: 'Madrid', cuisines: ['Tapas'], budget: '€€', updatedAt: serverTimestamp(),
    }, { merge: true });
    if (!owner) await setDoc(doc(b.db, 'aliasIndex', key), { uid: b.uid });
  });
}
await check('Bot2 no puede quedarse el alias de Bot1', () => setDoc(doc(b2.db, 'aliasIndex', 'bot1'), { uid: b2.uid }), { expectDenied: true });
await check('Bot1 encuentra a Bot2 por su alias exacto', async () => {
  const d = await getDoc(doc(b1.db, 'aliasIndex', 'bot2'));
  assert(d.data()?.uid === b2.uid, 'No lo encuentra');
});

sec('Privacidad');
await check('Nadie puede listar a todos los usuarios', () => getDocs(collection(b2.db, 'users')), { expectDenied: true });
await check('Se puede abrir el perfil de otra persona', async () => {
  const d = await getDoc(doc(b2.db, 'users', b1.uid));
  assert(d.exists(), 'No se ve');
});
await check('Bot2 no ve los sitios de Bot1', () => getDocs(collection(b2.db, 'users', b1.uid, 'restaurants')), { expectDenied: true });
await check('Bot2 no ve los ajustes privados de Bot1', () => getDoc(doc(b2.db, 'users', b1.uid, 'private', 'settings')), { expectDenied: true });
await check('Bot2 no ve los avisos de Bot1', () => getDocs(collection(b2.db, 'users', b1.uid, 'notifications')), { expectDenied: true });
await check('Bot2 no puede cambiar el perfil de Bot1', () => updateDoc(doc(b2.db, 'users', b1.uid), { bio: 'hackeado' }), { expectDenied: true });

// ------------------------------------------------------------ Amigos
sec('Amigos');
const pair = (a, b) => [a.uid, b.uid].sort();
for (const o of bots.slice(1)) {
  await check(`Bot1 envía solicitud a ${o.alias}`, async () => {
    const users = pair(b1, o);
    await setDoc(doc(b1.db, 'friendships', users.join('_')), { users, requester: b1.uid, status: 'pending', createdAt: serverTimestamp() });
    await notify(b1, o, 'friend_request', 'Solicitud de amistad', 'Bot1 quiere ser tu amigo en DuelsEat.', 'friends');
  });
}
await check('Bot1 no puede aceptar su propia solicitud', () =>
  updateDoc(doc(b1.db, 'friendships', pair(b1, b2).join('_')), { status: 'accepted', acceptedAt: serverTimestamp() }), { expectDenied: true });
for (const o of bots.slice(1)) {
  await check(`${o.alias} ve el aviso y acepta`, async () => {
    const n = await getDocs(query(collection(o.db, 'users', o.uid, 'notifications'), where('type', '==', 'friend_request')));
    assert(n.size >= 1, 'No le llegó el aviso');
    await updateDoc(doc(o.db, 'friendships', pair(b1, o).join('_')), { status: 'accepted', acceptedAt: serverTimestamp() });
  });
}
await check('Bot1 tiene 4 amigos', async () => {
  const s = await getDocs(query(collection(b1.db, 'friendships'), where('users', 'array-contains', b1.uid)));
  const acc = s.docs.filter((d) => d.data().status === 'accepted' && bots.some((b) => d.data().users.includes(b.uid) && b !== b1));
  assert(acc.length === bots.length - 1, `Tiene ${acc.length}`);
});
await check('Bot3 no puede borrar la amistad entre Bot1 y Bot2', () => deleteDoc(doc(b3.db, 'friendships', pair(b1, b2).join('_'))), { expectDenied: true });

// ------------------------------------------------------------ Mis sitios
sec('Mis sitios');
let myRest;
await check('Bot1 guarda un sitio en Quiero ir', async () => {
  const r = await addDoc(collection(b1.db, 'users', b1.uid, 'restaurants'), {
    name: 'Bar de Prueba', zone: 'Madrid', cuisine: 'Tapas', notes: '', address: 'Calle Falsa 123',
    lat: 40.4168, lng: -3.7038, phone: '', website: '', email: '', osmId: 'test:1',
    status: 'pending', wantToGo: true, favorite: false, visits: [], scores: {}, createdAt: serverTimestamp(),
  });
  myRest = r.id;
});
await check('Bot1 marca "He ido" con nota', async () => {
  const d = Timestamp.fromDate(new Date());
  const scores = { comida: 4.5, atencion: 4, ambiente: null };
  await updateDoc(doc(b1.db, 'users', b1.uid, 'restaurants', myRest), {
    visits: [d], visitedAt: d, status: 'visited', wantToGo: false, scores,
    history: arrayUnion({ date: d, scores }),
  });
  const x = (await getDoc(doc(b1.db, 'users', b1.uid, 'restaurants', myRest))).data();
  assert(x.status === 'visited' && x.visits.length === 1, 'No quedó como visitado');
});
await check('Bot1 suma una segunda visita', async () => {
  const ref = doc(b1.db, 'users', b1.uid, 'restaurants', myRest);
  const x = (await getDoc(ref)).data();
  const d2 = Timestamp.fromDate(new Date(Date.now() - 86400000 * 7));
  await updateDoc(ref, { visits: [...x.visits, d2] });
  assert((await getDoc(ref)).data().visits.length === 2, 'No se sumó');
});
await check('Bot1 lo marca como favorito', () => updateDoc(doc(b1.db, 'users', b1.uid, 'restaurants', myRest), { favorite: true }));

// ------------------------------------------------------------ Duelo
sec('Duelo (por número, 1 sitio por persona)');
const code = 'T' + Math.random().toString(36).slice(2, 7).toUpperCase();
const duelRef = doc(collection(b1.db, 'lists'));
await check('Bot1 crea un duelo retando a Bot2 y Bot3', async () => {
  const batch = writeBatch(b1.db);
  batch.set(duelRef, {
    type: 'duel', name: 'Duelo de los bots', ownerId: b1.uid, memberIds: [b1.uid], members: { [b1.uid]: 'Bot1' },
    inviteCode: code, createdAt: serverTimestamp(), status: 'lobby', endMode: 'count', durationDays: 7,
    perPerson: 1, categories: [{ id: 'comida', name: 'Comida' }, { id: 'atencion', name: 'Atención' }],
    prize: 'Paga la cena el último', winBy: 'others', invitedIds: [b2.uid, b3.uid],
  });
  batch.set(doc(b1.db, 'invites', code), { listId: duelRef.id, type: 'duel', name: 'Duelo de los bots', createdBy: b1.uid, createdAt: serverTimestamp() });
  await batch.commit();
  for (const o of [b2, b3]) await notify(b1, o, 'duel_invite', '¡Te han retado!', 'Bot1 te reta en "Duelo de los bots".', `duel:${duelRef.id}`);
});
const dref = (b) => doc(b.db, 'lists', duelRef.id);
await check('Bot2 ve el reto en sus invitaciones', async () => {
  const s = await getDocs(query(collection(b2.db, 'lists'), where('invitedIds', 'array-contains', b2.uid)));
  assert(s.docs.some((d) => d.id === duelRef.id), 'No lo ve');
});
await check('Bot2 acepta el reto', () => updateDoc(dref(b2), {
  memberIds: arrayUnion(b2.uid), [`members.${b2.uid}`]: 'Bot2', invitedIds: arrayRemove(b2.uid),
}));
await check('Bot3 rechaza el reto', () => updateDoc(dref(b3), { invitedIds: arrayRemove(b3.uid) }));
await check('Bot3 ya no puede leer el duelo', () => getDoc(dref(b3)), { expectDenied: true });
await check('Bot4 se une con el código', async () => {
  const inv = await getDoc(doc(b4.db, 'invites', code));
  assert(inv.data()?.listId === duelRef.id, 'El código no lleva al duelo');
  await updateDoc(dref(b4), { memberIds: arrayUnion(b4.uid), [`members.${b4.uid}`]: 'Bot4' });
});
await check('Bot2 no puede cambiar las reglas del duelo (solo el creador)', () => updateDoc(dref(b2), { prize: 'Nada' }), { expectDenied: true });
await check('Bot2 no puede empezar el duelo (solo el creador)', () => updateDoc(dref(b2), { status: 'active', startedAt: serverTimestamp() }), { expectDenied: true });
await check('Bot1 empieza el duelo', () => updateDoc(dref(b1), { status: 'active', startedAt: serverTimestamp(), invitedIds: [] }));
if (b5) await check('Bot5 no puede unirse con el duelo ya empezado', () =>
  updateDoc(dref(b5), { memberIds: arrayUnion(b5.uid), [`members.${b5.uid}`]: 'Bot5' }), { expectDenied: true });
const members = [b1, b2, b4].filter(Boolean);
const proposals = {};
for (const b of members) {
  await check(`${b.alias} propone un sitio`, async () => {
    const r = await addDoc(collection(b.db, 'lists', duelRef.id, 'restaurants'), {
      status: 'pending', name: `Sitio de ${b.alias}`, zone: 'Madrid', cuisine: 'Tapas', notes: '', address: '',
      lat: null, lng: null, phone: '', website: '', email: '', osmId: '', plan: 'idea',
      proposedBy: b.uid, ratedBy: [], createdAt: serverTimestamp(),
    });
    proposals[b.alias] = r.id;
  });
}
await check('Bot2 no puede marcar como puntuado en nombre de otro', () =>
  updateDoc(doc(b2.db, 'lists', duelRef.id, 'restaurants', proposals.Bot1), { ratedBy: [b4.uid] }), { expectDenied: true });
const score = { Bot1: 4, Bot2: 3, Bot4: 5 };
for (const b of members) {
  for (const [who, rid] of Object.entries(proposals)) {
    await check(`${b.alias} puntúa el sitio de ${who}`, async () => {
      const batch = writeBatch(b.db);
      batch.set(doc(b.db, 'lists', duelRef.id, 'ratings', `${rid}_${b.uid}`), {
        restaurantId: rid, uid: b.uid, scores: { comida: score[who], atencion: score[who] - 0.5 }, updatedAt: serverTimestamp(),
      });
      batch.update(doc(b.db, 'lists', duelRef.id, 'restaurants', rid), { ratedBy: arrayUnion(b.uid) });
      await batch.commit();
    });
  }
}
await check('Notas secretas: Bot2 no ve la nota de Bot1 antes del final', () =>
  getDoc(doc(b2.db, 'lists', duelRef.id, 'ratings', `${proposals.Bot2}_${b1.uid}`)), { expectDenied: true });
await check('Bot2 sí ve su propia nota', async () => {
  const d = await getDoc(doc(b2.db, 'lists', duelRef.id, 'ratings', `${proposals.Bot1}_${b2.uid}`));
  assert(d.exists(), 'No la ve');
});
await check('Bot2 no puede escribir una nota a nombre de Bot4', () =>
  setDoc(doc(b2.db, 'lists', duelRef.id, 'ratings', `${proposals.Bot1}_${b4.uid}`), {
    restaurantId: proposals.Bot1, uid: b4.uid, scores: { comida: 1 },
  }), { expectDenied: true });
await check('Todos han puntuado todo', async () => {
  const s = await getDocs(collection(b1.db, 'lists', duelRef.id, 'restaurants'));
  const missing = s.docs.filter((d) => members.some((m) => !d.data().ratedBy.includes(m.uid)));
  assert(missing.length === 0, `Faltan ${missing.length}`);
});
await check('Bot4 cierra el duelo', () => updateDoc(dref(b4), { status: 'finished', finishedAt: serverTimestamp() }));
await check('Tras el final, todos ven todas las notas', async () => {
  const s = await getDocs(collection(b2.db, 'lists', duelRef.id, 'ratings'));
  assert(s.size === members.length * members.length, `Ve ${s.size} de ${members.length ** 2}`);
});
await check('Ganador calculado como en la app (media de las notas de los demás)', async () => {
  const rs = (await getDocs(collection(b1.db, 'lists', duelRef.id, 'ratings'))).docs.map((d) => d.data());
  const avg = (alias) => {
    const rid = proposals[alias];
    const own = members.find((m) => m.alias === alias).uid;
    const v = rs.filter((r) => r.restaurantId === rid && r.uid !== own)
      .map((r) => Object.values(r.scores).reduce((a, b) => a + b, 0) / Object.values(r.scores).length);
    return v.reduce((a, b) => a + b, 0) / v.length;
  };
  const best = Object.keys(proposals).sort((a, b) => avg(b) - avg(a))[0];
  assert(best === 'Bot4', `Gana ${best}`);
  return `Gana Bot4 con ${avg('Bot4').toFixed(2)}`;
});
await check('Con el duelo terminado ya no se puede puntuar', () =>
  setDoc(doc(b2.db, 'lists', duelRef.id, 'ratings', `${proposals.Bot4}_${b2.uid}`), {
    restaurantId: proposals.Bot4, uid: b2.uid, scores: { comida: 1 },
  }), { expectDenied: true });

// ------------------------------------------------------------ Lista compartida
sec('Lista compartida');
const lcode = 'L' + Math.random().toString(36).slice(2, 7).toUpperCase();
const listRef = doc(collection(b3.db, 'lists'));
await check('Bot3 crea una lista compartida', async () => {
  const batch = writeBatch(b3.db);
  batch.set(listRef, { type: 'shared', name: 'Pendientes de los bots', ownerId: b3.uid, memberIds: [b3.uid], members: { [b3.uid]: 'Bot3' }, inviteCode: lcode, createdAt: serverTimestamp() });
  batch.set(doc(b3.db, 'invites', lcode), { listId: listRef.id, type: 'shared', name: 'Pendientes de los bots', createdBy: b3.uid, createdAt: serverTimestamp() });
  await batch.commit();
});
await check('Bot5 se une con el código', () => updateDoc(doc((b5 || b4).db, 'lists', listRef.id), {
  memberIds: arrayUnion((b5 || b4).uid), [`members.${(b5 || b4).uid}`]: (b5 || b4).alias,
}));
await check('Bot5 añade un sitio', () => addDoc(collection((b5 || b4).db, 'lists', listRef.id, 'restaurants'), {
  status: 'pending', name: 'Taberna de los bots', proposedBy: (b5 || b4).uid, ratedBy: [], createdAt: serverTimestamp(),
}));
await check('Bot1 (no es miembro) no ve la lista', () => getDoc(doc(b1.db, 'lists', listRef.id)), { expectDenied: true });
await check('Bot5 no puede borrar la lista (solo la dueña)', () => deleteDoc(doc((b5 || b4).db, 'lists', listRef.id)), { expectDenied: true });
await check('Bot5 sale de la lista', () => updateDoc(doc((b5 || b4).db, 'lists', listRef.id), {
  memberIds: arrayRemove((b5 || b4).uid), [`members.${(b5 || b4).uid}`]: deleteField(),
}));

// ------------------------------------------------------------ Avisos falsos
sec('Avisos');
await check('Bot2 no puede mandar un aviso haciéndose pasar por Bot1', () =>
  setDoc(doc(collection(b2.db, 'users', b3.uid, 'notifications')), { type: 'friend_request', title: 'x', body: 'x', link: '', from: b1.uid, read: false, at: serverTimestamp() }),
  { expectDenied: true });
await check('Bot3 marca sus avisos como leídos', async () => {
  const s = await getDocs(collection(b3.db, 'users', b3.uid, 'notifications'));
  for (const d of s.docs) await updateDoc(d.ref, { read: true });
  return `${s.size} avisos`;
});

// ------------------------------------------------------------ Fin
sec('Limpieza');
await check('Borrar todo lo creado por los bots', () => cleanup());
for (const b of bots) { await signOut(b.auth).catch(() => {}); await terminate(b.db).catch(() => {}); }
write();
const bad = results.filter((r) => !r.ok).length;
console.log(`Agentes: ${results.length} comprobaciones · ${results.length - bad} bien · ${bad} mal`);
process.exit(0);

function write() {
  fs.writeFileSync('results.json', JSON.stringify(results, null, 1));
  const L = [`# Informe de los agentes de prueba (${new Date().toISOString().slice(0, 16).replace('T', ' ')} UTC)`, ''];
  const bad = results.filter((r) => !r.ok);
  L.push(`**${results.length} comprobaciones · ${results.length - bad.length} bien · ${bad.length} mal**`, '');
  let cur = '';
  for (const r of results) {
    if (r.section !== cur) { cur = r.section; L.push('', `## ${cur}`, ''); }
    L.push(`- ${r.ok ? '✅' : '❌'} ${r.name}${r.detail ? ` — ${r.detail}` : ''} (${r.ms} ms)`);
  }
  fs.writeFileSync('report.md', L.join('\n') + '\n');
}
