// Pruebas de las reglas de Firestore con el emulador: lo que la app hace debe funcionar y
// cada ataque del plan de seguridad debe quedar bloqueado. Se ejecuta en GitHub Actions
// antes de desplegar (firebase emulators:exec). Sin datos reales.
import { test, before, after, beforeEach } from 'node:test';
import fs from 'node:fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import {
  doc, setDoc, getDoc, updateDoc, deleteDoc, addDoc, collection, serverTimestamp, writeBatch, arrayUnion,
} from 'firebase/firestore';

let env;
const A = 'uidAlice', B = 'uidBob', C = 'uidCarol';
const tok = (email, verified = true, extra = {}) => ({ email, email_verified: verified, ...extra });
const db = (uid, t) => env.authenticatedContext(uid, t || tok(`${uid}@example.com`)).firestore();
const anon = () => env.unauthenticatedContext().firestore();
const profile = (alias, extra = {}) => ({
  alias, aliasLower: alias.toLowerCase(), photo: '🍕', photoUrl: '', bio: '', city: 'Madrid',
  cuisines: ['Tapas'], budget: '€€', updatedAt: serverTimestamp(), ...extra,
});
const pair = (a, b) => (a < b ? `${a}_${b}` : `${b}_${a}`);

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-duelseat',
    firestore: { rules: fs.readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8') },
  });
});
after(async () => { await env?.cleanup(); });
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    await setDoc(doc(f, 'users', A), profile('Alice'));
    await setDoc(doc(f, 'aliasIndex', 'alice'), { uid: A });
    await setDoc(doc(f, 'users', B), profile('Bob'));
    await setDoc(doc(f, 'users', C), profile('Carol'));
    await setDoc(doc(f, 'lists', 'L1'), { type: 'shared', name: 'Cenas', ownerId: A, memberIds: [A, B], members: { [A]: 'Alice', [B]: 'Bob' } });
    await setDoc(doc(f, 'lists', 'L1', 'restaurants', 'R1'), { name: 'Bar', proposedBy: A, ratedBy: [], plan: 'idea' });
  });
});

