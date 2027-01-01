// Agente de pantalla: entra en la app de prueba como Bot1 y la usa como una persona
// (pulsar, escribir, cambiar de pestaña). Activa la accesibilidad de Flutter para poder
// encontrar los botones por su texto. Guarda capturas y añade el resultado a report.md.
import fs from 'node:fs';
import { chromium, devices } from 'playwright';

const URL = process.env.APP_URL || 'https://duelseat-dev.web.app';
const base = (process.env.ADMIN_EMAILS || '').split(/[,\s]+/)[0] || '';
const [local, domain] = base.split('@');
const rows = [];
const shots = [];
let page;

async function step(name, fn, { noShot = false } = {}) {
  const t0 = Date.now();
  try {
    const d = await fn();
    rows.push(`- ✅ ${name}${typeof d === 'string' && d ? ` — ${d}` : ''} (${Date.now() - t0} ms)`);
    return true;
  } catch (e) {
    rows.push(`- ❌ ${name} — ${String(e.message || e).split('\n')[0].slice(0, 200)}`);
    // Sin captura en el paso de entrar: saldría el email escrito (el repositorio puede ser público).
    const f = `ui-fallo-${shots.length + 1}.png`;
    // En el paso de entrar se tapan los campos de texto (ahí estaría el email).
    await page?.screenshot({ path: f, mask: noShot ? [page.getByRole('textbox')] : [] }).catch(() => {});
    shots.push(f);
    if (!noShot) await dumpAria(`fallo-${shots.length}`);
    await back();
    return false;
  }
}
// Volver atrás con la flecha de la barra de arriba (Flutter no usa el historial del navegador).
const back = async () => {
  for (let i = 0; i < 3; i++) {
    const b = page.getByRole('button', { name: /Atrás|Back|Cerrar|Close/ });
    if (!(await b.count())) return;
    await b.first().click().catch(() => {});
    await page.waitForTimeout(900);
  }
};
const shot = async (name) => { const f = `ui-${name}.png`; await page.screenshot({ path: f }); shots.push(f); };
const enableA11y = async () => {
  // Flutter pinta en un lienzo; su botón oculto "Enable accessibility" activa el árbol de
  // accesibilidad (hace falta un clic de verdad, no uno simulado por script).
  for (let i = 0; i < 6; i++) {
    if (await page.locator('flt-semantics').count() > 3) return;
    const btn = page.getByRole('button', { name: 'Enable accessibility' });
    if (await btn.count()) await btn.first().click({ force: true }).catch(() => {});
    else await page.locator('flt-semantics-placeholder').click({ force: true }).catch(() => {});
    await page.waitForTimeout(900);
  }
};
// Para depurar: qué ve el lector de pantalla (sin datos personales: se toma antes de escribir).
const dumpAria = async (name) => {
  try {
    const pw = process.env.BOT1_PASSWORD || '\u0000';
    const t = (await page.locator('body').ariaSnapshot()).split('\n')
      // Sin valores de campos de texto ni nada que parezca un email o la contraseña (el informe es público).
      .map((l) => (/textbox/.test(l) ? l.replace(/(textbox(?: "[^"]*")?):.*$/, '$1') : l))
      .filter((l) => !/@/.test(l) && !l.includes(pw))
      .join('\n');
    fs.writeFileSync(`ui-${name}.aria.txt`, t.slice(0, 20000));
  } catch (e) { fs.writeFileSync(`ui-${name}.aria.txt`, String(e)); }
};
const byText = (t) => page.getByRole('button', { name: t }).or(page.locator(`[aria-label*="${t}"]`)).or(page.getByText(t, { exact: false })).first();
const tap = async (t, timeout = 15000) => { const el = byText(t); await el.waitFor({ timeout }); await el.click(); await page.waitForTimeout(900); };
// Flutter pone muchos textos como etiqueta (aria-label) y no como texto: se buscan de las dos formas.
const see = async (t, timeout = 15000) => {
  await page.locator(`[aria-label*="${t}"]`).or(page.getByText(t, { exact: false })).first().waitFor({ timeout });
};

const browser = await chromium.launch();
const ctx = await browser.newContext({ ...devices['Pixel 7'], locale: 'es-ES', permissions: [] });
page = await ctx.newPage();
const errors = [];
page.on('pageerror', (e) => errors.push(String(e).slice(0, 160)));

const okLoad = await step('Abrir la app', async () => {
  await page.goto(URL, { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.waitForSelector('flutter-view, flt-glass-pane', { timeout: 60000 });
  await page.waitForTimeout(2500);
  await enableA11y();
  await shot('arranque');
  await dumpAria('arranque');
  if (await page.locator('flt-semantics').count() <= 3) throw new Error('No se pudo activar la accesibilidad de Flutter');
});
let logged = false;
if (okLoad && local && process.env.BOT1_PASSWORD) {
  logged = await step('Entrar como Bot1 con email y contraseña', async () => {
    await see('Continuar con Google', 30000);
    await shot('login');
    // Flutter escribe en su propio campo oculto: hay que pulsar y teclear, no "rellenar".
    await page.getByRole('textbox', { name: /Email/i }).first().click();
    await page.waitForTimeout(400);
    await page.keyboard.type(`${local}+bot1@${domain}`, { delay: 15 });
    await page.getByRole('textbox', { name: /Contraseña/i }).first().click();
    await page.waitForTimeout(400);
    await page.keyboard.type(process.env.BOT1_PASSWORD, { delay: 15 });
    await page.getByRole('button', { name: 'Entrar', exact: true }).click();
    await page.waitForTimeout(4000);
    await enableA11y();
    // Guía de bienvenida (solo la primera vez): se salta.
    await byText('Saltar').first().click({ timeout: 8000 }).catch(() => {});
    await byText('Entendido').first().click({ timeout: 4000 }).catch(() => {});
    await see('Hola', 30000);
    await enableA11y();
  }, { noShot: true });
}
if (logged) {
  await step('Inicio: saludo, buscador, resumen, Terrazas y Duelos', async () => { await see('¿Dónde comemos hoy?'); await see('Terrazas al sol'); await see('tu media'); await shot('inicio'); });
  await step('Buscar un restaurante sin más (Inicio → Buscar)', async () => {
    await tap('¿Dónde comemos hoy?');
    await page.waitForTimeout(1200);
    await enableA11y();
    await dumpAria('buscar');
    await page.getByRole('textbox', { name: /Nombre del restaurante/ }).click();
    await page.waitForTimeout(400);
    await page.keyboard.type('Casa Lucio Madrid', { delay: 15 });
    await page.keyboard.press('Enter');
    await page.waitForTimeout(5000);
    await shot('buscar');
    await see('Casa Lucio', 15000);
    await back();
  });
  for (const tab of ['Duelos', 'Mis sitios', 'Amigos', 'Mis stats', 'Inicio']) {
    await step(`Pestaña ${tab}`, async () => { await tap(tab); await page.waitForTimeout(1500); await shot(`tab-${tab.replace(/\s/g, '-').toLowerCase()}`); });
  }
  await step('Mis sitios: orden "Cerca" y agrupar', async () => {
    await tap('Mis sitios');
    // Bot1 empieza sin sitios: si está vacío, no hay botones de orden (es lo esperado).
    if (await page.locator('[aria-label*="Nada en"]').or(page.getByText('Nada en', { exact: false })).count()) return 'sin sitios: no hay nada que ordenar';
    await see('Agrupar'); await tap('Agrupar'); await page.waitForTimeout(600); await tap('Por ciudad'); await shot('mis-sitios-agrupado');
  });
  await step('Campana: avisos y "Avisos en el móvil"', async () => {
    await tap('Inicio');
    const bell = page.getByRole('button', { name: /aviso/i }).first();
    await bell.click(); await page.waitForTimeout(1500);
    await see('Avisos'); await shot('avisos');
    await back();
  });
  await step('Terrazas al sol', async () => {
    await tap('Terrazas al sol'); await page.waitForTimeout(3000); await shot('terrazas');
    await back();
  });
}
await browser.close();
const L = ['', '## Pantalla (Bot1 usando la app en un móvil simulado)', '', ...rows,
  errors.length ? `- ⚠️ Errores de la página: ${[...new Set(errors)].slice(0, 5).join(' | ')}` : '- ✅ Sin errores de la página',
  '', `Capturas: ${shots.join(', ')}`];
fs.appendFileSync('report.md', L.join('\n') + '\n');
console.log(L.join('\n'));
