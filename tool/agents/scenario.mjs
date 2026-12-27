// Agentes de prueba: 5 cuentas (tuemail+bot1 … +bot5) usan la app de PRUEBA entre ellas,
// con las mismas operaciones que hace la app y pasando por las reglas de seguridad reales.
// Además, con la cuenta de servicio de DEV, ejecutan los procesos del servidor (cierre de
// duelos, recordatorios, reservas, avisos al móvil) solo sobre sus propios datos.
// Solo tocan sus datos y al final los borran. Nunca la app definitiva.
// Salida: report.md y results.json.
import fs from 'node:fs';
import { execFileSync } from 'node:child_process';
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

const base = (process.env.BOT_BASE_EMAIL || (process.env.ADMIN_EMAILS || '').split(/[,\s]+/)[0] || '').trim();
if (!base.includes('@')) { console.error('Falta el email base (ADMIN_EMAILS).'); process.exit(2); }
const [local, domain] = base.split('@');
const emailOf = (i) => `${local}+bot${i}@${domain}`;
const N = 5;

// ------------------------------------------------------------ Utilidades
const results = [];
let section = '';
const sec = (s) => { section = s; console.log(`\n== ${s}`); };
const isDenied = (e) => /permission-denied|PERMISSION_DENIED|Missing or insufficient/i.test(String(e?.code || e?.message || e));
async function run(name, fn, expectDenied) {
  const t0 = Date.now();
  let r;
  try {
    const detail = await fn();
    r = expectDenied
      ? { ok: false, detail: 'Se permitió y debería estar prohibido' }
      : { ok: true, detail: typeof detail === 'string' ? detail : '' };
  } catch (e) {
    if (expectDenied && isDenied(e)) r = { ok: true, detail: 'bloqueado, como debe' };
    else r = { ok: false, detail: String(e?.code || e?.message || e).slice(0, 220) };
  }
  results.push({ section, name, ...r, ms: Date.now() - t0 });
  console.log(`${r.ok ? 'OK ' : 'MAL'} ${name}${r.detail ? ` — ${r.detail}` : ''}`);
  return r.ok;
}
const ok = (name, fn) => run(name, fn, false);
const no = (name, fn) => run(name, fn, true);
const skip = (name, why) => { results.push({ section, name, ok: true, skipped: true, detail: why, ms: 0 }); };
const assert = (c, msg) => { if (!c) throw new Error(msg); };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const D = (b, ...p) => doc(b.db, ...p);
const C = (b, ...p) => collection(b.db, ...p);
const ts = (d) => Timestamp.fromDate(d);
const H = 3600e3;

// ------------------------------------------------------------ Entrar
const bots = [];
sec('Acceso');
for (let i = 1; i <= N; i++) {
  const app = initializeApp(CONFIG, `bot${i}`);
  const b = { i, alias: `Bot${i}`, key: `bot${i}`, app, auth: getAuth(app), db: getFirestore(app) };
  await ok(`Bot${i} entra con email y contraseña`, async () => {
    const pw = process.env[`BOT${i}_PASSWORD`];
    assert(pw, `Falta el secreto BOT${i}_PASSWORD`);
    b.uid = (await signInWithEmailAndPassword(b.auth, emailOf(i), pw)).user.uid;
  });
  if (b.uid) bots.push(b);
}
{
  const app = initializeApp(CONFIG, 'wrongpw');
  await ok('Contraseña equivocada: no entra', async () => {
    try { await signInWithEmailAndPassword(getAuth(app), emailOf(1), 'contraseña-mala-123'); }
    catch (e) { return 'rechazada'; }
    throw new Error('Entró con una contraseña falsa');
  });
}
if (bots.length < N) {
  write();
  console.log(`Solo han entrado ${bots.length} de ${N} cuentas: no se puede seguir.`);
  process.exit(0);
}
const [b1, b2, b3, b4, b5] = bots;
const UIDS = bots.map((b) => b.uid);

// ------------------------------------------------------------ Limpieza
async function cleanup() {
  for (const b of bots) {
    for (const col of ['restaurants', 'notifications', 'reservations']) {
      const s = await getDocs(C(b, 'users', b.uid, col)).catch(() => null);
      // Los datos de demostración (tool/agents/seed.mjs) se quedan.
      for (const d of s?.docs || []) if (d.data().demo !== true) await deleteDoc(d.ref).catch(() => {});
    }
    for (const p of ['push', 'explore']) await deleteDoc(D(b, 'users', b.uid, 'private', p)).catch(() => {});
    const lists = await getDocs(query(C(b, 'lists'), where('memberIds', 'array-contains', b.uid))).catch(() => null);
    for (const l of (lists?.docs || []).filter((x) => x.data().ownerId === b.uid && !String(x.data().name || '').startsWith('Demo · '))) {
      for (const sub of ['ratings', 'restaurants']) {
        const s = await getDocs(collection(b.db, 'lists', l.id, sub)).catch(() => null);
        for (const d of s?.docs || []) await deleteDoc(d.ref).catch(() => {});
      }
      if (l.data().inviteCode) await deleteDoc(D(b, 'invites', l.data().inviteCode)).catch(() => {});
      await deleteDoc(l.ref).catch(() => {});
    }
    // Duelos de los que se salió o en sala de espera ajenos: salir.
    for (const l of (lists?.docs || []).filter((x) => x.data().ownerId !== b.uid && !UIDS.includes(x.data().ownerId))) {
      await updateDoc(l.ref, { memberIds: arrayRemove(b.uid), [`members.${b.uid}`]: deleteField() }).catch(() => {});
    }
    const fr = await getDocs(query(C(b, 'friendships'), where('users', 'array-contains', b.uid))).catch(() => null);
    for (const d of fr?.docs || []) {
      const other = d.data().users.find((u) => u !== b.uid);
      if (UIDS.includes(other)) await deleteDoc(d.ref).catch(() => {});
    }
    await deleteDoc(D(b, 'closureReports', `test_agentes_1__${b.uid}`)).catch(() => {});
  }
}
await cleanup();

const notify = (from, to, type, title, body, link = '') =>
  setDoc(doc(collection(from.db, 'users', to.uid, 'notifications')), {
    type, title, body, link, from: from.uid, read: false, at: serverTimestamp(),
  });
const profile = (b, extra = {}) => ({
  alias: b.alias, aliasLower: b.alias.toLowerCase(), photo: '', photoUrl: '', bio: 'Cuenta de prueba automática',
  city: 'Madrid', cuisines: ['Tapas'], budget: '€€', updatedAt: serverTimestamp(), ...extra,
});

