// Cuenta para los revisores de Google Play en la app DEFINITIVA: revision@duelseat.com con la
// contraseña del secret REVIEW_PASSWORD, email verificado y perfil "Revisor Google". Repetible: si ya
// existe, solo actualiza la contraseña. No imprime la contraseña.
import fs from 'node:fs';
import { initializeApp, cert } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore, FieldValue } from 'firebase-admin/firestore';

const app = initializeApp({ credential: cert(JSON.parse(fs.readFileSync(process.env.SA_PROD_FILE, 'utf8'))) });
const auth = getAuth(app);
const db = getFirestore(app);
const email = 'revision@duelseat.com';
const password = process.env.REVIEW_PASSWORD || '';
if (password.length < 8) { console.log('Falta el secret REVIEW_PASSWORD (mínimo 8 caracteres).'); process.exit(1); }

let user;
try {
  user = await auth.getUserByEmail(email);
  await auth.updateUser(user.uid, { password, emailVerified: true });
} catch {
  user = await auth.createUser({ email, password, emailVerified: true, displayName: 'Revisor Google' });
}
const alias = 'Revisor Google';
const idx = db.collection('aliasIndex').doc(alias.toLowerCase());
const taken = (await idx.get()).data()?.uid;
const finalAlias = taken && taken !== user.uid ? 'Revisor Google 2' : alias;
const b = db.batch();
b.set(db.collection('users').doc(user.uid), {
  alias: finalAlias, aliasLower: finalAlias.toLowerCase(), photo: '', photoUrl: '',
  bio: 'Cuenta para la revisión de Google Play', city: 'Madrid', cuisines: ['Española', 'Japonesa'], budget: '€€',
  updatedAt: FieldValue.serverTimestamp(),
}, { merge: true });
b.set(db.collection('aliasIndex').doc(finalAlias.toLowerCase()), { uid: user.uid });
await b.commit();
console.log(`Cuenta de revisión lista (perfil ${finalAlias}).`);
process.exit(0);