// ------------------------------------------------------------ Perfil y alias
test('perfil: la app guarda su perfil', async () => {
  await assertSucceeds(setDoc(doc(db(B), 'users', B), profile('Bob', { bio: 'Hola' }), { merge: true }));
});
test('perfil: foto de Google sí', async () => {
  await assertSucceeds(setDoc(doc(db(B), 'users', B), profile('Bob', { photoUrl: 'https://lh3.googleusercontent.com/a/x=s96-c' }), { merge: true }));
});
test('ataque: foto de cualquier web (rastreo de IP)', async () => {
  await assertFails(setDoc(doc(db(B), 'users', B), profile('Bob', { photoUrl: 'https://evil.example.com/x.png' }), { merge: true }));
});
test('perfil: foto subida desde el móvil (imagen pequeña dentro del perfil)', async () => {
  await assertSucceeds(setDoc(doc(db(B), 'users', B), profile('Bob', { photo: 'data:image/jpeg;base64,' + 'A'.repeat(40000) }), { merge: true }));
});
test('ataque: foto que no es imagen (SVG con código)', async () => {
  await assertFails(setDoc(doc(db(B), 'users', B), profile('Bob', { photo: 'data:image/svg+xml;base64,PHN2Zz4=' }), { merge: true }));
});
test('ataque: foto enlazada a otra web', async () => {
  await assertFails(setDoc(doc(db(B), 'users', B), profile('Bob', { photo: 'https://evil.example.com/x.png' }), { merge: true }));
});
test('ataque: foto gigante', async () => {
  await assertFails(setDoc(doc(db(B), 'users', B), profile('Bob', { photo: 'data:image/png;base64,' + 'A'.repeat(200001) }), { merge: true }));
});
test('ataque: campo inventado en el perfil', async () => {
  await assertFails(setDoc(doc(db(B), 'users', B), { isAdmin: true }, { merge: true }));
});
test('ataque: biografía gigante', async () => {
  await assertFails(setDoc(doc(db(B), 'users', B), profile('Bob', { bio: 'x'.repeat(301) }), { merge: true }));
});
test('ataque: perfil con el alias de otra persona', async () => {
  await assertFails(setDoc(doc(db(B), 'users', B), profile('Alice'), { merge: true }));
});
test('ataque: cambiar el perfil de otro', async () => {
  await assertFails(updateDoc(doc(db(B), 'users', A), { bio: 'hackeado' }));
});
// Como la app: perfil e índice en el mismo lote.
const saveAlias = (uid, alias, oldKey) => {
  const d = db(uid);
  const key = alias.toLowerCase().trim().replace(/^@+/, '').replace(/\//g, '_');
  const batch = writeBatch(d);
  batch.set(doc(d, 'users', uid), profile(alias, { aliasLower: key }), { merge: true });
  batch.set(doc(d, 'aliasIndex', key), { uid });
  if (oldKey) batch.delete(doc(d, 'aliasIndex', oldKey));
  return batch.commit();
};
test('alias: reservar el alias de tu perfil (perfil antiguo sin índice)', async () => {
  await assertSucceeds(setDoc(doc(db(B), 'aliasIndex', 'bob'), { uid: B }));
});
test('alias: cambiar de alias en un lote suelta el anterior', async () => {
  await assertSucceeds(saveAlias(A, 'Alicia', 'alice'));
  await assertSucceeds(saveAlias(B, 'Alice'));
});
test('alias: perfil nuevo con su alias', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => { await deleteDoc(doc(ctx.firestore(), 'users', C)); });
  await assertSucceeds(saveAlias(C, 'Carolina'));
});
test('alias: "@Pepe" y "pepe" son el mismo', async () => {
  await assertSucceeds(saveAlias(B, '@Pepe'));
  await assertFails(saveAlias(C, 'pepe'));
});
test('ataque: acaparar un alias que no es el tuyo', async () => {
  await assertFails(setDoc(doc(db(B), 'aliasIndex', 'jesus'), { uid: B }));
});
test('ataque: alias protegido, ni en el perfil ni en el índice', async () => {
  await assertFails(saveAlias(B, 'Soporte'));
  await assertFails(setDoc(doc(db(B), 'users', B), profile('Soporte'), { merge: true }));
});
test('ataque: alias de una letra', async () => {
  await assertFails(saveAlias(B, 'X'));
});
test('ataque: cambiar el alias del perfil sin reservarlo', async () => {
  await assertFails(setDoc(doc(db(B), 'users', B), profile('Roberto'), { merge: true }));
});
test('ataque: mismo alias que otro cambiando mayúsculas', async () => {
  await assertFails(setDoc(doc(db(B), 'users', B), profile('ALICE', { aliasLower: 'bob' }), { merge: true }));
  await assertFails(saveAlias(B, ' ALICE '));
});
test('ataque: aliasLower que no corresponde al alias', async () => {
  await assertSucceeds(setDoc(doc(db(B), 'aliasIndex', 'bob'), { uid: B }));
  await assertFails(setDoc(doc(db(B), 'users', B), profile('Alice', { aliasLower: 'bob' }), { merge: true }));
});
test('ataque: dos personas a la vez con el mismo alias (la segunda falla)', async () => {
  await assertSucceeds(saveAlias(B, 'Nuevo'));
  await assertFails(saveAlias(C, 'Nuevo'));
});
test('ataque: quitarle el alias a otro', async () => {
  await assertFails(deleteDoc(doc(db(B), 'aliasIndex', 'alice')));
});
test('ataque: soltar tu alias sin dejar de usarlo', async () => {
  await assertFails(deleteDoc(doc(db(A), 'aliasIndex', 'alice')));
});
test('alias: al borrar la cuenta se suelta el alias en el mismo lote', async () => {
  const d = db(A);
  const batch = writeBatch(d);
  batch.delete(doc(d, 'users', A));
  batch.delete(doc(d, 'aliasIndex', 'alice'));
  await assertSucceeds(batch.commit());
});

// ------------------------------------------------------------ Email
test('email: con el email verificado se puede apuntar', async () => {
  await assertSucceeds(setDoc(doc(db(B, tok('bob@example.com')), 'emailIndex', 'bob@example.com'), { uid: B }));
});
test('ataque: email sin verificar (suplantación)', async () => {
  await assertFails(setDoc(doc(db(C, tok('victima@example.com', false)), 'emailIndex', 'victima@example.com'), { uid: C }));
});
test('ataque: email de otra persona', async () => {
  await assertFails(setDoc(doc(db(B, tok('bob@example.com')), 'emailIndex', 'alice@example.com'), { uid: B }));
});