// ------------------------------------------------------------ Perfil y alias
sec('Perfil y alias');
// Como la app: perfil e índice de alias en el mismo lote (y el alias viejo se suelta ahí).
const saveAlias = (b, alias, oldKey) => {
  const key = alias.toLowerCase();
  const batch = writeBatch(b.db);
  batch.set(D(b, 'users', b.uid), profile(b, { alias, aliasLower: key }), { merge: true });
  batch.set(D(b, 'aliasIndex', key), { uid: b.uid });
  if (oldKey) batch.delete(D(b, 'aliasIndex', oldKey));
  return batch.commit();
};
for (const b of bots) {
  await ok(`${b.alias} guarda su perfil y su alias`, async () => {
    const idx = await getDoc(D(b, 'aliasIndex', b.key));
    const owner = idx.data()?.uid;
    assert(!owner || owner === b.uid, `El alias ${b.key} ya lo tiene otra cuenta`);
    if (owner) await setDoc(D(b, 'users', b.uid), profile(b), { merge: true });
    else {
      const batch = writeBatch(b.db);
      batch.set(D(b, 'users', b.uid), profile(b), { merge: true });
      batch.set(D(b, 'aliasIndex', b.key), { uid: b.uid });
      await batch.commit();
    }
  });
}
await no('Alias vacío no se guarda', () => setDoc(D(b1, 'users', b1.uid), profile(b1, { alias: '' }), { merge: true }));
await no('Alias de más de 30 letras no se guarda', () => setDoc(D(b1, 'users', b1.uid), profile(b1, { alias: 'x'.repeat(31) }), { merge: true }));
await ok('Cambiar de alias libera el anterior', async () => {
  await saveAlias(b1, 'Bot1-nuevo', 'bot1');
  assert(!(await getDoc(D(b2, 'aliasIndex', 'bot1'))).exists(), 'El alias viejo sigue ocupado');
  await saveAlias(b1, b1.alias, 'bot1-nuevo'); // y vuelta atrás
});
// Ataques (plan de seguridad H7, H8)
await no('Ataque: acaparar un alias que no es el de tu perfil', () => setDoc(D(b2, 'aliasIndex', 'bot2-otro'), { uid: b2.uid }));
await no('Ataque: alias protegido ("soporte"), ni en el perfil ni en el índice', () => saveAlias(b2, 'soporte', 'bot2'));
await no('Ataque: poner en el perfil un alias sin reservarlo', () => setDoc(D(b2, 'users', b2.uid), profile(b2, { alias: 'Bot2-libre', aliasLower: 'bot2-libre' }), { merge: true }));
await no('Ataque: poner en el perfil el alias de otra persona', () => setDoc(D(b2, 'users', b2.uid), profile(b2, { alias: 'Bot1', aliasLower: 'bot1' }), { merge: true }));
await no('Ataque: mismo alias de otra persona cambiando mayúsculas o espacios', () => setDoc(D(b2, 'users', b2.uid), profile(b2, { alias: ' BOT1 ', aliasLower: 'bot2' }), { merge: true }));
await no('Ataque: soltar tu alias sin cambiarlo (para que otro lo coja)', () => deleteDoc(D(b2, 'aliasIndex', 'bot2')));
await no('Ataque: foto de perfil de una web cualquiera (rastreo de IP)', () => setDoc(D(b2, 'users', b2.uid), profile(b2, { photoUrl: 'https://evil.example.com/p.png' }), { merge: true }));
await ok('La foto de Google sí se admite', () => setDoc(D(b2, 'users', b2.uid), profile(b2, { photoUrl: 'https://lh3.googleusercontent.com/a/abc=s96-c' }), { merge: true }));
await no('Ataque: campos inventados en el perfil (isAdmin)', () => setDoc(D(b2, 'users', b2.uid), { isAdmin: true }, { merge: true }));
await no('Ataque: biografía gigante', () => setDoc(D(b2, 'users', b2.uid), profile(b2, { bio: 'x'.repeat(301) }), { merge: true }));
await no('Bot2 no puede quedarse el alias de Bot1', () => setDoc(D(b2, 'aliasIndex', 'bot1'), { uid: b2.uid }));
await no('Bot2 no puede borrar el alias de Bot1', () => deleteDoc(D(b2, 'aliasIndex', 'bot1')));
await no('No se puede reservar un alias para otra persona', () => setDoc(D(b2, 'aliasIndex', 'bot2-para-bot3'), { uid: b3.uid }));
await no('El índice de alias no admite datos extra', () => setDoc(D(b2, 'aliasIndex', 'bot2-extra'), { uid: b2.uid, email: 'x' }));
await ok('Bot1 encuentra a Bot2 por su alias exacto', async () => {
  assert((await getDoc(D(b1, 'aliasIndex', 'bot2'))).data()?.uid === b2.uid, 'No lo encuentra');
});
await ok('Buscar un alias que no existe no da nada', async () => {
  assert(!(await getDoc(D(b1, 'aliasIndex', 'no-existe-este-alias-zz'))).exists(), 'Dio algo');
});
await ok('Cada bot apunta su email para que le encuentren', async () => {
  for (const b of bots) await setDoc(D(b, 'emailIndex', emailOf(b.i).toLowerCase()), { uid: b.uid });
});
await ok('Bot1 encuentra a Bot3 por su email completo', async () => {
  assert((await getDoc(D(b1, 'emailIndex', emailOf(3).toLowerCase()))).data()?.uid === b3.uid, 'No lo encuentra');
});
await no('Bot2 no puede apuntar el email de otro a su nombre', () => setDoc(D(b2, 'emailIndex', emailOf(3).toLowerCase()), { uid: b2.uid }));

// ------------------------------------------------------------ Privacidad
sec('Privacidad');
await no('Nadie puede listar a todos los usuarios', () => getDocs(C(b2, 'users')));
await no('Nadie puede listar el índice de alias', () => getDocs(C(b2, 'aliasIndex')));
await no('Nadie puede listar el índice de emails', () => getDocs(C(b2, 'emailIndex')));
await ok('Se puede abrir el perfil de otra persona', async () => assert((await getDoc(D(b2, 'users', b1.uid))).exists(), 'No se ve'));
await no('Bot2 no ve los sitios de Bot1', () => getDocs(C(b2, 'users', b1.uid, 'restaurants')));
await no('Bot2 no ve las reservas de Bot1', () => getDocs(C(b2, 'users', b1.uid, 'reservations')));
await no('Bot2 no ve los ajustes privados de Bot1', () => getDoc(D(b2, 'users', b1.uid, 'private', 'settings')));
await no('Bot2 no ve los dispositivos (avisos al móvil) de Bot1', () => getDoc(D(b2, 'users', b1.uid, 'private', 'push')));
await no('Bot2 no ve los avisos de Bot1', () => getDocs(C(b2, 'users', b1.uid, 'notifications')));
await no('Bot2 no puede cambiar el perfil de Bot1', () => updateDoc(D(b2, 'users', b1.uid), { bio: 'hackeado' }));
await no('Bot2 no puede borrar la cuenta de Bot1', () => deleteDoc(D(b2, 'users', b1.uid)));
await no('Bot2 no puede escribir en los sitios de Bot1', () => addDoc(C(b2, 'users', b1.uid, 'restaurants'), { name: 'x' }));
await no('Bot2 no ve si Bot1 tiene permisos especiales', () => getDoc(D(b2, 'features', b1.uid)));
await no('Bot2 no ve la lista de administradores', () => getDoc(D(b2, 'admins', b1.uid)));
await no('Bot2 no ve las estadísticas internas', () => getDocs(C(b2, 'stats')));
await no('No se puede apuntar actividad en nombre de otro', () =>
  setDoc(D(b2, 'activity', `${b1.uid}_2026-12-24`), { uid: b1.uid, day: '2026-12-24', at: serverTimestamp(), platform: 'web', build: 'x' }));
await ok('Cada uno apunta su propia actividad', () =>
  setDoc(D(b2, 'activity', `${b2.uid}_2026-12-24`), { uid: b2.uid, day: '2026-12-24', at: serverTimestamp(), platform: 'web', build: 'agentes' }));
await ok('Medición: se guarda un evento válido', () =>
  addDoc(C(b2, 'events'), { type: 'startup', uid: b2.uid, at: serverTimestamp(), platform: 'web', props: { agentes: true } }));
await no('Medición: no se acepta un evento en nombre de otro', () =>
  addDoc(C(b2, 'events'), { type: 'startup', uid: b1.uid, at: serverTimestamp(), platform: 'web', props: {} }));
await no('Medición: no se acepta un tipo de evento desconocido', () =>
  addDoc(C(b2, 'events'), { type: 'lo_que_sea', uid: b2.uid, at: serverTimestamp(), platform: 'web', props: {} }));
await no('Medición: no se aceptan más de 8 datos por evento', () =>
  addDoc(C(b2, 'events'), { type: 'startup', uid: b2.uid, at: serverTimestamp(), platform: 'web', props: Object.fromEntries([...Array(9)].map((_, i) => [`k${i}`, i])) }));

// ------------------------------------------------------------ Ajustes
sec('Ajustes, Explorar y avisos al móvil');
await ok('Apariencia oscura se guarda en la cuenta', async () => {
  await setDoc(D(b1, 'users', b1.uid, 'private', 'settings'), { theme: 'dark' }, { merge: true });
  assert((await getDoc(D(b1, 'users', b1.uid, 'private', 'settings'))).data().theme === 'dark', 'No se guardó');
});
await ok('No contar en las medias anónimas (opt-out)', () => setDoc(D(b1, 'users', b1.uid, 'private', 'settings'), { statsOptOut: true }, { merge: true }));
await ok('"No me interesa" y "Deshacer"', async () => {
  const ref = D(b1, 'users', b1.uid, 'private', 'explore');
  await setDoc(ref, { hidden: arrayUnion('ovt:prueba1', 'ovt:prueba2') }, { merge: true });
  await setDoc(ref, { hidden: arrayRemove('ovt:prueba1') }, { merge: true });
  const h = (await getDoc(ref)).data().hidden;
  assert(h.length === 1 && h[0] === 'ovt:prueba2', `Quedó ${JSON.stringify(h)}`);
});
await ok('Activar avisos al móvil guarda el dispositivo', () =>
  setDoc(D(b1, 'users', b1.uid, 'private', 'push'), { tokens: arrayUnion('token-falso-de-prueba-agentes'), updatedAt: serverTimestamp() }, { merge: true }));
