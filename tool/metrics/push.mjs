// Envía al móvil (Firebase Cloud Messaging, gratis) los avisos nuevos de la campana.
// Se ejecuta tras duels.mjs en el mismo trabajo (cada 2 horas de 8 a 0).
// Solo a quien activó "Avisos en el móvil" (tokens en users/{uid}/private/push).
// No escribe nada en el registro público: solo cuentas.
import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';

initializeApp({ projectId: process.env.PROJECT_ID });
const db = getFirestore();
const fcm = getMessaging();
const BASE = process.env.APP_URL || `https://${process.env.PROJECT_ID}.web.app`;
const MAX_AGE = 26 * 3600 * 1000; // no mandar avisos de hace más de un día

const subs = (await db.collectionGroup('private').get()).docs.filter((d) => d.id === 'push');
let users = 0, sent = 0, failed = 0, removed = 0;
for (const doc of subs) {
  const uid = doc.ref.parent.parent?.id;
  const data = doc.data();
  const tokens = [...new Set(data.tokens || [])];
  if (!uid || !tokens.length) continue;
  if (process.env.ONLY_UIDS && !process.env.ONLY_UIDS.split(',').includes(uid)) continue;
  const since = data.lastPushedAt instanceof Timestamp
    ? data.lastPushedAt
    : Timestamp.fromMillis(Date.now() - 3 * 3600 * 1000);
  const news = (await db.collection('users').doc(uid).collection('notifications')
    .where('at', '>', since).orderBy('at').limit(20).get()).docs
    .map((d) => d.data())
    .filter((n) => !n.read && n.at && Date.now() - n.at.toMillis() < MAX_AGE);
  if (!news.length) continue;
  users++;
  // Varios avisos juntos: uno resumen, para no llenar el móvil.
  const one = news.length === 1;
  const title = one ? news[0].title : `DuelsEat · ${news.length} avisos nuevos`;
  const body = one ? news[0].body : news.slice(-3).map((n) => n.title).join(' · ');
  const res = await fcm.sendEachForMulticast({
    tokens,
    notification: { title: String(title).slice(0, 120), body: String(body).slice(0, 240) },
    webpush: { fcmOptions: { link: BASE }, notification: { icon: `${BASE}/icons/Icon-192.png` } },
    android: { notification: { icon: 'ic_launcher' } },
  });
  const dead = [];
  res.responses.forEach((r, i) => {
    if (r.success) sent++;
    else {
      failed++;
      const code = r.error?.code || '';
      if (code.includes('registration-token-not-registered') || code.includes('invalid-registration-token')
          || code.includes('invalid-argument')) dead.push(tokens[i]);
      else console.error(`Fallo FCM: ${code} ${r.error?.message || ''}`.slice(0, 300));
    }
  });
  removed += dead.length;
  await doc.ref.set({
    lastPushedAt: news[news.length - 1].at,
    ...(dead.length ? { tokens: FieldValue.arrayRemove(...dead) } : {}),
  }, { merge: true });
}
console.log(`Push: ${subs.length} dispositivos apuntados · ${users} con avisos nuevos · enviados ${sent} · fallidos ${failed} · tokens caducados quitados ${removed}`);