// ------------------------------------------------------------ Avisos
test('avisos: entre amigos (solicitud) sí', async () => {
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'friendships', pair(B, C)), { users: [B, C].sort(), requester: B, status: 'pending' }));
  await assertSucceeds(addDoc(collection(db(B), 'users', C, 'notifications'), { type: 'friend_request', title: 'Solicitud', body: 'Bob quiere ser tu amigo', link: 'friends', from: B, read: false, at: serverTimestamp() }));
});
test('ataque: aviso a un desconocido', async () => {
  await assertFails(addDoc(collection(db(B), 'users', C, 'notifications'), { type: 'friend_request', title: 'Tu cuenta se cerrará', body: 'Entra en evil', link: 'friends', from: B, read: false, at: serverTimestamp() }));
});
test('avisos: a un miembro de la misma lista sí', async () => {
  await assertSucceeds(addDoc(collection(db(A), 'users', B, 'notifications'), { type: 'list_added', title: 'Nuevo sitio', body: 'x', link: 'list:L1', from: A, read: false, at: serverTimestamp() }));
});
test('ataque: aviso de lista a quien no está en ella', async () => {
  await assertFails(addDoc(collection(db(A), 'users', C, 'notifications'), { type: 'list_added', title: 'x', body: 'x', link: 'list:L1', from: A, read: false, at: serverTimestamp() }));
});
test('ataque: aviso firmado como otra persona', async () => {
  await assertFails(addDoc(collection(db(B), 'users', A, 'notifications'), { type: 'list_added', title: 'x', body: 'x', link: 'list:L1', from: C, read: false, at: serverTimestamp() }));
});

// ------------------------------------------------------------ Notas
test('notas: valorar de 0 a 5 en una lista', async () => {
  const d = db(B);
  const b = writeBatch(d);
  b.set(doc(d, 'lists', 'L1', 'ratings', `R1_${B}`), { restaurantId: 'R1', uid: B, scores: { comida: 4.5, postres: null }, updatedAt: serverTimestamp() });
  b.update(doc(d, 'lists', 'L1', 'restaurants', 'R1'), { ratedBy: arrayUnion(B) });
  await assertSucceeds(b.commit());
});
test('ataque: nota de 1000', async () => {
  await assertFails(setDoc(doc(db(B), 'lists', 'L1', 'ratings', `R1_${B}`), { restaurantId: 'R1', uid: B, scores: { comida: 1000 }, updatedAt: serverTimestamp() }));
});
test('ataque: nota negativa', async () => {
  await assertFails(setDoc(doc(db(B), 'lists', 'L1', 'ratings', `R1_${B}`), { restaurantId: 'R1', uid: B, scores: { atencion: -2 }, updatedAt: serverTimestamp() }));
});
test('ataque: notas en nombre de otro', async () => {
  await assertFails(setDoc(doc(db(B), 'lists', 'L1', 'ratings', `R1_${A}`), { restaurantId: 'R1', uid: A, scores: { comida: 1 }, updatedAt: serverTimestamp() }));
});
test('ataque: leer una lista ajena', async () => {
  await assertFails(getDoc(doc(db(C), 'lists', 'L1')));
});