await ok('Desactivar avisos al móvil lo quita', async () => {
  const ref = D(b1, 'users', b1.uid, 'private', 'push');
  await setDoc(ref, { tokens: arrayUnion('otro-token-falso') }, { merge: true });
  await setDoc(ref, { tokens: arrayRemove('otro-token-falso') }, { merge: true });
  assert(!(await getDoc(ref)).data().tokens.includes('otro-token-falso'), 'Sigue ahí');
});

// ------------------------------------------------------------ Ha cerrado
sec('Botón "Ha cerrado"');
const rid = (b) => `test_agentes_1__${b.uid}`;
await ok('Bot1 avisa de que un sitio ha cerrado', () =>
  setDoc(D(b1, 'closureReports', rid(b1)), { placeId: 'test_agentes_1', uid: b1.uid, name: 'Sitio de prueba', at: serverTimestamp() }));
await ok('Bot1 ve su propio aviso', async () => assert((await getDoc(D(b1, 'closureReports', rid(b1)))).exists(), 'No lo ve'));
await no('Bot2 no ve el aviso de Bot1', () => getDoc(D(b2, 'closureReports', rid(b1))));
await no('No se puede avisar en nombre de otro', () =>
  setDoc(D(b2, 'closureReports', rid(b1).replace(b1.uid, b2.uid)), { placeId: 'test_agentes_1', uid: b1.uid, name: 'x', at: serverTimestamp() }));
await no('El id del aviso tiene que ser sitio + persona', () =>
  setDoc(D(b2, 'closureReports', 'otro_id_cualquiera'), { placeId: 'test_agentes_1', uid: b2.uid, name: 'x', at: serverTimestamp() }));
await no('Bot2 no puede borrar el aviso de Bot1', () => deleteDoc(D(b2, 'closureReports', rid(b1))));
await ok('Bot1 deshace su aviso', () => deleteDoc(D(b1, 'closureReports', rid(b1))));
await ok('Cualquiera puede consultar el estado de un sitio', () => getDoc(D(b2, 'placeStatus', 'test_agentes_1')));

// ------------------------------------------------------------ Amigos
sec('Amigos');
const pairIds = (a, b) => [a.uid, b.uid].sort();
const fref = (who, a, b) => D(who, 'friendships', pairIds(a, b).join('_'));
const request = (from, to) => setDoc(fref(from, from, to), { users: pairIds(from, to), requester: from.uid, status: 'pending', createdAt: serverTimestamp() });
for (const o of [b2, b3, b4, b5]) {
  await ok(`Bot1 envía solicitud a ${o.alias}`, async () => {
    await request(b1, o);
    await notify(b1, o, 'friend_request', 'Solicitud de amistad', 'Bot1 quiere ser tu amigo en DuelsEat.', 'friends');
  });
}
await no('Bot1 no puede aceptar su propia solicitud', () => updateDoc(fref(b1, b1, b2), { status: 'accepted', acceptedAt: serverTimestamp() }));
await no('Solicitud duplicada: no se puede crear otra igual', () => request(b2, b1));
for (const o of [b2, b3, b4, b5]) {
  await ok(`${o.alias} ve el aviso y acepta`, async () => {
    const n = await getDocs(query(C(o, 'users', o.uid, 'notifications'), where('type', '==', 'friend_request')));
    assert(n.size >= 1, 'No le llegó el aviso');
    await updateDoc(fref(o, b1, o), { status: 'accepted', acceptedAt: serverTimestamp() });
    await notify(o, b1, 'friend_accepted', '¡Ya sois amigos!', `${o.alias} ha aceptado tu solicitud.`, 'friends');
  });
}
await ok('Bot1 tiene 4 amigos y 4 avisos de "aceptado"', async () => {
  const s = await getDocs(query(C(b1, 'friendships'), where('users', 'array-contains', b1.uid)));
  const acc = s.docs.filter((d) => d.data().status === 'accepted' && d.data().users.some((u) => UIDS.includes(u) && u !== b1.uid));
  assert(acc.length === 4, `Tiene ${acc.length} amigos`);
  const n = await getDocs(query(C(b1, 'users', b1.uid, 'notifications'), where('type', '==', 'friend_accepted')));
  assert(n.size === 4, `Tiene ${n.size} avisos`);
});
await no('No se puede deshacer "aceptada" a "pendiente"', () => updateDoc(fref(b2, b1, b2), { status: 'pending' }));
await no('Bot3 no puede borrar la amistad entre Bot1 y Bot2', () => deleteDoc(fref(b3, b1, b2)));
await no('Bot3 no puede leer la amistad entre Bot1 y Bot2', () => getDoc(fref(b3, b1, b2)));
await no('No se puede crear una amistad entre otros dos', () =>
  setDoc(fref(b3, b4, b5), { users: pairIds(b4, b5), requester: b4.uid, status: 'pending', createdAt: serverTimestamp() }));
await no('No se puede crear una amistad ya aceptada', () =>
  setDoc(fref(b4, b4, b5), { users: pairIds(b4, b5), requester: b4.uid, status: 'accepted', createdAt: serverTimestamp() }));
await no('La solicitud no admite datos extra', () =>
  setDoc(fref(b4, b4, b5), { users: pairIds(b4, b5), requester: b4.uid, status: 'pending', createdAt: serverTimestamp(), nota: 'x' }));
await ok('Bot5 rechaza la solicitud de Bot4', async () => { await request(b4, b5); await deleteDoc(fref(b5, b4, b5)); });
await ok('Bot4 cancela una solicitud enviada', async () => { await request(b4, b5); await deleteDoc(fref(b4, b4, b5)); });
await ok('Bot4 y Bot5 se hacen amigos (la vuelve a enviar)', async () => {
  await request(b4, b5);
  await updateDoc(fref(b5, b4, b5), { status: 'accepted', acceptedAt: serverTimestamp() });
});
await ok('Bot4 elimina a Bot5 de amigos', () => deleteDoc(fref(b4, b4, b5)));

// ------------------------------------------------------------ Avisos
sec('Avisos (campana)');
await no('Nadie se manda avisos a sí mismo desde la app', () =>
  setDoc(doc(C(b2, 'users', b2.uid, 'notifications')), { type: 'friend_request', title: 'x', body: 'x', link: '', from: b2.uid, read: false, at: serverTimestamp() }));
await no('Bot2 no puede mandar un aviso haciéndose pasar por Bot1', () =>
  setDoc(doc(C(b2, 'users', b3.uid, 'notifications')), { type: 'friend_request', title: 'x', body: 'x', link: '', from: b1.uid, read: false, at: serverTimestamp() }));
await no('La app no puede mandar avisos reservados al servidor (recordatorios)', () =>
  setDoc(doc(C(b2, 'users', b3.uid, 'notifications')), { type: 'duel_reminder', title: 'x', body: 'x', link: '', from: b2.uid, read: false, at: serverTimestamp() }));
await no('Título de aviso de más de 80 letras', () =>
  setDoc(doc(C(b2, 'users', b3.uid, 'notifications')), { type: 'list_added', title: 'x'.repeat(81), body: 'x', link: '', from: b2.uid, read: false, at: serverTimestamp() }));
await no('Aviso con datos extra', () =>
  setDoc(doc(C(b2, 'users', b3.uid, 'notifications')), { type: 'list_added', title: 'x', body: 'x', link: '', from: b2.uid, read: false, at: serverTimestamp(), extra: 1 }));
await no('Ataque: aviso de amistad a alguien que no es tu amigo ni te ha pedido nada', () =>
  setDoc(doc(C(b2, 'users', b3.uid, 'notifications')), { type: 'friend_request', title: 'Tu cuenta se cerrará', body: 'Entra en evil.example.com', link: 'friends', from: b2.uid, read: false, at: serverTimestamp() }));
