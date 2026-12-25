// Copia de seguridad de Firestore (todas las colecciones y subcolecciones) con el Admin SDK.
// El plan gratuito no permite las exportaciones gestionadas, así que se recorre todo y se
// guarda en NDJSON (una línea por documento). El flujo lo comprime y lo CIFRA antes de
// guardarlo: nunca sale sin cifrar del runner.
//   Uso: GOOGLE_APPLICATION_CREDENTIALS=sa.json PROJECT_ID=duelseat-prod node backup.mjs out.ndjson
//   Comprobar: node backup.mjs --check out.ndjson   (cuenta documentos y colecciones)
import { createWriteStream, readFileSync } from 'node:fs';
import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp, GeoPoint, DocumentReference } from 'firebase-admin/firestore';

const args = process.argv.slice(2);
if (args[0] === '--check') {
  const lines = readFileSync(args[1], 'utf8').split('\n').filter(Boolean);
  const cols = new Map();
  for (const l of lines) {
    const { path } = JSON.parse(l);
    const parts = path.split('/');
    const col = parts.filter((_, i) => i % 2 === 0).join('/*/');
    cols.set(col, (cols.get(col) || 0) + 1);
  }
  console.log(`Documentos: ${lines.length}`);
  for (const [c, n] of [...cols].sort()) console.log(`  ${c}: ${n}`);
  process.exit(lines.length ? 0 : 1);
}

const PROJECT_ID = process.env.PROJECT_ID;
if (!PROJECT_ID) throw new Error('Falta PROJECT_ID');
initializeApp({ credential: applicationDefault(), projectId: PROJECT_ID });
const db = getFirestore();
const out = createWriteStream(args[0] || 'backup.ndjson');

// Tipos de Firestore a JSON (para poder restaurarlos igual).
const enc = (v) => {
  if (v instanceof Timestamp) return { __ts: v.toDate().toISOString() };
  if (v instanceof GeoPoint) return { __geo: [v.latitude, v.longitude] };
  if (v instanceof DocumentReference) return { __ref: v.path };
  if (Buffer.isBuffer(v)) return { __bytes: v.toString('base64') };
  if (Array.isArray(v)) return v.map(enc);
  if (v && typeof v === 'object') return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, enc(x)]));
  return v;
};

let n = 0;
async function walk(colRef) {
  let last = null;
  for (;;) {
    let q = colRef.orderBy('__name__').limit(500);
    if (last) q = q.startAfter(last);
    const snap = await q.get();
    for (const d of snap.docs) {
      out.write(JSON.stringify({ path: d.ref.path, data: enc(d.data()) }) + '\n');
      n++;
      for (const sub of await d.ref.listCollections()) await walk(sub);
    }
    if (snap.size < 500) break;
    last = snap.docs[snap.docs.length - 1];
  }
}
for (const c of await db.listCollections()) await walk(c);
await new Promise((r) => out.end(r));
console.log(`Copia de ${PROJECT_ID}: ${n} documentos`);