// ------------------------------------------------------------ Duelos: retirarse, expulsar, terminar
const seedDuel = (extra = {}) => env.withSecurityRulesDisabled(async (ctx) => {
  const f = ctx.firestore();
  await setDoc(doc(f, 'lists', 'D1'), {
    type: 'duel', name: 'Duelo', ownerId: A, memberIds: [A, B, C], members: { [A]: 'Alice', [B]: 'Bob', [C]: 'Carol' },
    status: 'active', endMode: 'count', perPerson: 1, startedAt: new Date(), retiredIds: [], kickedIds: [], ...extra,
  });
  await setDoc(doc(f, 'lists', 'D1', 'restaurants', 'R1'), { name: 'Bar', proposedBy: A, ratedBy: [], plan: 'visited' });
});
test('duelo: "Me retiro" lo puede hacer cualquier participante', async () => {
  await seedDuel();
  await assertSucceeds(updateDoc(doc(db(B), 'lists', 'D1'), { retiredIds: arrayUnion(B) }));
});
test('ataque: retirar a otro', async () => {
  await seedDuel();
  await assertFails(updateDoc(doc(db(B), 'lists', 'D1'), { retiredIds: arrayUnion(C) }));
});
test('duelo: el creador expulsa a alguien', async () => {
  await seedDuel();
  await assertSucceeds(updateDoc(doc(db(A), 'lists', 'D1'), { retiredIds: arrayUnion(C), kickedIds: arrayUnion(C) }));
});
test('ataque: expulsar sin ser el creador', async () => {
  await seedDuel();
  await assertFails(updateDoc(doc(db(B), 'lists', 'D1'), { retiredIds: arrayUnion(C), kickedIds: arrayUnion(C) }));
});
test('duelo: el creador termina con lo que hay', async () => {
  await seedDuel();
  await assertSucceeds(updateDoc(doc(db(A), 'lists', 'D1'), { status: 'finished', finishedAt: serverTimestamp(), closedBy: 'owner' }));
});
test('ataque: otro termina diciendo que es el creador', async () => {
  await seedDuel();
  await assertFails(updateDoc(doc(db(B), 'lists', 'D1'), { status: 'finished', finishedAt: serverTimestamp(), closedBy: 'owner' }));
});
test('ataque: quien se retiró no puede puntuar', async () => {
  await seedDuel({ retiredIds: [B] });
  await assertFails(setDoc(doc(db(B), 'lists', 'D1', 'ratings', `R1_${B}`), { restaurantId: 'R1', uid: B, scores: { comida: 5 }, updatedAt: serverTimestamp() }));
});
test('ataque: quien se retiró no puede proponer', async () => {
  await seedDuel({ retiredIds: [B] });
  await assertFails(addDoc(collection(db(B), 'lists', 'D1', 'restaurants'), { name: 'X', proposedBy: B, ratedBy: [] }));
});
test('duelo: el creador saca a alguien en la sala de espera', async () => {
  await seedDuel({ status: 'lobby' });
  await assertSucceeds(updateDoc(doc(db(A), 'lists', 'D1'), { memberIds: [A, B], members: { [A]: 'Alice', [B]: 'Bob' } }));
});