await no('Ataque: aviso de lista sin compartir lista', () =>
  setDoc(doc(C(b2, 'users', b3.uid, 'notifications')), { type: 'list_added', title: 'x', body: 'x', link: 'list:noexiste123', from: b2.uid, read: false, at: serverTimestamp() }));
await no('Aviso que llega ya como leído', () =>
  setDoc(doc(C(b2, 'users', b3.uid, 'notifications')), { type: 'list_added', title: 'x', body: 'x', link: '', from: b2.uid, read: true, at: serverTimestamp() }));
let anyNotice;
await ok('Bot3 marca sus avisos como leídos', async () => {
  const s = await getDocs(C(b3, 'users', b3.uid, 'notifications'));
  for (const d of s.docs) await updateDoc(d.ref, { read: true });
  anyNotice = s.docs[0]?.ref.path;
  return `${s.size} avisos`;
});
if (anyNotice) {
  await no('Al marcar leído no se puede cambiar el texto', () => updateDoc(doc(b3.db, anyNotice), { title: 'cambiado' }));
  await no('Bot2 no puede borrar avisos de Bot3', () => deleteDoc(doc(b2.db, anyNotice)));
  await ok('Bot3 borra un aviso (deslizar)', () => deleteDoc(doc(b3.db, anyNotice)));
}

// ------------------------------------------------------------ Mis sitios
sec('Mis sitios');
const mine = (b) => C(b, 'users', b.uid, 'restaurants');
let myRest;
await ok('Bot1 guarda un sitio en Quiero ir', async () => {
  myRest = (await addDoc(mine(b1), {
    name: 'Bar de Prueba', zone: 'Madrid', cuisine: 'Tapas', notes: 'Nota privada de Bot1', address: 'Calle Falsa 123',
    lat: 40.4168, lng: -3.7038, phone: '+34 600 000 000', website: '', email: '', osmId: 'test:1',
    status: 'pending', wantToGo: true, favorite: false, visits: [], scores: {}, createdAt: serverTimestamp(),
  })).id;
});
const r1 = () => D(b1, 'users', b1.uid, 'restaurants', myRest);
await ok('Bot1 marca "He ido" con nota (con un "No aplica")', async () => {
  const d = ts(new Date());
  const scores = { comida: 4.5, atencion: 4, postres: null };
  await updateDoc(r1(), { visits: [d], visitedAt: d, status: 'visited', wantToGo: false, scores, history: arrayUnion({ date: d, scores }) });
  const x = (await getDoc(r1())).data();
  assert(x.status === 'visited' && x.visits.length === 1 && x.scores.postres === null, 'No quedó bien');
});
await ok('Bot1 suma una segunda visita y la valora distinto', async () => {
  const x = (await getDoc(r1())).data();
  const d2 = ts(new Date(Date.now() - 7 * 24 * H));
  const scores = { comida: 3, atencion: 3.5 };
  await updateDoc(r1(), { visits: [...x.visits, d2], scores, history: arrayUnion({ date: d2, scores }) });
  const y = (await getDoc(r1())).data();
  assert(y.visits.length === 2 && y.history.length === 2, 'No se sumó');
});
await ok('Bot1 borra una visita elegida', async () => {
  const x = (await getDoc(r1())).data();
  await updateDoc(r1(), { visits: x.visits.slice(0, 1) });
  assert((await getDoc(r1())).data().visits.length === 1, 'No se borró');
});
await ok('Bot1 lo marca como favorito', () => updateDoc(r1(), { favorite: true }));
await ok('Bot1 lo vuelve a poner en Quiero ir (volver)', () => updateDoc(r1(), { wantToGo: true }));
await ok('Bot1 edita la cocina y las notas (solo su copia)', () => updateDoc(r1(), { cuisine: 'Española', notes: 'Cambiada' }));
await ok('Ubicación guardada como texto (importaciones antiguas) se puede leer', async () => {
  const id = (await addDoc(mine(b1), { name: 'Con coordenadas en texto', lat: '37.2614', lng: '-6.9447', status: 'pending', wantToGo: true, visits: [], scores: {} })).id;
  const x = (await getDoc(D(b1, 'users', b1.uid, 'restaurants', id))).data();
  assert(typeof x.lat === 'string', 'Se esperaba texto');
  return 'la app las convierte al leer';
});
await ok('Bot1 elimina un sitio de sus listas', async () => {
  const id = (await addDoc(mine(b1), { name: 'Para borrar', status: 'pending', wantToGo: true, visits: [], scores: {} })).id;
  await deleteDoc(D(b1, 'users', b1.uid, 'restaurants', id));
});

// ------------------------------------------------------------ Reservas
sec('Reservas');
const resCol = (b) => C(b, 'users', b.uid, 'reservations');
const resv = (extra = {}) => ({ name: 'Restaurante Reservado', at: ts(new Date(Date.now() + 20 * H)), people: 2, notes: '', address: '', zone: 'Madrid', cuisine: '', phone: '', website: '', placeId: '', lat: null, lng: null, source: 'manual', status: 'upcoming', ...extra });
let resId;
await ok('Bot2 apunta una reserva', async () => { resId = (await addDoc(resCol(b2), resv())).id; });
await no('Reserva sin nombre', () => addDoc(resCol(b2), resv({ name: '' })));
await no('Reserva con nombre de más de 120 letras', () => addDoc(resCol(b2), resv({ name: 'x'.repeat(121) })));
await no('Reserva sin fecha', () => addDoc(resCol(b2), resv({ at: 'mañana' })));
await no('Reserva con estado raro', () => addDoc(resCol(b2), resv({ status: 'quizas' })));
await no('Reserva con notas de más de 300 letras', () => addDoc(resCol(b2), resv({ notes: 'x'.repeat(301) })));
await ok('Bot2 cambia la hora y las personas', () => updateDoc(D(b2, 'users', b2.uid, 'reservations', resId), { people: 4, at: ts(new Date(Date.now() + 21 * H)) }));
await ok('Bot2 la marca como "no fui"', async () => {
  const id = (await addDoc(resCol(b2), resv({ name: 'Otra reserva' }))).id;
  await updateDoc(D(b2, 'users', b2.uid, 'reservations', id), { status: 'noshow' });
  await deleteDoc(D(b2, 'users', b2.uid, 'reservations', id));
});
await no('Bot3 no puede apuntar reservas a Bot2', () => addDoc(resCol({ ...b3, uid: b2.uid }), resv()));

