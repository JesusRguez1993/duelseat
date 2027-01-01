// Diagnóstico SOLO LECTURA: cuentas de la app definitiva que no tienen perfil.
// No imprime emails, nombres ni uids completos: solo datos técnicos para encontrar el fallo.
import fs from 'node:fs';
import { initializeApp, cert } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

const app = initializeApp({ credential: cert(JSON.parse(fs.readFileSync(process.env.SA_PROD_FILE, 'utf8'))) });
const auth = getAuth(app);
const db = getFirestore(app);
const users = [];
let token;
do { const r = await auth.listUsers(1000, token); users.push(...r.users); token = r.pageToken; } while (token);
const mask = (s) => (s ? s.slice(0, 4) + '…' : '-');
let missing = 0;
for (const u of users) {
  const p = await db.collection('users').doc(u.uid).get();
  if (p.exists) continue;
  missing++;
  const dn = u.displayName || '';
  const idx = await db.collection('aliasIndex').where('uid', '==', u.uid).get();
  console.log(JSON.stringify({
    uid: mask(u.uid),
    created: u.metadata.creationTime,
    lastSignIn: u.metadata.lastSignInTime,
    providers: u.providerData.map((x) => x.providerId),
    emailVerified: u.emailVerified,
    nameLen: dn.length,
    nameNonAscii: /[^\x00-\x7F]/.test(dn),
    nameChars: [...new Set(dn.replace(/[A-Za-z0-9 ]/g, ''))].map((c) => c.codePointAt(0).toString(16)),
    photoHost: u.photoURL ? new URL(u.photoURL).host : null,
    photoLen: u.photoURL ? u.photoURL.length : 0,
    aliasIndexDocs: idx.size,
  }));
}
console.log(`Cuentas: ${users.length} · sin perfil: ${missing}`);