// ------------------------------------------------------------ Listas: invitar, lectores, lo de cada uno
test('lista: un editor invita a un amigo como lector', async () => {
  await assertSucceeds(updateDoc(doc(db(B), 'lists', 'L1'), { invitedIds: arrayUnion(C), invitedViewerIds: arrayUnion(C) }));
});
test('lista: el invitado como lector entra como lector', async () => {
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'lists', 'L1'), { invitedIds: [C], invitedViewerIds: [C] }));
  await assertSucceeds(updateDoc(doc(db(C), 'lists', 'L1'), {
    memberIds: arrayUnion(C), [`members.${C}`]: 'Carol', invitedIds: [], invitedViewerIds: [], viewerIds: arrayUnion(C),
  }));
});
test('ataque: invitado como lector que intenta entrar como editor', async () => {
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'lists', 'L1'), { invitedIds: [C], invitedViewerIds: [C] }));
  await assertFails(updateDoc(doc(db(C), 'lists', 'L1'), {
    memberIds: arrayUnion(C), [`members.${C}`]: 'Carol', invitedIds: [], invitedViewerIds: [],
  }));
});
test('ataque: un lector no puede añadir sitios', async () => {
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'lists', 'L1'), { viewerIds: [B] }));
  await assertFails(addDoc(collection(db(B), 'lists', 'L1', 'restaurants'), { name: 'X', proposedBy: B, ratedBy: [] }));
});
test('lista: un lector marca lo suyo (he ido)', async () => {
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'lists', 'L1'), { viewerIds: [B] }));
  await assertSucceeds(updateDoc(doc(db(B), 'lists', 'L1', 'restaurants', 'R1'), { visitedBy: arrayUnion(B) }));
});
test('ataque: marcar "he ido" en nombre de otro', async () => {
  await assertFails(updateDoc(doc(db(B), 'lists', 'L1', 'restaurants', 'R1'), { visitedBy: arrayUnion(A) }));
});
test('lista: con "solo ver por enlace" se entra como lector', async () => {
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'lists', 'L1'), { joinAsViewer: true }));
  await assertSucceeds(updateDoc(doc(db(C), 'lists', 'L1'), { memberIds: arrayUnion(C), [`members.${C}`]: 'Carol', viewerIds: arrayUnion(C) }));
});
test('ataque: con "solo ver por enlace", entrar como editor', async () => {
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'lists', 'L1'), { joinAsViewer: true }));
  await assertFails(updateDoc(doc(db(C), 'lists', 'L1'), { memberIds: arrayUnion(C), [`members.${C}`]: 'Carol' }));
});
test('lista con dos enlaces: con el de solo ver se entra como lector', async () => {
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'lists', 'L1'), { inviteCode: 'EDIT1', viewerCode: 'VIEW1' }));
  await assertSucceeds(updateDoc(doc(db(C), 'lists', 'L1'), { memberIds: arrayUnion(C), [`members.${C}`]: 'Carol', viewerIds: arrayUnion(C), [`joinedWith.${C}`]: 'VIEW1' }));
});
test('lista con dos enlaces: con el de editar se entra como editor', async () => {
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'lists', 'L1'), { inviteCode: 'EDIT1', viewerCode: 'VIEW1' }));
  await assertSucceeds(updateDoc(doc(db(C), 'lists', 'L1'), { memberIds: arrayUnion(C), [`members.${C}`]: 'Carol', [`joinedWith.${C}`]: 'EDIT1' }));
});
test('ataque: con el enlace de solo ver, entrar como editor', async () => {
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'lists', 'L1'), { inviteCode: 'EDIT1', viewerCode: 'VIEW1' }));
  await assertFails(updateDoc(doc(db(C), 'lists', 'L1'), { memberIds: arrayUnion(C), [`members.${C}`]: 'Carol', [`joinedWith.${C}`]: 'VIEW1' }));
  await assertFails(updateDoc(doc(db(C), 'lists', 'L1'), { memberIds: arrayUnion(C), [`members.${C}`]: 'Carol' }));
});
test('ataque: un miembro cambia el código de solo ver', async () => {
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(), 'lists', 'L1'), { viewerCode: 'VIEW1' }));
  await assertFails(updateDoc(doc(db(B), 'lists', 'L1'), { viewerCode: 'HACK1' }));
  await assertFails(updateDoc(doc(db(A), 'lists', 'L1'), { viewerCode: 'HACK1' }));
});
test('lista antigua: el creador crea el enlace de solo ver', async () => {
  await assertSucceeds(updateDoc(doc(db(A), 'lists', 'L1'), { viewerCode: 'VIEW2' }));
});
test('código de invitación de solo ver', async () => {
  await assertSucceeds(setDoc(doc(db(A), 'invites', 'VIEW3'), { listId: 'L1', type: 'shared', name: 'Cenas', role: 'viewer', createdBy: A, createdAt: serverTimestamp() }));
  await assertFails(setDoc(doc(db(A), 'invites', 'VIEW4'), { listId: 'L1', type: 'shared', name: 'Cenas', role: 'admin', createdBy: A, createdAt: serverTimestamp() }));
});
test('lista: el creador cambia a alguien a lector y lo saca', async () => {
  await assertSucceeds(updateDoc(doc(db(A), 'lists', 'L1'), { viewerIds: [B] }));
  await assertSucceeds(updateDoc(doc(db(A), 'lists', 'L1'), { memberIds: [A], members: { [A]: 'Alice' }, viewerIds: [] }));
});
test('ataque: un miembro se hace lector a otro', async () => {
  await assertFails(updateDoc(doc(db(B), 'lists', 'L1'), { viewerIds: [A] }));
});

test('amistad: solicitud que llega por tu enlace de invitación', async () => {
  const [u1, u2] = [C, 'dave'].sort();
  await assertSucceeds(setDoc(doc(db(C), 'friendships', `${u1}_${u2}`), { users: [u1, u2], requester: C, status: 'pending', via: 'invite', createdAt: serverTimestamp() }));
});
test('ataque: solicitud con un "via" inventado', async () => {
  const [u1, u2] = [C, 'erin'].sort();
  await assertFails(setDoc(doc(db(C), 'friendships', `${u1}_${u2}`), { users: [u1, u2], requester: C, status: 'pending', via: 'premio', createdAt: serverTimestamp() }));
});

