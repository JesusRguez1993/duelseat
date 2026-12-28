// Cierre automático de duelos y recordatorios (GitHub Actions cada 2 horas, gratis).
// - Duelos por fecha: al pasar la fecha de fin se cierran y se avisa con el ganador.
// - Duelos por número: se cierran cuando todos han propuesto y puntuado todo.
// - Recordatorio un día antes del fin a quien le falte puntuar algo.
// - Recordatorio semanal en duelos por número a quien le falte proponer o puntuar.
// - Reservas: aviso el día antes y pregunta "¿fuiste?" 2 horas después.
// - Duelos por fecha: no se cierran hasta que todos puntúan (aviso diario a quien falte);
//   pasados 7 días de gracia se cierran igualmente.
// - Al terminar un duelo, cada sitio que hayas puntuado pasa a tus Visitados con su fecha y tu nota.
import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';

initializeApp({ projectId: process.env.PROJECT_ID });
const db = getFirestore();
const now = new Date();
const H = 3600000;
const toDate = (v) => (v instanceof Timestamp ? v.toDate() : null);
// Agentes de prueba: con ONLY_UIDS solo se tocan duelos y reservas de esas cuentas.
const ONLY = (process.env.ONLY_UIDS || '').split(',').map((s) => s.trim()).filter(Boolean);
const mine = (uid) => !ONLY.length || ONLY.includes(uid);

const notices = [];
const notify = (uids, type, title, body, link) => {
  for (const u of new Set(uids)) {
    notices.push(db.collection('users').doc(u).collection('notifications').doc());
    notices[notices.length - 1]._payload = {
      type, title, body, link, from: 'duelseat', read: false, at: FieldValue.serverTimestamp(),
    };
  }
};

// Copia a "Visitados" de cada participante los sitios que puntuó, con la fecha y su nota.
// Si ya lo tenía (mismo id del catálogo o mismo nombre), suma la visita en vez de duplicarlo.
const norm = (s) => (s || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]/g, '');
let copied = 0;
async function copyToVisited(listDoc, members, rs, ratings) {
  for (const m of members) {
    const mineCol = db.collection('users').doc(m).collection('restaurants');
    const mine = (await mineCol.get()).docs;
    for (const r of rs) {
      const rt = ratings.find((x) => x.restaurantId === r.id && x.uid === m);
      const scores = rt?.scores || {};
      if (!rt || !Object.values(scores).some((v) => typeof v === 'number')) continue; // sin nota real
      const date = toDate(r.visitedAt) || toDate(rt.updatedAt) || now;
      const ts = Timestamp.fromDate(date);
      const entry = { date: ts, scores };
      const same = mine.find((d) => {
        const x = d.data();
        return (r.osmId && x.osmId === r.osmId) || (norm(x.name) && norm(x.name) === norm(r.name));
      });
      if (same) {
        const x = same.data();
        const visits = (x.visits || []).map(toDate).filter(Boolean);
        const dup = visits.some((v) => v.toDateString() === date.toDateString());
        const all = dup ? visits : [...visits, date];
        const last = all.reduce((a, b) => (a > b ? a : b), date);
        await same.ref.update({
          visits: all.map((d) => Timestamp.fromDate(d)),
          visitedAt: Timestamp.fromDate(last),
          status: 'visited',
          wantToGo: false,
          scores,
          history: FieldValue.arrayUnion(entry),
        });
      } else {
        await mineCol.add({
          name: r.name || '', zone: r.zone || '', cuisine: r.cuisine || '', notes: '',
          address: r.address || '', lat: r.lat ?? null, lng: r.lng ?? null,
          phone: r.phone || '', website: r.website || '', email: r.email || '', osmId: r.osmId || '',
          status: 'visited', wantToGo: false, favorite: false,
          visits: [ts], visitedAt: ts, scores, history: [entry],
          createdAt: FieldValue.serverTimestamp(), fromDuel: listDoc.id,
        });
      }
      copied++;
    }
  }
  await listDoc.ref.update({ copiedToVisited: true });
}

