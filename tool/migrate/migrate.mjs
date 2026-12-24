// Mudanza de la app de PRUEBA (duelseat-dev) a la DEFINITIVA (duelseat-prod).
// Solo las cuentas de MIGRATE_EMAILS (separadas por comas). Las de prueba (+bot, +borrar…) se ignoran.
// Por defecto es un ENSAYO: cuenta qué se copiaría y no escribe nada. Con DRY_RUN=false copia.
// Conserva el mismo identificador de usuario, así amistades, listas y duelos siguen enlazados.
// No copia: tokens de avisos al móvil, actividad ni eventos de medición. Nunca borra nada en DEV.
// No imprime emails ni nombres: solo números.
import fs from 'node:fs';
import { initializeApp, cert } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

const DRY = process.env.DRY_RUN !== 'false';
const dev = initializeApp({ credential: cert(JSON.parse(fs.readFileSync(process.env.SA_DEV_FILE, 'utf8'))) }, 'dev');
const prod = initializeApp({ credential: cert(JSON.parse(fs.readFileSync(process.env.SA_PROD_FILE, 'utf8'))) }, 'prod');
const [authD, authP, dbD, dbP] = [getAuth(dev), getAuth(prod), getFirestore(dev), getFirestore(prod)];

const emails = (process.env.MIGRATE_EMAILS || '').split(/[,\s]+/).map((e) => e.trim().toLowerCase())
  .filter((e) => e.includes('@') && !/\+(bot\d*|borrar|prueba|test)[^@]*@/.test(e));
if (!emails.length) { console.log('Sin cuentas que mudar (MIGRATE_EMAILS vacío).'); process.exit(0); }

const n = { cuentas: 0, yaEnProd: 0, noEncontradas: 0, docs: 0, amistades: 0, listas: 0, listasParciales: 0 };
const users = [];
for (const email of emails) {
  try { users.push(await authD.getUserByEmail(email)); } catch { n.noEncontradas++; }
}
const uids = new Set(users.map((u) => u.uid));

// 1) Cuentas (mismo uid). Google: se enlaza solo al entrar. Email y contraseña: tendrán que
//    usar "He olvidado mi contraseña" la primera vez (los hashes no se pueden copiar sin la clave del proyecto).
for (const u of users) {
  let exists = false;
  try { await authP.getUser(u.uid); exists = true; } catch {}
  if (exists) { n.yaEnProd++; continue; }
  n.cuentas++;
  if (!DRY) {
    const res = await authP.importUsers([{
      uid: u.uid, email: u.email, emailVerified: u.emailVerified, displayName: u.displayName, photoURL: u.photoURL,
      providerData: u.providerData.filter((p) => p.providerId === 'google.com').map((p) => ({
        uid: p.uid, providerId: p.providerId, email: p.email, displayName: p.displayName, photoURL: p.photoURL,
      })),
    }]);
    if (res.failureCount) console.error(`Fallo al crear una cuenta: ${res.errors[0]?.error?.message}`);
  }
}

// Copia un documento y todas sus subcolecciones (salvo las excluidas).
const SKIP = new Set(['users/*/private/push']);
async function copyTree(ref) {
  const path = ref.path;
  if ([...SKIP].some((p) => new RegExp('^' + p.replace(/\*/g, '[^/]+') + '$').test(path))) return;
  const snap = await ref.get();
  if (snap.exists) { n.docs++; if (!DRY) await dbP.doc(path).set(snap.data()); }
  for (const col of await ref.listCollections()) {
    for (const d of (await col.get()).docs) await copyTree(d.ref);
  }
}

// 2) Datos de cada usuario: perfil, sitios, reservas, ajustes, avisos; índices de alias y email.
for (const u of users) {
  await copyTree(dbD.doc(`users/${u.uid}`));
  for (const col of ['aliasIndex', 'emailIndex']) {
    for (const d of (await dbD.collection(col).where('uid', '==', u.uid).get()).docs) await copyTree(d.ref);
  }
  for (const d of (await dbD.collection('closureReports').where('uid', '==', u.uid).get()).docs) await copyTree(d.ref);
}

// 3) Amistades entre cuentas que se mudan.
const seenF = new Set();
for (const uid of uids) {
  for (const d of (await dbD.collection('friendships').where('users', 'array-contains', uid).get()).docs) {
    if (seenF.has(d.id) || !d.data().users.every((x) => uids.has(x))) continue;
    seenF.add(d.id); n.amistades++; await copyTree(d.ref);
  }
}

// 4) Listas y duelos cuyo dueño se muda. Si algún miembro no se muda, se le quita de la lista.
const seenL = new Set();
for (const uid of uids) {
  for (const d of (await dbD.collection('lists').where('ownerId', '==', uid).get()).docs) {
    if (seenL.has(d.id)) continue;
    seenL.add(d.id); n.listas++;
    const l = d.data();
    const keep = (l.memberIds || []).filter((m) => uids.has(m));
    if (keep.length !== (l.memberIds || []).length) n.listasParciales++;
    await copyTree(d.ref);
    if (!DRY) {
      await dbP.doc(d.ref.path).set({
        ...l, memberIds: keep,
        members: Object.fromEntries(Object.entries(l.members || {}).filter(([k]) => uids.has(k))),
        invitedIds: (l.invitedIds || []).filter((m) => uids.has(m)),
      });
    }
    if (l.inviteCode) { const inv = dbD.doc(`invites/${l.inviteCode}`); if ((await inv.get()).exists) await copyTree(inv); }
  }
}

console.log(`${DRY ? 'ENSAYO (no se ha escrito nada)' : 'MUDANZA HECHA'} · cuentas nuevas ${n.cuentas} · ya estaban ${n.yaEnProd} · no encontradas en prueba ${n.noEncontradas} · documentos ${n.docs} · amistades ${n.amistades} · listas y duelos ${n.listas} (con miembros que no se mudan: ${n.listasParciales})`);