// ------------------------------------------------------------ Sugerir un cambio
const suggestion = (uid, extra = {}) => ({ placeId: 'node/1', name: 'Bar', changes: { phone: '912345678' }, note: '', uid, at: serverTimestamp(), status: 'pending', ...extra });
test('cambios: cualquiera con sesión sugiere una corrección', async () => {
  await assertSucceeds(addDoc(collection(db(B), 'placeSuggestions'), suggestion(B)));
});
test('ataque: sugerencia ya aprobada', async () => {
  await assertFails(addDoc(collection(db(B), 'placeSuggestions'), suggestion(B, { status: 'approved' })));
});
test('ataque: sugerencia con campos inventados', async () => {
  await assertFails(addDoc(collection(db(B), 'placeSuggestions'), suggestion(B, { changes: { rating: 5 } })));
});
test('ataque: leer las sugerencias de otros', async () => {
  await assertFails(getDoc(doc(db(B), 'placeSuggestions', 'x')));
});
test('ataque: escribir una corrección aprobada sin ser admin', async () => {
  await assertFails(setDoc(doc(db(B), 'placeFixes', 'node_1'), { name: 'Otro' }));
});

// ------------------------------------------------------------ Cuadrar el día
test('cuadrar el día: marcar lo tuyo en una lista', async () => {
  await assertSucceeds(setDoc(doc(db(B), 'lists', 'L1', 'availability', B), { slots: ['2027-01-04|C'], updatedAt: serverTimestamp() }));
});
test('ataque: marcar la disponibilidad de otro', async () => {
  await assertFails(setDoc(doc(db(B), 'lists', 'L1', 'availability', A), { slots: ['2027-01-04|C'], updatedAt: serverTimestamp() }));
});
test('ataque: ver la disponibilidad de una lista ajena', async () => {
  await assertFails(getDoc(doc(db(C), 'lists', 'L1', 'availability', A)));
});

// ------------------------------------------------------------ Mis sitios
test('mis sitios: guardar uno normal', async () => {
  await assertSucceeds(addDoc(collection(db(B), 'users', B, 'restaurants'), { name: 'Casa Pepe', zone: 'Madrid', notes: '', status: 'pending', visits: [], scores: {}, createdAt: serverTimestamp() }));
});
test('ataque: notas gigantes para llenar la base de datos', async () => {
  await assertFails(addDoc(collection(db(B), 'users', B, 'restaurants'), { name: 'x', notes: 'x'.repeat(5000) }));
});
test('ataque: leer los sitios de otro', async () => {
  await assertFails(getDoc(doc(db(B), 'users', A, 'restaurants', 'x')));
});

// ------------------------------------------------------------ Métricas y admin
test('eventos: uno normal', async () => {
  await assertSucceeds(addDoc(collection(db(B), 'events'), { type: 'place_view', uid: B, at: serverTimestamp(), platform: 'web', props: { osmId: 'ov/1', src: 'reco' } }));
});
test('ataque: evento en nombre de otro', async () => {
  await assertFails(addDoc(collection(db(B), 'events'), { type: 'booking_click', uid: A, at: serverTimestamp(), platform: 'web', props: {} }));
});
test('ataque: evento con texto gigante', async () => {
  await assertFails(addDoc(collection(db(B), 'events'), { type: 'place_view', uid: B, at: serverTimestamp(), platform: 'web', props: { osmId: 'x'.repeat(500) } }));
});
test('ataque: leer métricas sin ser admin', async () => {
  await assertFails(getDoc(doc(db(B), 'stats', 'latest')));
  await assertFails(getDoc(doc(db(B), 'restaurantPanel', 'x')));
});
test('ataque: hacerse admin', async () => {
  await assertFails(setDoc(doc(db(B), 'admins', B), { since: 1 }));
});
test('ataque: sin sesión no se lee nada', async () => {
  await assertFails(getDoc(doc(anon(), 'users', A)));
  await assertFails(getDoc(doc(anon(), 'restaurantStats', 'x')));
});

// ------------------------------------------------------------ Preregistro
test('preregistro: apuntarse', async () => {
  await assertSucceeds(setDoc(doc(anon(), 'preregistrations', 'a@example.com'), { email: 'a@example.com', city: 'Madrid', device: 'android', lang: 'es', source: '', consent: true, at: serverTimestamp() }));
});
test('ataque: leer la lista de preregistro', async () => {
  await assertFails(getDoc(doc(anon(), 'preregistrations', 'a@example.com')));
});
test('ataque: preregistro sin consentimiento', async () => {
  await assertFails(setDoc(doc(anon(), 'preregistrations', 'b@example.com'), { email: 'b@example.com', city: '', device: '', lang: '', source: '', consent: false, at: serverTimestamp() }));
});