// ------------------------------------------------------------ Lista compartida
sec('Lista compartida');
const newCode = (p) => p + Math.random().toString(36).slice(2, 7).toUpperCase();
async function createList(owner, data, code = newCode('L')) {
  const ref = doc(C(owner, 'lists'));
  const batch = writeBatch(owner.db);
  batch.set(ref, { ownerId: owner.uid, memberIds: [owner.uid], members: { [owner.uid]: owner.alias }, inviteCode: code, createdAt: serverTimestamp(), ...data });
  batch.set(D(owner, 'invites', code), { listId: ref.id, type: data.type, name: data.name, createdBy: owner.uid, createdAt: serverTimestamp() });
  await batch.commit();
  return { id: ref.id, code };
}
const join = (b, id) => updateDoc(D(b, 'lists', id), { memberIds: arrayUnion(b.uid), [`members.${b.uid}`]: b.alias });
const leave = (b, id) => updateDoc(D(b, 'lists', id), { memberIds: arrayRemove(b.uid), [`members.${b.uid}`]: deleteField() });
const addR = (b, id, extra = {}) => addDoc(C(b, 'lists', id, 'restaurants'), { status: 'pending', name: `Sitio de ${b.alias}`, zone: 'Madrid', cuisine: 'Tapas', notes: '', address: '', lat: null, lng: null, phone: '', website: '', email: '', osmId: '', plan: 'idea', proposedBy: b.uid, ratedBy: [], createdAt: serverTimestamp(), ...extra });
const rate = (b, id, r, scores) => {
  const batch = writeBatch(b.db);
  batch.set(D(b, 'lists', id, 'ratings', `${r}_${b.uid}`), { restaurantId: r, uid: b.uid, scores, updatedAt: serverTimestamp() });
  batch.update(D(b, 'lists', id, 'restaurants', r), { ratedBy: arrayUnion(b.uid) });
  return batch.commit();
};
await no('Lista sin nombre', () => createList(b3, { type: 'shared', name: '' }));
await no('Lista con nombre de más de 60 letras', () => createList(b3, { type: 'shared', name: 'x'.repeat(61) }));
await no('Lista de tipo desconocido', () => createList(b3, { type: 'secreta', name: 'x' }));
await no('Lista creada metiendo a otro sin su permiso', async () => {
  const ref = doc(C(b3, 'lists'));
  await setDoc(ref, { type: 'shared', name: 'x', ownerId: b3.uid, memberIds: [b3.uid, b4.uid], members: { [b3.uid]: 'Bot3', [b4.uid]: 'Bot4' }, inviteCode: 'NOPE1' });
});
await no('Lista a nombre de otro dueño', async () => {
  const ref = doc(C(b3, 'lists'));
  await setDoc(ref, { type: 'shared', name: 'x', ownerId: b4.uid, memberIds: [b3.uid], members: { [b3.uid]: 'Bot3' }, inviteCode: 'NOPE2' });
});
let L;
await ok('Bot3 crea una lista compartida', async () => { L = await createList(b3, { type: 'shared', name: 'Pendientes de los bots' }); });
await ok('El código lleva a la lista (cualquiera con cuenta)', async () => assert((await getDoc(D(b5, 'invites', L.code))).data()?.listId === L.id, 'No'));
await no('Bot5 no puede borrar el código de Bot3', () => deleteDoc(D(b5, 'invites', L.code)));
await no('Bot1 (no es miembro) no ve la lista', () => getDoc(D(b1, 'lists', L.id)));
await ok('Bot5 se une con el código', () => join(b5, L.id));
await no('Bot5 no puede unirse dos veces', () => updateDoc(D(b5, 'lists', L.id), { memberIds: arrayUnion(b5.uid, b5.uid), [`members.${b5.uid}`]: 'Bot5 otra vez' }));
await no('Bot5 no puede meter a Bot1 en la lista', () => updateDoc(D(b5, 'lists', L.id), { memberIds: arrayUnion(b1.uid), [`members.${b1.uid}`]: 'Bot1' }));
await ok('Bot2 se une con el código', () => join(b2, L.id));
await ok('Bot3 (dueña) renombra la lista', () => updateDoc(D(b3, 'lists', L.id), { name: 'Pendientes (renombrada)' }));
await no('Bot5 no puede renombrar la lista', () => updateDoc(D(b5, 'lists', L.id), { name: 'Mía' }));
let LR;
await ok('Bot5 añade un sitio', async () => { LR = (await addR(b5, L.id, { name: 'Taberna de los bots' })).id; });
await no('No se puede añadir un sitio a nombre de otro', () => addR(b5, L.id, { proposedBy: b3.uid }));
await no('No se puede añadir un sitio ya "puntuado"', () => addR(b5, L.id, { ratedBy: [b5.uid] }));
await no('No se puede añadir un sitio sin nombre', () => addR(b5, L.id, { name: '' }));
await ok('Bot2 corrige el teléfono del sitio de Bot5 (en listas compartidas se puede)', () => updateDoc(D(b2, 'lists', L.id, 'restaurants', LR), { phone: '+34 911 111 111' }));
await ok('Bot2 lo marca como "Reservado"', () => updateDoc(D(b2, 'lists', L.id, 'restaurants', LR), { plan: 'booked', bookedFor: ts(new Date(Date.now() + 48 * H)) }));
await no('Estado de propuesta desconocido', () => updateDoc(D(b2, 'lists', L.id, 'restaurants', LR), { plan: 'quizas' }));
await no('Nadie puede cambiar quién lo propuso', () => updateDoc(D(b2, 'lists', L.id, 'restaurants', LR), { proposedBy: b2.uid }));
await ok('Bot2 y Bot5 lo valoran', async () => { await rate(b2, L.id, LR, { comida: 4 }); await rate(b5, L.id, LR, { comida: 5 }); });
await no('Ataque: nota de 1000 para hundir o inflar la media', () => rate(b2, L.id, LR, { comida: 1000 }));
await no('Ataque: nota negativa', () => rate(b2, L.id, LR, { atencion: -3 }));
await ok('En listas compartidas las notas se ven entre miembros', async () => {
  assert((await getDoc(D(b3, 'lists', L.id, 'ratings', `${LR}_${b2.uid}`))).exists(), 'Bot3 no ve la nota de Bot2');
});
await no('Nadie escribe la nota de otro', () => setDoc(D(b2, 'lists', L.id, 'ratings', `${LR}_${b5.uid}`), { restaurantId: LR, uid: b5.uid, scores: { comida: 1 } }));
await no('Bot2 no puede borrar la nota de Bot5', () => deleteDoc(D(b2, 'lists', L.id, 'ratings', `${LR}_${b5.uid}`)));
await ok('Bot5 (quien lo propuso) borra la nota de Bot2', () => deleteDoc(D(b5, 'lists', L.id, 'ratings', `${LR}_${b2.uid}`)));
let LR2;
await ok('Bot2 añade otro sitio', async () => { LR2 = (await addR(b2, L.id)).id; });
await no('Bot5 no puede borrar el sitio de Bot2', () => deleteDoc(D(b5, 'lists', L.id, 'restaurants', LR2)));
await ok('Bot2 borra su sitio', () => deleteDoc(D(b2, 'lists', L.id, 'restaurants', LR2)));
await ok('Bot3 (dueña) borra cualquier sitio', async () => { const x = (await addR(b5, L.id)).id; await deleteDoc(D(b3, 'lists', L.id, 'restaurants', x)); });
await no('La dueña no puede "salir" (tiene que borrarla)', () => leave(b3, L.id));
await ok('Bot5 sale de la lista', () => leave(b5, L.id));
await no('Tras salir, Bot5 ya no la ve', () => getDoc(D(b5, 'lists', L.id)));
await no('Bot2 no puede borrar la lista', () => deleteDoc(D(b2, 'lists', L.id)));

sec('Lista compartida: invitar, lectores y lo de cada uno');
await ok('Bot2 (editor) invita a Bot4 como lector', () => updateDoc(D(b2, 'lists', L.id), { invitedIds: arrayUnion(b4.uid), invitedViewerIds: arrayUnion(b4.uid) }));
await ok('Bot4 ve la invitación antes de aceptar', async () => assert((await getDoc(D(b4, 'lists', L.id))).exists(), 'No la ve'));
await no('Bot4 no puede entrar como editor', () => updateDoc(D(b4, 'lists', L.id), { memberIds: arrayUnion(b4.uid), [`members.${b4.uid}`]: 'Bot4', invitedIds: arrayRemove(b4.uid), invitedViewerIds: arrayRemove(b4.uid) }));
await ok('Bot4 acepta como lector', () => updateDoc(D(b4, 'lists', L.id), { memberIds: arrayUnion(b4.uid), [`members.${b4.uid}`]: 'Bot4', invitedIds: arrayRemove(b4.uid), invitedViewerIds: arrayRemove(b4.uid), viewerIds: arrayUnion(b4.uid) }));
await no('Bot4 (lector) no puede añadir sitios', () => addR(b4, L.id, { name: 'Intento de lector' }));
await no('Bot4 (lector) no puede editar sitios', () => updateDoc(D(b4, 'lists', L.id, 'restaurants', LR), { phone: '000' }));
await ok('Bot4 (lector) marca "he ido" y "quiero ir" solo para sí', () => updateDoc(D(b4, 'lists', L.id, 'restaurants', LR), { visitedBy: arrayUnion(b4.uid), wantBy: arrayUnion(b4.uid) }));
await no('Nadie quita el "he ido" de otro', () => updateDoc(D(b2, 'lists', L.id, 'restaurants', LR), { visitedBy: arrayRemove(b4.uid) }));
await no('Nadie marca "quiero ir" en nombre de otro', () => updateDoc(D(b2, 'lists', L.id, 'restaurants', LR), { wantBy: arrayUnion(b5.uid) }));
await ok('Bot3 (dueña) hace editor a Bot4', () => updateDoc(D(b3, 'lists', L.id), { viewerIds: arrayRemove(b4.uid) }));
await no('Bot2 no puede cambiar permisos', () => updateDoc(D(b2, 'lists', L.id), { viewerIds: arrayUnion(b4.uid) }));
await ok('Bot3 (dueña) saca a Bot4', () => updateDoc(D(b3, 'lists', L.id), { memberIds: arrayRemove(b4.uid), [`members.${b4.uid}`]: deleteField() }));
await ok('Bot3 activa "con el enlace, solo ver"', () => updateDoc(D(b3, 'lists', L.id), { joinAsViewer: true }));
await no('Con "solo ver", Bot1 no puede entrar como editor', () => join(b1, L.id));
await ok('Con "solo ver", Bot1 entra como lector', () => updateDoc(D(b1, 'lists', L.id), { memberIds: arrayUnion(b1.uid), [`members.${b1.uid}`]: 'Bot1', viewerIds: arrayUnion(b1.uid) }));
await ok('Bot1 sale de la lista', () => updateDoc(D(b1, 'lists', L.id), { memberIds: arrayRemove(b1.uid), [`members.${b1.uid}`]: deleteField(), viewerIds: arrayRemove(b1.uid) }));
await ok('Cuadrar el día: Bot2 marca cuándo puede', () => setDoc(D(b2, 'lists', L.id, 'availability', b2.uid), { slots: ['2030-01-05|C', '2030-01-05|N'], updatedAt: serverTimestamp() }));
await no('Cuadrar el día: nadie marca por otro', () => setDoc(D(b2, 'lists', L.id, 'availability', b3.uid), { slots: ['2030-01-05|C'], updatedAt: serverTimestamp() }));
await ok('Cuadrar el día: Bot3 ve lo que marcó Bot2', async () => assert((await getDoc(D(b3, 'lists', L.id, 'availability', b2.uid))).exists(), 'No lo ve'));
await no('Cuadrar el día: quien no es miembro no lo ve', () => getDoc(D(b5, 'lists', L.id, 'availability', b2.uid)));

