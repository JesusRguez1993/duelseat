// Marca como verificado el email de las 5 cuentas de prueba (bots) en la app de PRUEBA.
// Las reglas exigen email verificado para que te encuentren por email; los bots no pueden
// abrir el correo, así que se hace con el Admin SDK. Solo dev y solo los bots. No imprime emails.
import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';

const PROJECT_ID = process.env.PROJECT_ID || 'duelseat-dev';
if (PROJECT_ID !== 'duelseat-dev') throw new Error('Solo en la app de prueba');
const base = (process.env.BOT_BASE_EMAIL || (process.env.ADMIN_EMAILS || '').split(/[,\s]+/)[0] || '').trim();
if (!base.includes('@')) throw new Error('Falta el email base');
const [local, domain] = base.split('@');
initializeApp({ credential: applicationDefault(), projectId: PROJECT_ID });
const auth = getAuth();
let n = 0;
for (let i = 1; i <= 5; i++) {
  try {
    const u = await auth.getUserByEmail(`${local}+bot${i}@${domain}`);
    if (!u.emailVerified) { await auth.updateUser(u.uid, { emailVerified: true }); n++; }
  } catch (e) {
    console.log(`Bot${i}: ${e.code || e.message}`);
  }
}
console.log(`Bots verificados ahora: ${n}`);