// ------------------------------------------------------------ Borrado de cuenta
test('borrado: dejar la petición con el estado real del email', async () => {
  await assertSucceeds(setDoc(doc(db(B, tok('bob@example.com', true)), 'deletionRequests', B), { verified: true, at: serverTimestamp() }));
  await assertSucceeds(setDoc(doc(db(C, tok('carol@example.com', false)), 'deletionRequests', C), { verified: false, at: serverTimestamp() }));
});
test('ataque: decir que estaba verificado sin estarlo', async () => {
  await assertFails(setDoc(doc(db(C, tok('carol@example.com', false)), 'deletionRequests', C), { verified: true, at: serverTimestamp() }));
});
test('ataque: pedir el borrado de otra persona', async () => {
  await assertFails(setDoc(doc(db(B), 'deletionRequests', A), { verified: true, at: serverTimestamp() }));
});
test('ataque: inventar notas anónimas', async () => {
  await assertFails(addDoc(collection(db(B), 'anonRatings'), { osmId: 'ov/1', scores: { comida: 5 } }));
});

// ------------------------------------------------------------ Altas de la comunidad
test('altas: cualquiera con sesión las lee', async () => {
  await assertSucceeds(getDoc(doc(db(B), 'communityPlaces', 'chalaco-madrid')));
});
test('ataque: inventar un alta de la comunidad', async () => {
  await assertFails(setDoc(doc(db(B), 'communityPlaces', 'falso-madrid'), { name: 'Falso', words: ['falso'] }));
});

// ------------------------------------------------------------ Altas desde la web
const opening = (o = {}) => ({ name: 'Chalaco', address: 'Calle de Salustiano Olózaga 1', city: 'Madrid', cuisine: 'Peruana', opening: '2027-01-15', role: 'owner', web: '', email: 'hola@example.com', source: '', consent: true, at: serverTimestamp(), ...o });
test('alta web: enviar un restaurante', async () => {
  await assertSucceeds(addDoc(collection(anon(), 'openings'), opening()));
});
test('ataque: leer las altas de la web', async () => {
  await assertFails(getDoc(doc(anon(), 'openings', 'x')));
});
test('ataque: alta web con campos inventados o sin consentimiento', async () => {
  await assertFails(addDoc(collection(anon(), 'openings'), opening({ approved: true })));
  await assertFails(addDoc(collection(anon(), 'openings'), opening({ consent: false })));
  await assertFails(addDoc(collection(anon(), 'openings'), opening({ name: 'x'.repeat(121) })));
});

// ------------------------------------------------------------ Panel: altas y preregistros
const seedReview = async () => env.withSecurityRulesDisabled(async (ctx) => {
  const f = ctx.firestore();
  await setDoc(doc(f, 'admins', C), { since: 1 });
  await setDoc(doc(f, 'openings', 'O1'), { name: 'Chalaco', status: 'pending' });
  await setDoc(doc(f, 'preregistrations', 'ana@example.com'), { email: 'ana@example.com', consent: true });
});
test('panel: el administrador lee y aprueba altas', async () => {
  await seedReview();
  await assertSucceeds(getDoc(doc(db(C), 'openings', 'O1')));
  await assertSucceeds(updateDoc(doc(db(C), 'openings', 'O1'), { status: 'approved', reviewedAt: serverTimestamp() }));
});
test('panel: el administrador marca un preregistro como invitado', async () => {
  await seedReview();
  await assertSucceeds(updateDoc(doc(db(C), 'preregistrations', 'ana@example.com'), { status: 'invited', invitedAt: serverTimestamp() }));
});
test('ataque: un usuario normal lee preregistros o aprueba altas', async () => {
  await seedReview();
  await assertFails(getDoc(doc(db(B), 'preregistrations', 'ana@example.com')));
  await assertFails(updateDoc(doc(db(B), 'openings', 'O1'), { status: 'approved' }));
});
test('ataque: el administrador cambia el nombre de un alta', async () => {
  await seedReview();
  await assertFails(updateDoc(doc(db(C), 'openings', 'O1'), { name: 'Otro', status: 'approved' }));
});

// ------------------------------------------------------------ Medición web
const pv = (o = {}) => ({ t: 'pv', path: '/', dev: 'm', lang: 'es-ES', tz: 'Europe/Madrid', at: serverTimestamp(), fresh: true, ref: 'google.com', src: '', med: '', camp: '', label: '', ...o });
test('web: guardar una visita anónima', async () => {
  await assertSucceeds(addDoc(collection(anon(), 'webEvents'), pv()));
});
test('ataque: leer visitas o meter datos de más', async () => {
  await assertFails(getDoc(doc(anon(), 'webEvents', 'x')));
  await assertFails(addDoc(collection(anon(), 'webEvents'), pv({ email: 'a@b.c' })));
  await assertFails(addDoc(collection(anon(), 'webEvents'), pv({ t: 'otro' })));
});

