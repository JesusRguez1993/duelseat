// Tráfico de la web pública (duelseat.com) para el panel de administración.
//
// 1. Agrega los eventos anónimos de webEvents (sin cookies ni identificadores, ver site/m.js):
//    visitas, sesiones, páginas, procedencia, campañas, dispositivo, país aproximado (por zona
//    horaria), idioma, clics y conversiones (preregistro y altas de restaurantes).
// 2. Si la cuenta de servicio tiene acceso a Google Search Console, trae impresiones, clics,
//    CTR y posición por día, búsqueda, página, país y dispositivo.
// Escribe stats/web (solo administradores) y borra los eventos de más de 120 días.
//
// Uso: GOOGLE_APPLICATION_CREDENTIALS=sa.json PROJECT_ID=duelseat-dev node web.mjs
//      GSC_SITE=sc-domain:duelseat.com (opcional)
import fs from 'node:fs';
import crypto from 'node:crypto';
import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getFirestore, Timestamp, FieldValue } from 'firebase-admin/firestore';

const PROJECT_ID = process.env.PROJECT_ID;
const GSC_SITE = process.env.GSC_SITE || 'sc-domain:duelseat.com';
const db = getFirestore(initializeApp({ credential: applicationDefault(), projectId: PROJECT_ID }));

const DAY = 86400000;
const now = new Date();
const dayKey = (d) => new Date(d.getTime() + 3600000).toISOString().slice(0, 10); // hora de Madrid (aprox.)

// País aproximado a partir de la zona horaria del navegador (no usamos IP).
const TZ = {
  'Europe/Madrid': 'España', 'Atlantic/Canary': 'España', 'Africa/Ceuta': 'España',
  'Europe/Lisbon': 'Portugal', 'Europe/Paris': 'Francia', 'Europe/London': 'Reino Unido', 'Europe/Dublin': 'Irlanda',
  'Europe/Berlin': 'Alemania', 'Europe/Rome': 'Italia', 'Europe/Amsterdam': 'Países Bajos', 'Europe/Brussels': 'Bélgica',
  'Europe/Zurich': 'Suiza', 'Europe/Vienna': 'Austria', 'Europe/Stockholm': 'Suecia', 'Europe/Oslo': 'Noruega',
  'Europe/Copenhagen': 'Dinamarca', 'Europe/Warsaw': 'Polonia', 'Europe/Prague': 'Chequia', 'Europe/Athens': 'Grecia',
  'Europe/Bucharest': 'Rumanía', 'Europe/Kiev': 'Ucrania', 'Europe/Kyiv': 'Ucrania', 'Europe/Moscow': 'Rusia',
  'America/Mexico_City': 'México', 'America/Bogota': 'Colombia', 'America/Argentina/Buenos_Aires': 'Argentina',
  'America/Santiago': 'Chile', 'America/Lima': 'Perú', 'America/Caracas': 'Venezuela', 'America/Montevideo': 'Uruguay',
  'America/New_York': 'Estados Unidos', 'America/Chicago': 'Estados Unidos', 'America/Denver': 'Estados Unidos',
  'America/Los_Angeles': 'Estados Unidos', 'America/Sao_Paulo': 'Brasil', 'Africa/Casablanca': 'Marruecos',
};
const country = (tz) => TZ[tz] || (tz ? `Otro (${tz.split('/')[0]})` : 'Desconocido');

// Fuente de la visita: campaña > buscador > red social > otra web > directo.
const SEARCH = /(^|\.)(google|bing|duckduckgo|yahoo|ecosia|qwant|yandex|baidu|startpage|brave)\./;
const SOCIAL = /(^|\.)(facebook|instagram|t\.co|twitter|x\.com|linkedin|lnkd|tiktok|youtube|reddit|pinterest|whatsapp|telegram|bsky|threads)/;
function channel(e) {
  if (e.src) return { ch: 'Campaña', name: e.src };
  const r = e.ref || '';
  if (!r) return { ch: 'Directo', name: 'Directo' };
  if (SEARCH.test(r)) return { ch: 'Buscadores', name: r };
  if (SOCIAL.test(r)) return { ch: 'Redes sociales', name: r };
  if (/chatgpt|openai|perplexity|claude\.ai|gemini|copilot/.test(r)) return { ch: 'Asistentes de IA', name: r };
  return { ch: 'Otras webs', name: r };
}

