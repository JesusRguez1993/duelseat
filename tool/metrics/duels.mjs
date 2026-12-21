// Cierre automático de duelos y recordatorios (GitHub Actions cada 2 horas, gratis).
// - Duelos por fecha: al pasar la fecha de fin se cierran y se avisa con el ganador.
// - Duelos por número: se cierran cuando todos han propuesto y puntuado todo.
// - Recordatorio un día antes del fin a quien le falte puntuar algo.
// - Recordatorio semanal en duelos por número a quien le falte proponer o puntuar.
// - Reservas: aviso el día antes y pregunta "¿fuiste?" 2 horas después.
import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';

initializeApp({ projectId: process.env.PROJECT_ID });
const db = getFirestore();
const now = new Date();
const H = 3600000;
const toDate = (v) => (v instanceof Timestamp ? v.toDate() : null);

const notices = [];
const notify = (uids, type, title, body, link) => {
  for (const u of new Set(uids)) {
    notices.push(db.collection('users').doc(u).collection('notifications').doc());
    notices[notices.length - 1]._payload = {
      type, title, body, link, from: 'duelseat', read: false, at: FieldValue.serverTimestamp(),
    };
  }
};

const duels = await db.collection('lists').where('type', '==', 'duel').where('status', '==', 'active').get();
let closed = 0;
let reminded = 0;
for (const doc of duels.docs) {
  const l = doc.data();
  const members = l.memberIds || [];
  const rs = (await doc.ref.collection('restaurants').get()).docs.map((d) => ({ id: d.id, ...d.data() }));
  const endsAt = toDate(l.endsAt);
  const complete =
    l.endMode === 'count' &&
    rs.length > 0 &&
    members.every((m) => rs.filter((r) => r.proposedBy === m).length >= (l.perPerson || 3)) &&
    rs.every((r) => members.every((m) => (r.ratedBy || []).includes(m)));
  const expired = l.endMode !== 'count' && endsAt && endsAt <= now;

  if (complete || expired) {
    // Ganador: mejor media de todas las notas (cada nota = media de sus apartados).
    const ratings = (await doc.ref.collection('ratings').get()).docs.map((d) => d.data());
    let best = null;
    for (const r of rs) {
      const avgs = ratings
        .filter((x) => x.restaurantId === r.id)
        .map((x) => Object.values(x.scores || {}).filter((v) => typeof v === 'number'))
        .filter((v) => v.length)
        .map((v) => v.reduce((a, b) => a + b, 0) / v.length);
      if (!avgs.length) continue;
      const avg = avgs.reduce((a, b) => a + b, 0) / avgs.length;
      if (!best || avg > best.avg) best = { name: r.name, avg };
    }
    await doc.ref.update({ status: 'finished', finishedAt: FieldValue.serverTimestamp(), closedBy: 'auto' });
    notify(members, 'duel_finished', '🏁 Duelo terminado',
      best ? `"${l.name}": gana ${best.name} con un ${best.avg.toFixed(1).replace('.', ',')}. Mira los resultados.`
           : `"${l.name}" ha terminado. Mira los resultados.`,
      `duel:${doc.id}`);
    closed++;
    continue;
  }

  // Recordatorio 24 h antes del fin.
  if (l.endMode !== 'count' && endsAt && endsAt - now <= 26 * H && !l.remindedAt) {
    for (const m of members) {
      const left = rs.filter((r) => !(r.ratedBy || []).includes(m)).length;
      if (left > 0) {
        notify([m], 'duel_reminder', '⏰ El duelo termina mañana',
          `En "${l.name}" te ${left === 1 ? 'falta 1 sitio' : `faltan ${left} sitios`} por puntuar.`, `duel:${doc.id}`);
        reminded++;
      }
    }
    await doc.ref.update({ remindedAt: FieldValue.serverTimestamp() });
  }

  // Duelos por número: recordatorio semanal.
  const last = toDate(l.remindedAt) || toDate(l.startedAt);
  if (l.endMode === 'count' && last && now - last >= 7 * 24 * H) {
    for (const m of members) {
      const toPropose = Math.max(0, (l.perPerson || 3) - rs.filter((r) => r.proposedBy === m).length);
      const toRate = rs.filter((r) => !(r.ratedBy || []).includes(m)).length;
      if (toPropose + toRate > 0) {
        const parts = [toPropose ? `proponer ${toPropose}` : '', toRate ? `puntuar ${toRate}` : ''].filter(Boolean);
        notify([m], 'duel_reminder', '⏰ Tu duelo te espera', `En "${l.name}" te falta ${parts.join(' y ')}.`, `duel:${doc.id}`);
        reminded++;
      }
    }
    await doc.ref.update({ remindedAt: FieldValue.serverTimestamp() });
  }
}

// Reservas: aviso el día antes y, pasada la hora, "¿Qué tal? ¿Fuiste?".
const fmt = (d) => d.toLocaleString('es-ES', {
  timeZone: 'Europe/Madrid', weekday: 'long', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit',
});
const sameDay = (a, b) => a.toLocaleDateString('es-ES', { timeZone: 'Europe/Madrid' }) ===
  b.toLocaleDateString('es-ES', { timeZone: 'Europe/Madrid' });
let resReminded = 0;
let resAsked = 0;
const reservations = await db.collectionGroup('reservations').get();
for (const doc of reservations.docs) {
  const r = doc.data();
  const uid = doc.ref.parent.parent?.id;
  const at = toDate(r.at);
  if (!uid || !at || r.status !== 'upcoming') continue;
  const people = r.people ? ` · ${r.people} personas` : '';
  if (at > now && at - now <= 26 * H && !r.remindedAt) {
    notify([uid], 'reservation_reminder', sameDay(at, now) ? '📅 Hoy tienes reserva' : '📅 Mañana tienes reserva',
      `${r.name}: ${fmt(at)}${people}.`, `reservation:${doc.id}`);
    await doc.ref.update({ remindedAt: FieldValue.serverTimestamp() });
    resReminded++;
  } else if (now - at >= 2 * H && !r.askedAt) {
    notify([uid], 'reservation_check', `🍽️ ¿Qué tal en ${r.name}?`.slice(0, 80),
      `Tenías reserva el ${fmt(at)}. ¿Fuiste? Valóralo o márcalo como "no fui".`, `reservation:${doc.id}`);
    await doc.ref.update({ askedAt: FieldValue.serverTimestamp() });
    resAsked++;
  }
}

for (let i = 0; i < notices.length; i += 400) {
  const b = db.batch();
  for (const ref of notices.slice(i, i + 400)) b.set(ref, ref._payload);
  await b.commit();
}
console.log(`Duelos activos: ${duels.size} · cerrados: ${closed} · recordatorios: ${reminded} · reservas: ${reservations.size} (aviso previo ${resReminded}, pregunta ${resAsked}) · avisos: ${notices.length}`);