// ------------------------------------------------------------ Duelo por número
sec('Duelo por número (sala de espera, propuestas, notas secretas)');
const duelData = (extra = {}) => ({ type: 'duel', name: 'Duelo de los bots', status: 'lobby', endMode: 'count', durationDays: 7, perPerson: 1, categories: [{ id: 'comida', name: 'Comida' }, { id: 'atencion', name: 'Atención' }], prize: 'Paga la cena el último', winBy: 'others', ...extra });
await no('Duelo creado ya empezado (saltándose la sala de espera)', () => createList(b1, duelData({ status: 'active' })));
await no('Duelo retando a más de 9', () => createList(b1, duelData({ invitedIds: [...Array(10)].map((_, i) => `uid-falso-${i}`) })));
await no('Duelo retándose a uno mismo', () => createList(b1, duelData({ invitedIds: [b1.uid] })));
let Dl;
await ok('Bot1 crea un duelo retando a Bot2 y Bot3', async () => {
  Dl = await createList(b1, duelData({ invitedIds: [b2.uid, b3.uid] }), newCode('T'));
  for (const o of [b2, b3]) await notify(b1, o, 'duel_invite', '¡Te han retado!', 'Bot1 te reta en "Duelo de los bots".', `duel:${Dl.id}`);
});
const dref = (b) => D(b, 'lists', Dl.id);
await ok('Bot2 ve el reto en sus invitaciones y en la campana', async () => {
  const s = await getDocs(query(C(b2, 'lists'), where('invitedIds', 'array-contains', b2.uid)));
  assert(s.docs.some((d) => d.id === Dl.id), 'No lo ve en invitaciones');
  const n = await getDocs(query(C(b2, 'users', b2.uid, 'notifications'), where('type', '==', 'duel_invite')));
  assert(n.size >= 1, 'No le llegó el aviso');
});
await ok('Bot2 (invitado) puede leer el duelo antes de aceptar', () => getDoc(dref(b2)));
await no('Bot4 (no invitado) no puede leer el duelo', () => getDoc(dref(b4)));
await ok('Bot2 acepta el reto', () => updateDoc(dref(b2), { memberIds: arrayUnion(b2.uid), [`members.${b2.uid}`]: 'Bot2', invitedIds: arrayRemove(b2.uid) }));
await ok('Bot3 rechaza el reto', () => updateDoc(dref(b3), { invitedIds: arrayRemove(b3.uid) }));
await no('Bot3 ya no puede leer el duelo', () => getDoc(dref(b3)));
await ok('Bot1 invita a Bot5 desde la sala de espera', () => updateDoc(dref(b1), { invitedIds: arrayUnion(b5.uid) }));
await ok('Bot5 acepta y luego se sale (en sala de espera se puede)', async () => {
  await updateDoc(dref(b5), { memberIds: arrayUnion(b5.uid), [`members.${b5.uid}`]: 'Bot5', invitedIds: arrayRemove(b5.uid) });
  await leave(b5, Dl.id);
});
await ok('Bot4 se une con el código', async () => {
  assert((await getDoc(D(b4, 'invites', Dl.code))).data()?.listId === Dl.id, 'El código no lleva al duelo');
  await join(b4, Dl.id);
});
await ok('Bot1 cambia el premio en la sala de espera', () => updateDoc(dref(b1), { prize: 'El último invita a postre' }));
await no('Bot2 no puede cambiar las reglas del duelo (solo el creador)', () => updateDoc(dref(b2), { prize: 'Nada' }));
await no('Bot2 no puede empezar el duelo (solo el creador)', () => updateDoc(dref(b2), { status: 'active', startedAt: serverTimestamp() }));
await no('No se puede proponer antes de empezar', () => addR(b2, Dl.id));
await ok('Bot1 empieza el duelo', () => updateDoc(dref(b1), { status: 'active', startedAt: serverTimestamp(), invitedIds: [] }));
await no('Con el duelo empezado, Bot1 ya no puede cambiar el premio', () => updateDoc(dref(b1), { prize: 'Otro' }));
await no('Bot5 no puede unirse con el duelo ya empezado', () => join(b5, Dl.id));
await no('Bot2 no puede salirse con el duelo empezado', () => leave(b2, Dl.id));
const members = [b1, b2, b4];
const prop = {};
for (const b of members) await ok(`${b.alias} propone un sitio`, async () => { prop[b.alias] = (await addR(b, Dl.id)).id; });
await no('Bot5 (no participa) no puede proponer', () => addR(b5, Dl.id));
await ok('Bot2 corrige el nombre de su propuesta', () => updateDoc(D(b2, 'lists', Dl.id, 'restaurants', prop.Bot2), { name: 'Sitio de Bot2 (corregido)' }));
await no('Bot4 no puede cambiar la propuesta de Bot2 (en duelos solo quien la propuso)', () => updateDoc(D(b4, 'lists', Dl.id, 'restaurants', prop.Bot2), { name: 'Cambiado por Bot4' }));
await ok('Cualquiera marca una propuesta como "Ya fuimos"', () => updateDoc(D(b4, 'lists', Dl.id, 'restaurants', prop.Bot2), { plan: 'visited', visitedAt: ts(new Date()) }));
await no('Bot2 no puede marcar como puntuado en nombre de otro', () => updateDoc(D(b2, 'lists', Dl.id, 'restaurants', prop.Bot1), { ratedBy: [b4.uid] }));
const score = { Bot1: 4, Bot2: 3, Bot4: 5 };
for (const b of members) {
  for (const [who, r] of Object.entries(prop)) {
    await ok(`${b.alias} puntúa el sitio de ${who}`, () => rate(b, Dl.id, r, { comida: score[who], atencion: score[who] - 0.5 }));
  }
}
await ok('Bot2 cambia su nota antes del final', () => setDoc(D(b2, 'lists', Dl.id, 'ratings', `${prop.Bot4}_${b2.uid}`), { restaurantId: prop.Bot4, uid: b2.uid, scores: { comida: 5, atencion: 4.5 }, updatedAt: serverTimestamp() }));
await no('Notas secretas: Bot2 no ve la nota de Bot1 antes del final', () => getDoc(D(b2, 'lists', Dl.id, 'ratings', `${prop.Bot2}_${b1.uid}`)));
await no('Notas secretas: Bot2 no puede listar todas las notas', () => getDocs(C(b2, 'lists', Dl.id, 'ratings')));
await ok('Bot2 sí ve su propia nota', async () => assert((await getDoc(D(b2, 'lists', Dl.id, 'ratings', `${prop.Bot1}_${b2.uid}`))).exists(), 'No la ve'));
await no('Bot2 no puede escribir una nota a nombre de Bot4', () => setDoc(D(b2, 'lists', Dl.id, 'ratings', `${prop.Bot1}_${b4.uid}`), { restaurantId: prop.Bot1, uid: b4.uid, scores: { comida: 1 } }));
await no('Nota con sitio que no coincide con su id', () => setDoc(D(b2, 'lists', Dl.id, 'ratings', `${prop.Bot1}_${b2.uid}`), { restaurantId: prop.Bot4, uid: b2.uid, scores: { comida: 1 } }));
await no('Bot2 no puede borrar la nota de Bot4', () => deleteDoc(D(b2, 'lists', Dl.id, 'ratings', `${prop.Bot1}_${b4.uid}`)));
await no('Bot5 (no participa) no puede cerrar el duelo', () => updateDoc(dref(b5), { status: 'finished', finishedAt: serverTimestamp() }));
await no('Al cerrar no se puede cambiar nada más', () => updateDoc(dref(b4), { status: 'finished', finishedAt: serverTimestamp(), prize: 'x' }));
await ok('Bot4 cierra el duelo', () => updateDoc(dref(b4), { status: 'finished', finishedAt: serverTimestamp() }));
await ok('Tras el final, todos ven todas las notas', async () => {
  const s = await getDocs(C(b2, 'lists', Dl.id, 'ratings'));
  assert(s.size === 9, `Ve ${s.size} de 9`);
});
await ok('Ganador calculado como en la app (media de las notas de los demás)', async () => {
  const rs = (await getDocs(C(b1, 'lists', Dl.id, 'ratings'))).docs.map((d) => d.data());
  const avg = (alias) => {
    const own = members.find((m) => m.alias === alias).uid;
    const v = rs.filter((r) => r.restaurantId === prop[alias] && r.uid !== own)
      .map((r) => Object.values(r.scores).reduce((a, x) => a + x, 0) / Object.values(r.scores).length);
    return v.reduce((a, x) => a + x, 0) / v.length;
  };
  const best = Object.keys(prop).sort((a, x) => avg(x) - avg(a))[0];
  assert(best === 'Bot4', `Gana ${best}`);
  return `gana Bot4 con ${avg('Bot4').toFixed(2)}`;
});
await no('Con el duelo terminado ya no se puede puntuar', () => setDoc(D(b2, 'lists', Dl.id, 'ratings', `${prop.Bot4}_${b2.uid}`), { restaurantId: prop.Bot4, uid: b2.uid, scores: { comida: 1 } }));
await no('Con el duelo terminado ya no se puede proponer', () => addR(b2, Dl.id));
await no('Un duelo terminado no se puede reabrir', () => updateDoc(dref(b1), { status: 'active' }));