const inc = (m, k, n = 1) => m.set(k, (m.get(k) || 0) + n);
const top = (m, n = 15) => [...m].sort((a, b) => b[1] - a[1]).slice(0, n).map(([k, v]) => ({ k, v }));

// ------------------------------------------------------------------ Eventos propios
const since = new Date(now.getTime() - 90 * DAY);
const snap = await db.collection('webEvents').where('at', '>=', Timestamp.fromDate(since)).get();
const days = new Map(); // día → { pv, ses, clicks, conv }
for (let i = 89; i >= 0; i--) days.set(dayKey(new Date(now.getTime() - i * DAY)), { pv: 0, ses: 0, clicks: 0, conv: 0 });
const w30 = now.getTime() - 30 * DAY;
const pages = new Map(), entries = new Map(), chans = new Map(), refs = new Map(), camps = new Map();
const devs = new Map(), countries = new Map(), langs = new Map(), clicks = new Map(), convs = new Map(), convPage = new Map();
let pv30 = 0, ses30 = 0;
for (const d of snap.docs) {
  const e = d.data();
  const at = e.at?.toDate?.();
  if (!at) continue;
  const day = days.get(dayKey(at));
  const recent = at.getTime() >= w30;
  if (e.t === 'pv') {
    if (day) { day.pv++; if (e.fresh) day.ses++; }
    if (!recent) continue;
    pv30++;
    inc(pages, e.path || '/');
    if (e.fresh) {
      ses30++;
      inc(entries, e.path || '/');
      const c = channel(e);
      inc(chans, c.ch);
      if (c.ch !== 'Directo') inc(refs, c.name);
      if (e.src) inc(camps, [e.src, e.med, e.camp].filter(Boolean).join(' / '));
      inc(devs, e.dev === 'm' ? 'Móvil' : 'Ordenador');
      inc(countries, country(e.tz));
      inc(langs, (e.lang || '?').slice(0, 2));
    }
  } else if (e.t === 'click') {
    if (day) day.clicks++;
    if (recent && e.label) inc(clicks, `${e.label} · ${e.path}`);
  } else if (e.t === 'conv') {
    if (day) day.conv++;
    if (recent) { inc(convs, e.label || '?'); inc(convPage, e.path || '/'); }
  }
}
const series = [...days].map(([day, v]) => ({ day, ...v }));
const convTotal = [...convs.values()].reduce((a, b) => a + b, 0);
const own = {
  pageviews30: pv30, sessions30: ses30, pagesPerSession: ses30 ? +(pv30 / ses30).toFixed(2) : 0,
  conversions30: convTotal, conversionRate: ses30 ? +(convTotal / ses30).toFixed(4) : 0,
  series, pages: top(pages, 20), entries: top(entries, 15), channels: top(chans, 8), referrers: top(refs, 15),
  campaigns: top(camps, 10), devices: top(devs, 3), countries: top(countries, 12), langs: top(langs, 8),
  clicks: top(clicks, 15), conversions: top(convs, 5), conversionPages: top(convPage, 8),
};
console.log(`Web: ${pv30} páginas vistas y ${ses30} sesiones en 30 días; ${convTotal} conversiones`);

// Limpieza: los eventos sueltos solo hacen falta para el agregado.
const old = await db.collection('webEvents').where('at', '<', Timestamp.fromDate(new Date(now.getTime() - 120 * DAY))).limit(5000).get();
for (let i = 0; i < old.docs.length; i += 400) {
  const b = db.batch();
  for (const d of old.docs.slice(i, i + 400)) b.delete(d.ref);
  await b.commit();
}
if (old.size) console.log(`Eventos antiguos borrados: ${old.size}`);