// Duelos terminados a mano (botón "Terminar") que aún no se han copiado a Visitados.
const finishedPending = await db.collection('lists').where('type', '==', 'duel').where('status', '==', 'finished').get();
for (const doc of finishedPending.docs) {
  const l = doc.data();
  if (l.copiedToVisited || !mine(l.ownerId)) continue;
  // Solo duelos terminados desde que existe esta función: los antiguos no se tocan.
  const fin = toDate(l.finishedAt);
  if (!fin || fin < new Date('2026-12-24T00:00:00Z')) continue;
  const rs = (await doc.ref.collection('restaurants').get()).docs.map((d) => ({ id: d.id, ...d.data() }));
  // Seguridad (H14): un participante podría marcar el duelo como terminado antes de tiempo
  // (las reglas no pueden contar las notas). Si lo cerró la app y no estaba completo, se reabre.
  // Retirados y expulsados ya no cuentan para saber si estaba completo.
  const ms = (l.memberIds || []).filter((m) => !(l.retiredIds || []).includes(m));
  const allRatedF = rs.length > 0 && rs.every((r) => ms.every((m) => (r.ratedBy || []).includes(m)));
  const completeF = l.endMode === 'count'
    ? allRatedF && ms.every((m) => rs.filter((r) => r.proposedBy === m).length >= (l.perPerson || 3))
    : allRatedF || (toDate(l.endsAt) && now - toDate(l.endsAt) >= 7 * 24 * H);
  // "Terminar con lo que hay" del creador es válido aunque no esté completo.
  if (l.closedBy !== 'auto' && l.closedBy !== 'owner' && !completeF) {
    await doc.ref.update({ status: 'active', finishedAt: FieldValue.delete(), reopenedAt: FieldValue.serverTimestamp() });
    console.log(`Duelo ${doc.id} cerrado antes de tiempo: reabierto`);
    continue;
  }
  const ratings = (await doc.ref.collection('ratings').get()).docs.map((d) => d.data());
  await copyToVisited(doc, l.memberIds || [], rs, ratings);
}