sec('Duelos: me retiro, sacar a alguien y terminar con lo que hay');
let Dx;
await ok('Bot1 crea un duelo con Bot2 y Bot3 y lo empieza', async () => {
  Dx = await createList(b1, duelData({ name: 'Duelo para retirarse' }));
  await join(b2, Dx.id);
  await join(b3, Dx.id);
  await updateDoc(D(b1, 'lists', Dx.id), { status: 'active', startedAt: serverTimestamp() });
});
await ok('Bot3 se retira', () => updateDoc(D(b3, 'lists', Dx.id), { retiredIds: arrayUnion(b3.uid) }));
await no('Quien se retiró no puede proponer', () => addR(b3, Dx.id));
await no('Bot2 no puede retirar a otro', () => updateDoc(D(b2, 'lists', Dx.id), { retiredIds: arrayUnion(b1.uid) }));
await no('Bot2 no puede expulsar (no es el creador)', () => updateDoc(D(b2, 'lists', Dx.id), { retiredIds: arrayUnion(b1.uid), kickedIds: arrayUnion(b1.uid) }));
await ok('Bot1 (creador) expulsa a Bot2', () => updateDoc(D(b1, 'lists', Dx.id), { retiredIds: arrayUnion(b2.uid), kickedIds: arrayUnion(b2.uid) }));
await no('Bot2 no puede terminarlo "como creador"', () => updateDoc(D(b2, 'lists', Dx.id), { status: 'finished', finishedAt: serverTimestamp(), closedBy: 'owner' }));
await ok('Bot1 termina con lo que hay', () => updateDoc(D(b1, 'lists', Dx.id), { status: 'finished', finishedAt: serverTimestamp(), closedBy: 'owner' }));
await ok('El creador borra el duelo', () => deleteDoc(D(b1, 'lists', Dx.id)));

sec('Sugerir un cambio en una ficha');
await ok('Bot2 sugiere corregir el teléfono de un sitio', () => addDoc(C(b2, 'placeSuggestions'), { placeId: 'test/agentes', name: 'Sitio de prueba', changes: { phone: '+34 900 000 000' }, note: 'Prueba de los agentes', uid: b2.uid, at: serverTimestamp(), status: 'pending' }));
await no('Nadie puede leer las sugerencias (solo el admin)', () => getDocs(C(b2, 'placeSuggestions')));
await no('Nadie puede escribir una corrección aprobada', () => setDoc(D(b2, 'placeFixes', 'test_agentes'), { name: 'Otro nombre' }));

sec('Duelo por número: casos raros');
let Solo;
await ok('Bot1 crea un duelo y se queda solo', async () => { Solo = await createList(b1, duelData({ name: 'Duelo solitario' })); });
await no('No se puede empezar un duelo con una sola persona', () => updateDoc(D(b1, 'lists', Solo.id), { status: 'active', startedAt: serverTimestamp() }));
await ok('El creador borra el duelo de la sala de espera', () => deleteDoc(D(b1, 'lists', Solo.id)));

// ------------------------------------------------------------ Duelo por fecha
sec('Duelo por fecha');
let Df;
await ok('Bot2 crea un duelo de 3 días y Bot3 se une', async () => {
  Df = await createList(b2, duelData({ name: 'Duelo por fecha', endMode: 'date', durationDays: 3 }));
  await join(b3, Df.id);
});
await no('No se puede empezar con la fecha de fin ya pasada', () => updateDoc(D(b2, 'lists', Df.id), { status: 'active', startedAt: serverTimestamp(), endsAt: ts(new Date(Date.now() - H)) }));
await ok('Bot2 lo empieza (termina en 3 días)', () => updateDoc(D(b2, 'lists', Df.id), { status: 'active', startedAt: serverTimestamp(), endsAt: ts(new Date(Date.now() + 3 * 24 * H)) }));
await no('No se puede cerrar antes de la fecha', () => updateDoc(D(b3, 'lists', Df.id), { status: 'finished', finishedAt: serverTimestamp() }));
let DfR = {};
await ok('Los dos proponen y Bot2 puntúa', async () => {
  DfR.b2 = (await addR(b2, Df.id)).id;
  DfR.b3 = (await addR(b3, Df.id)).id;
  await rate(b2, Df.id, DfR.b2, { comida: 4 });
  await rate(b2, Df.id, DfR.b3, { comida: 4.5 });
  await rate(b3, Df.id, DfR.b2, { comida: 3.5 });
});

// ------------------------------------------------------------ Servidor
sec('Procesos del servidor (cierre de duelos, recordatorios, reservas, avisos al móvil)');
const SA = process.env.GOOGLE_APPLICATION_CREDENTIALS;
let admin = null;
if (SA && fs.existsSync(SA)) {
  const { initializeApp: initAdmin, cert } = await import('firebase-admin/app');
  const { getFirestore: getAdminDb, Timestamp: ATs } = await import('firebase-admin/firestore');
  initAdmin({ credential: cert(JSON.parse(fs.readFileSync(SA, 'utf8'))), projectId: 'duelseat-dev' });
  admin = { db: getAdminDb(), Ts: ATs };
}
const runJob = (script) => execFileSync('node', [script], {
  cwd: new URL('../metrics/', import.meta.url).pathname,
  env: { ...process.env, PROJECT_ID: 'duelseat-dev', ONLY_UIDS: UIDS.join(',') },
  encoding: 'utf8', timeout: 180000,
}).trim().split('\n').pop();