// ------------------------------------------------------------------ Search Console
async function token() {
  // Preferimos la cuenta de Jesús (OAuth, igual que en Now Aurora): Search Console no deja
  // añadir cuentas de servicio como usuarios ("correo no encontrado").
  const { GSC_CLIENT_ID: id, GSC_CLIENT_SECRET: secret, GSC_REFRESH_TOKEN: refresh } = process.env;
  if (id && secret && refresh) {
    const r = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'refresh_token', refresh_token: refresh, client_id: id, client_secret: secret }),
    });
    if (!r.ok) { const e = new Error(`token OAuth ${r.status}`); e.status = 401; e.email = 'la cuenta de Google de los secretos GSC_*'; throw e; }
    return { token: (await r.json()).access_token, email: 'tu cuenta de Google' };
  }
  const sa = JSON.parse(fs.readFileSync(process.env.GOOGLE_APPLICATION_CREDENTIALS, 'utf8'));
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const iat = Math.floor(Date.now() / 1000);
  const unsigned = `${b64({ alg: 'RS256', typ: 'JWT' })}.${b64({
    iss: sa.client_email, scope: 'https://www.googleapis.com/auth/webmasters.readonly',
    aud: 'https://oauth2.googleapis.com/token', iat, exp: iat + 3600,
  })}`;
  const sig = crypto.createSign('RSA-SHA256').update(unsigned).sign(sa.private_key, 'base64url');
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${unsigned}.${sig}` }),
  });
  if (!r.ok) throw new Error(`token ${r.status}`);
  return { token: (await r.json()).access_token, email: sa.client_email };
}

let gsc = { ok: false };
try {
  const { token: tk, email } = await token();
  const ymd = (d) => d.toISOString().slice(0, 10);
  const end = new Date(now.getTime() - 2 * DAY), start = new Date(end.getTime() - 89 * DAY);
  const q = async (dimensions, rowLimit = 50, from = start) => {
    const r = await fetch(`https://searchconsole.googleapis.com/webmasters/v3/sites/${encodeURIComponent(GSC_SITE)}/searchAnalytics/query`, {
      method: 'POST', headers: { authorization: `Bearer ${tk}`, 'content-type': 'application/json' },
      body: JSON.stringify({ startDate: ymd(from), endDate: ymd(end), dimensions, rowLimit }),
    });
    if (!r.ok) {
      const t = await r.text();
      const err = new Error(`Search Console ${r.status}`);
      err.status = r.status; err.body = t.slice(0, 300); err.email = email;
      throw err;
    }
    return (await r.json()).rows || [];
  };
  const last28 = new Date(end.getTime() - 27 * DAY);
  const row = (r) => ({ k: r.keys?.[0] ?? '', clicks: r.clicks, imp: r.impressions, ctr: +(r.ctr || 0).toFixed(4), pos: +(r.position || 0).toFixed(1) });
  const [byDay, byQuery, byPage, byCountry, byDevice] = await Promise.all([
    q(['date'], 100), q(['query'], 50, last28), q(['page'], 50, last28), q(['country'], 15, last28), q(['device'], 5, last28),
  ]);
  const tot = byDay.filter((r) => r.keys[0] >= ymd(last28)).reduce((a, r) => ({ clicks: a.clicks + r.clicks, imp: a.imp + r.impressions }), { clicks: 0, imp: 0 });
  gsc = {
    ok: true, site: GSC_SITE, until: ymd(end), clicks28: tot.clicks, impressions28: tot.imp,
    ctr28: tot.imp ? +(tot.clicks / tot.imp).toFixed(4) : 0,
    series: byDay.map((r) => ({ day: r.keys[0], clicks: r.clicks, imp: r.impressions, pos: +(r.position || 0).toFixed(1) })),
    queries: byQuery.map(row), pages: byPage.map(row), countries: byCountry.map(row), devices: byDevice.map(row),
  };
  console.log(`Search Console: ${tot.imp} impresiones y ${tot.clicks} clics en 28 días`);
} catch (e) {
  gsc = { ok: false, reason: e.status === 403 || e.status === 401
    ? `Sin permiso: añade ${e.email} como usuario (permiso completo o restringido) de ${GSC_SITE} en Search Console.`
    : e.status === 404 ? `La propiedad ${GSC_SITE} no existe todavía en Search Console.`
    : `No se pudo leer Search Console (${e.message}).` };
  console.log(gsc.reason);
}

await db.collection('stats').doc('web').set({ generatedAt: FieldValue.serverTimestamp(), own, gsc });
console.log('stats/web actualizado');