const duels = await db.collection('lists').where('type', '==', 'duel').where('status', '==', 'active').get();
let closed = 0;
let reminded = 0;
for (const doc of duels.docs) {
  const l = doc.data();
  if (!mine(l.ownerId)) continue;
  // Solo cuentan quienes siguen compitiendo (no los retirados ni expulsados).
  const members = (l.memberIds || []).filter((m) => !(l.retiredIds || []).includes(m));
  const rs = (await doc.ref.collection('restaurants').get()).docs.map((d) => ({ id: d.id, ...d.data() }));
  const endsAt = toDate(l.endsAt);
  const complete =
    l.endMode === 'count' &&
    rs.length > 0 &&
    members.every((m) => rs.filter((r) => r.proposedBy === m).length >= (l.perPerson || 3)) &&
    rs.every((r) => members.every((m) => (r.ratedBy || []).includes(m)));
  const allRated = rs.length > 0 && rs.every((r) => members.every((m) => (r.ratedBy || []).includes(m)));
  const expired = l.endMode !== 'count' && endsAt && endsAt <= now;
  const graceOver = expired && now - endsAt >= 7 * 24 * H;

  // Fecha cumplida pero falta gente por puntuar: se espera (con aviso diario) hasta 7 días.
  if (expired && !allRated && !graceOver) {
    const lastNag = toDate(l.lateRemindedAt);
    if (!lastNag || now - lastNag >= 22 * H) {
      for (const m of members) {
        const left = rs.filter((r) => !(r.ratedBy || []).includes(m)).length;
        if (left > 0) {
          notify([m], 'duel_reminder', '⏳ Solo faltas tú',
            `"${l.name}" ya ha llegado a su fecha, pero te ${left === 1 ? 'falta 1 sitio' : `faltan ${left} sitios`} por puntuar. Se cierra cuando puntúes.`,
            `duel:${doc.id}`);
          reminded++;
        }
      }
      await doc.ref.update({ lateRemindedAt: FieldValue.serverTimestamp() });
    }
    continue;
  }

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
    await copyToVisited(doc, l.memberIds || [], rs, ratings);
    notify(l.memberIds || [], 'duel_finished', '🏁 Duelo terminado',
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

// Revancha: dos semanas después de terminar un duelo, si el grupo no ha empezado otro,
// un aviso para animarles (una sola vez por duelo).
let rematchNudges = 0;
{
  const allDuels = (await db.collection('lists').where('type', '==', 'duel').get()).docs;
  for (const doc of allDuels) {
    const l = doc.data();
    const fin = toDate(l.finishedAt);
    if (l.status !== 'finished' || !fin || l.rematchNudgedAt || !mine(l.ownerId)) continue;
    const age = now - fin;
    if (age < 14 * 24 * H || age > 30 * 24 * H) continue;
    const group = l.memberIds || [];
    const again = allDuels.some((o) => {
      if (o.id === doc.id) return false;
      const c = toDate(o.data().createdAt);
      return c && c > fin && (o.data().memberIds || []).filter((m) => group.includes(m)).length >= 2;
    });
    if (!again) {
      notify(group, 'duel_rematch', '🔁 ¿Revancha?',
        `Hace dos semanas que terminó "${l.name}". ¿Os atrevéis con otro duelo?`, `duel:${doc.id}`);
      rematchNudges++;
    }
    await doc.ref.update({ rematchNudgedAt: FieldValue.serverTimestamp() });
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
  if (!uid || !at || r.status !== 'upcoming' || !mine(uid)) continue;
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

// "Tu año en DuelsEat": abre el 1 de diciembre y cierra el 15 de enero. Un aviso al abrir y
// otro el 10 de enero (solo a quien aún no lo ha visto). Cada aviso sale una sola vez.
let wrappedSent = 0;
{
  const mad = new Date(now.toLocaleString('en-US', { timeZone: 'Europe/Madrid' }));
  const m = mad.getMonth() + 1, d = mad.getDate(), h = mad.getHours();
  const year = m === 12 ? mad.getFullYear() : (m === 1 && d <= 15 ? mad.getFullYear() - 1 : null);
  const phase = year == null || h < 10 ? null : (m === 12 ? 'open' : (d >= 10 ? 'ending' : null));
  if (phase && !ONLY.length) {
    const flag = db.collection('config').doc(`wrapped-${year}`);
    const f = (await flag.get()).data() || {};
    if (!f[phase]) {
      const users = (await db.collection('users').select().get()).docs.map((u) => u.id);
      for (const u of users) {
        if (phase === 'ending') {
          const seen = (await db.collection('users').doc(u).collection('private').doc('wrapped').get()).data();
          if (seen?.seenYear === year) continue;
        }
        notify([u], 'wrapped',
          phase === 'open' ? `🎁 Ya está aquí tu ${year} en DuelsEat` : `⏳ Tu ${year} en DuelsEat se acaba el 15`,
          phase === 'open'
            ? 'Dónde has comido, tu sitio del año, tu cocina favorita y tu perfil de comensal. Ábrelo en Mis stats.'
            : 'Aún no lo has visto: dónde has comido este año y tu sitio del año. Disponible hasta el 15 de enero.',
          'wrapped');
        wrappedSent++;
      }
      await flag.set({ [phase]: FieldValue.serverTimestamp() }, { merge: true });
    }
  }
}

for (let i = 0; i < notices.length; i += 400) {
  const b = db.batch();
  for (const ref of notices.slice(i, i + 400)) b.set(ref, ref._payload);
  await b.commit();
}
console.log(`Duelos activos: ${duels.size} · cerrados: ${closed} · copiados a Visitados: ${copied} · recordatorios: ${reminded} · revanchas: ${rematchNudges} · reservas: ${reservations.size} (aviso previo ${resReminded}, pregunta ${resAsked}) · tu año: ${wrappedSent} · avisos: ${notices.length}`);