// ------------------------------------------------------------ Bloquear y denunciar
const report = (uid, extra = {}) => ({ uid, target: A, reason: 'spam', note: 'Me manda publicidad', status: 'pending', at: serverTimestamp(), ...extra });
test('denuncias: cualquiera con sesión denuncia a otro usuario', async () => {
  await assertSucceeds(addDoc(collection(db(B), 'reports'), report(B)));
});
test('ataque: denunciar en nombre de otro, a uno mismo o ya revisada', async () => {
  await assertFails(addDoc(collection(db(B), 'reports'), report(C)));
  await assertFails(addDoc(collection(db(B), 'reports'), report(B, { target: B })));
  await assertFails(addDoc(collection(db(B), 'reports'), report(B, { status: 'reviewed' })));
  await assertFails(addDoc(collection(db(B), 'reports'), report(B, { reason: 'odio' })));
});
test('ataque: leer denuncias sin ser administrador', async () => {
  await assertFails(getDoc(doc(db(B), 'reports', 'x')));
});
test('bloqueo: quien te ha bloqueado no puede pedirte amistad ni dejarte avisos', async () => {
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'users', 'frank', 'private', 'blocks'), { uids: [C] }));
  const [u1, u2] = [C, 'frank'].sort();
  await assertFails(setDoc(doc(db(C), 'friendships', `${u1}_${u2}`), { users: [u1, u2], requester: C, status: 'pending', createdAt: serverTimestamp() }));
  await assertFails(addDoc(collection(db(C), 'users', 'frank', 'notifications'), { type: 'friend_request', title: 'Hola', body: '', link: '', from: C, read: false, at: serverTimestamp() }));
});
test('bloqueo: guardar tu propia lista de bloqueados', async () => {
  await assertSucceeds(setDoc(doc(db(B), 'users', B, 'private', 'blocks'), { uids: [A] }, { merge: true }));
  await assertFails(setDoc(doc(db(B), 'users', A, 'private', 'blocks'), { uids: [] }));
});

// ------------------------------------------------ Eliminar amigo con duelo en marcha
test('duelo de dos: cualquiera de los dos puede eliminarlo', async () => {
  await seedDuel({ memberIds: [A, B], members: { [A]: 'Alice', [B]: 'Bob' } });
  await assertSucceeds(deleteDoc(doc(db(B), 'lists', 'D1')));
});
test('ataque: un participante borra un duelo de tres que no ha creado', async () => {
  await seedDuel();
  await assertFails(deleteDoc(doc(db(B), 'lists', 'D1')));
});

// ------------------------------------------------------------ Enlaces de socios
test('socios: cualquiera lee la configuración; solo el administrador la cambia', async () => {
  await assertSucceeds(getDoc(doc(anon(), 'affiliates', 'config')));
  await assertFails(setDoc(doc(db(B), 'affiliates', 'config'), { delivery: [] }));
});

// Diagnóstico temporal: cómo pasan las reglas a minúsculas las letras no ASCII (Å, Ñ, É).
test('diagnóstico: alias con letras no ASCII', async () => {
  for (const [label, lower] of [
    ['unicode', (s) => s.toLowerCase()],
    ['ascii', (s) => s.replace(/[A-Z]/g, (c) => c.toLowerCase())],
  ]) {
    await env.withSecurityRulesDisabled(async (ctx) => { await deleteDoc(doc(ctx.firestore(), 'users', C)); });
    const alias = 'Mikael Ågren Bayat';
    const key = lower(alias);
    const d = db(C);
    const batch = writeBatch(d);
    batch.set(doc(d, 'users', C), profile(alias, { aliasLower: key }), { merge: true });
    batch.set(doc(d, 'aliasIndex', key), { uid: C });
    let ok = true;
    try { await batch.commit(); } catch { ok = false; }
    console.log(`DIAG-ALIAS ${label}: ${ok ? 'PASA' : 'RECHAZADO'}`);
    await env.withSecurityRulesDisabled(async (ctx) => { await deleteDoc(doc(ctx.firestore(), 'aliasIndex', key)); });
  }
});
