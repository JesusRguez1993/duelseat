// Altas de la web (prueba cerrada) y restaurantes enviados desde "¿Abres un restaurante?":
// cuenta cuántas hay en PRUEBA (dev) y en la DEFINITIVA (prod) y, con DRY_RUN=false, copia a prod
// las que solo están en dev (mismo identificador; nunca sobrescribe ni borra). Solo imprime números.
import fs from 'node:fs';
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const DRY = process.env.DRY_RUN !== 'false';
const dev = getFirestore(initializeApp({ credential: cert(JSON.parse(fs.readFileSync(process.env.SA_DEV_FILE, 'utf8'))) }, 'dev'));
const prod = getFirestore(initializeApp({ credential: cert(JSON.parse(fs.readFileSync(process.env.SA_PROD_FILE, 'utf8'))) }, 'prod'));
const out = [];
for (const col of ['preregistrations', 'openings']) {
  const [d, p] = await Promise.all([dev.collection(col).get(), prod.collection(col).get()]);
  const inProd = new Set(p.docs.map((x) => x.id));
  const onlyDev = d.docs.filter((x) => !inProd.has(x.id));
  const both = d.docs.length - onlyDev.length;
  if (!DRY) {
    for (let i = 0; i < onlyDev.length; i += 400) {
      const b = prod.batch();
      for (const x of onlyDev.slice(i, i + 400)) b.create(prod.collection(col).doc(x.id), x.data());
      await b.commit();
    }
  }
  const label = col === 'preregistrations' ? 'Apuntados a la prueba' : 'Restaurantes enviados';
  out.push(`${label}: prueba ${d.size} · definitiva ${p.size} · en las dos ${both} · solo en prueba ${onlyDev.length}${DRY ? '' : ` (copiados ${onlyDev.length})`}`);
}
console.log(out.join('\n'));
console.log(`${DRY ? 'ENSAYO' : 'COPIADO'} · ${out.join(' | ')}`);
process.exit(0);