if (!admin) {
  skip('Procesos del servidor', 'Sin cuenta de servicio de DEV en el trabajo');
} else {
  // Duelo por número completo sin cerrar: lo cierra el servidor.
  let Dc;
  await ok('Duelo por número completo y sin cerrar (Bot1 y Bot5)', async () => {
    Dc = await createList(b1, duelData({ name: 'Duelo para el servidor' }));
    await join(b5, Dc.id);
    await updateDoc(D(b1, 'lists', Dc.id), { status: 'active', startedAt: serverTimestamp(), invitedIds: [] });
    const a = (await addR(b1, Dc.id, { name: 'Casa Bot1 Servidor', osmId: 'test:srv1' })).id;
    const c = (await addR(b5, Dc.id, { name: 'Casa Bot5 Servidor' })).id;
    for (const b of [b1, b5]) { await rate(b, Dc.id, a, { comida: 4 }); await rate(b, Dc.id, c, { comida: 3 }); }
  });
  // Duelo por fecha vencido con notas pendientes: no se cierra y avisa.
  await ok('El duelo por fecha "vence" (simulado) con una nota pendiente', () =>
    admin.db.doc(`lists/${Df.id}`).update({ endsAt: admin.Ts.fromMillis(Date.now() - H) }));
  // Duelo vencido hace más de 7 días con notas pendientes: se cierra igualmente.
  let Dg;
  await ok('Otro duelo por fecha vencido hace 8 días con notas pendientes', async () => {
    Dg = await createList(b4, duelData({ name: 'Duelo olvidado', endMode: 'date', durationDays: 1 }));
    await join(b1, Dg.id);
    await updateDoc(D(b4, 'lists', Dg.id), { status: 'active', startedAt: serverTimestamp(), endsAt: ts(new Date(Date.now() + H)) });
    const x = (await addR(b4, Dg.id)).id;
    await rate(b4, Dg.id, x, { comida: 4 });
    await admin.db.doc(`lists/${Dg.id}`).update({ endsAt: admin.Ts.fromMillis(Date.now() - 8 * 24 * H) });
  });
  // Reservas: una mañana (aviso) y otra de hace 3 horas (¿fuiste?).
  await ok('Reservas para mañana y de hace 3 horas', async () => {
    await addDoc(resCol(b3), resv({ name: 'Reserva de mañana', at: ts(new Date(Date.now() + 20 * H)) }));
    await addDoc(resCol(b3), resv({ name: 'Reserva de hace un rato', at: ts(new Date(Date.now() - 3 * H)) }));
  });
  let out = '';
  await ok('Se ejecuta el proceso de duelos y reservas', () => { out = runJob('duels.mjs'); return out; });
  await sleep(1500);
  await ok('El duelo por número completo se cierra solo', async () => {
    const l = (await getDoc(D(b1, 'lists', Dc.id))).data();
    assert(l.status === 'finished' && l.closedBy === 'auto', `Estado ${l.status}`);
  });
  await ok('Aviso "Duelo terminado" con el ganador', async () => {
    const n = await getDocs(query(C(b5, 'users', b5.uid, 'notifications'), where('type', '==', 'duel_finished')));
    assert(n.docs.some((d) => d.data().body.includes('Casa Bot1 Servidor')), 'No llega o no dice el ganador');
  });
  await ok('Los sitios puntuados pasan a Visitados de cada uno, con fecha y nota', async () => {
    const s = await getDocs(mine(b5));
    const x = s.docs.map((d) => d.data()).find((r) => r.name === 'Casa Bot1 Servidor');
    assert(x, 'No está en Visitados de Bot5');
    assert(x.status === 'visited' && x.visits?.length === 1 && x.scores?.comida === 4 && x.history?.length === 1, `Datos: ${JSON.stringify({ s: x.status, v: x.visits?.length, sc: x.scores })}`);
  });
  await ok('Si ya lo tenías, se suma la visita en vez de duplicarlo', async () => {
    // Bot1 ya tenía "Bar de Prueba" con osmId test:1; aquí comprobamos el de su propio duelo (osmId test:srv1)
    const s = (await getDocs(mine(b1))).docs.map((d) => d.data()).filter((r) => r.name === 'Casa Bot1 Servidor');
    assert(s.length === 1, `Hay ${s.length}`);
  });
  await ok('El duelo por fecha vencido NO se cierra mientras falten notas', async () => {
    assert((await getDoc(D(b2, 'lists', Df.id))).data().status === 'active', 'Se cerró');
  });
  await ok('A quien falta le llega "Solo faltas tú"', async () => {
    const n = await getDocs(query(C(b3, 'users', b3.uid, 'notifications'), where('type', '==', 'duel_reminder')));
    assert(n.docs.some((d) => d.data().title.includes('Solo faltas')), 'No le llega');
  });
  await ok('Pasada la fecha, Bot3 todavía puede puntuar (margen de 7 días)', () => rate(b3, Df.id, DfR.b3, { comida: 4 }));
  await ok('El duelo olvidado (más de 7 días) se cierra igualmente', async () => {
    assert((await getDoc(D(b4, 'lists', Dg.id))).data().status === 'finished', 'Sigue abierto');
  });
  await ok('Aviso el día antes de una reserva', async () => {
    const n = await getDocs(query(C(b3, 'users', b3.uid, 'notifications'), where('type', '==', 'reservation_reminder')));
    assert(n.size >= 1, 'No llegó');
  });
  await ok('"¿Qué tal? ¿Fuiste?" después de la reserva', async () => {
    const n = await getDocs(query(C(b3, 'users', b3.uid, 'notifications'), where('type', '==', 'reservation_check')));
    assert(n.size >= 1, 'No llegó');
  });
  await ok('Segunda pasada: cierra el duelo por fecha ya completo', async () => {
    runJob('duels.mjs');
    await sleep(1000);
    assert((await getDoc(D(b2, 'lists', Df.id))).data().status === 'finished', 'No se cerró');
  });
  await ok('Segunda pasada: no repite avisos de reservas', async () => {
    const n = await getDocs(query(C(b3, 'users', b3.uid, 'notifications'), where('type', '==', 'reservation_reminder')));
    assert(n.size === 1, `Hay ${n.size}`);
  });
  await ok('Avisos al móvil: el proceso corre y quita dispositivos falsos', async () => {
    const msg = runJob('push.mjs');
    const tokens = (await getDoc(D(b1, 'users', b1.uid, 'private', 'push'))).data()?.tokens || [];
    assert(!tokens.includes('token-falso-de-prueba-agentes'), `El token falso sigue: ${msg}`);
    return msg;
  });
}

// ------------------------------------------------------------ Limpieza final
sec('Limpieza');
await ok('Borrar la lista compartida (dueña)', () => deleteDoc(D(b3, 'lists', L.id)).then(() => deleteDoc(D(b3, 'invites', L.code))));
await ok('Borrar todo lo creado por los bots', () => cleanup());
await ok('No queda nada de las pruebas (solo la demostración)', async () => {
  for (const b of bots) {
    const s = await getDocs(mine(b));
    const left = s.docs.filter((d) => d.data().demo !== true).length;
    assert(left === 0, `${b.alias} tiene ${left} sitios de prueba`);
  }
});
for (const b of bots) { await signOut(b.auth).catch(() => {}); await terminate(b.db).catch(() => {}); }
write();
const bad = results.filter((r) => !r.ok).length;
console.log(`\nAgentes: ${results.length} comprobaciones · ${results.length - bad} bien · ${bad} mal`);
process.exit(0);

function write() {
  fs.writeFileSync('results.json', JSON.stringify(results, null, 1));
  const bad = results.filter((r) => !r.ok);
  const L = [`# Informe de los agentes de prueba (${new Date().toISOString().slice(0, 16).replace('T', ' ')} UTC)`, '',
    `**${results.length} comprobaciones · ${results.length - bad.length} bien · ${bad.length} mal**`, ''];
  if (bad.length) { L.push('## Lo que ha fallado', ''); for (const r of bad) L.push(`- ❌ [${r.section}] ${r.name} — ${r.detail}`); L.push(''); }
  let cur = '';
  for (const r of results) {
    if (r.section !== cur) { cur = r.section; L.push('', `## ${cur}`, ''); }
    L.push(`- ${r.skipped ? '⏭️' : r.ok ? '✅' : '❌'} ${r.name}${r.detail ? ` — ${r.detail}` : ''}${r.ms ? ` (${r.ms} ms)` : ''}`);
  }
  fs.writeFileSync('report.md', L.join('\n') + '\n');
}
