// Capturas para la ficha de Google Play: entra en la app de PRUEBA como Bot1 (con los datos
// ficticios de "seed.mjs" en modo STORE) y fotografía las pantallas principales a 1080×2160.
// Nunca se fotografía la pantalla de entrar (saldría el email).
import fs from 'node:fs';
import { chromium, devices } from 'playwright';

// TOUR=1: capturas de la guía interactiva (sin ?shots=1, que la desactiva).
const TOUR = process.env.TOUR === '1';
const URL = (process.env.APP_URL || 'https://duelseat-dev.web.app') + (TOUR ? '/' : '/?shots=1');
const base = (process.env.ADMIN_EMAILS || '').split(/[,\s]+/)[0] || '';
const [local, domain] = base.split('@');
fs.mkdirSync('store', { recursive: true });
const done = [];
const ONLY = (process.env.ONLY || '').split(',').filter(Boolean);

const browser = await chromium.launch();
const ctx = await browser.newContext({
  ...devices['Pixel 7'],
  viewport: { width: 360, height: 720 }, screen: { width: 360, height: 720 }, deviceScaleFactor: 3,
  colorScheme: 'light', locale: 'es-ES', timezoneId: 'Europe/Madrid',
  geolocation: { latitude: 40.4153, longitude: -3.7035 }, permissions: ['geolocation'],
});
const page = await ctx.newPage();
const wait = (ms) => page.waitForTimeout(ms);
const enableA11y = async () => {
  for (let i = 0; i < 6; i++) {
    if (await page.locator('flt-semantics').count() > 3) return;
    const btn = page.getByRole('button', { name: 'Enable accessibility' });
    if (await btn.count()) await btn.first().click({ force: true }).catch(() => {});
    else await page.locator('flt-semantics-placeholder').click({ force: true }).catch(() => {});
    await wait(900);
  }
};
const byText = (t) => page.getByRole('button', { name: t }).or(page.locator(`[aria-label*="${t}"]`)).or(page.getByText(t, { exact: false })).first();
const tap = async (t, timeout = 15000) => { const el = byText(t); await el.waitFor({ timeout }); await el.click(); await wait(1200); await enableA11y(); };
const back = async () => {
  for (let i = 0; i < 3; i++) {
    const b = page.getByRole('button', { name: /Atrás|Back|Cerrar|Close/ });
    if (!(await b.count())) return;
    await b.first().click().catch(() => {});
    await wait(900);
  }
};
// Pestañas de abajo (cierra antes lo que haya abierto encima).
const nav = async (label) => {
  await back();
  await back();
  const b = page.getByRole('button', { name: new RegExp(`^${label}`) }).last();
  await b.waitFor({ timeout: 15000 });
  await b.click(); await wait(2500); await enableA11y();
};
const shot = async (name) => { await wait(1500); await page.screenshot({ path: `store/${name}.png` }); done.push(name); };
const step = async (name, fn) => {
  if (ONLY.length && !ONLY.includes(name)) return;
  try { await fn(); console.log(`✅ ${name}`); } catch (e) { console.log(`❌ ${name}: ${String(e.message || e).split('\n')[0].slice(0, 160)}`); await back(); }
};

await page.goto(URL, { waitUntil: 'domcontentloaded', timeout: 60000 });
await page.waitForSelector('flutter-view, flt-glass-pane', { timeout: 60000 });
await wait(2500);
await enableA11y();
try {
  await byText('Continuar con Google').waitFor({ timeout: 40000 });
} catch (e) {
  await page.screenshot({ path: 'store/00-debug.png' });
  fs.writeFileSync('store/00-debug.txt', (await page.locator('body').ariaSnapshot().catch((x) => String(x))).slice(0, 8000));
  console.log((await page.locator('body').ariaSnapshot().catch((x) => String(x))).slice(0, 3000));
  throw e;
}
await enableA11y();
await wait(800);
await page.getByRole('textbox', { name: /Email/i }).first().click();
await wait(400);
await page.keyboard.type(`${local}+bot1@${domain}`, { delay: 10 });
await page.getByRole('textbox', { name: /Contraseña/i }).first().click();
await wait(400);
await page.keyboard.type(process.env.BOT1_PASSWORD || '', { delay: 10 });
await page.getByRole('button', { name: 'Entrar', exact: true }).click();
await wait(5000);
await enableA11y();
await byText('Hola').waitFor({ timeout: 30000 });
await wait(3000);

if (TOUR) {
  // Pasos de la guía: en los de "Toca X" se pulsa la pestaña resaltada; en el resto, "Siguiente".
  const taps = { 3: 'Duelos', 5: 'Mis sitios', 7: 'Amigos', 9: 'Inicio' };
  await wait(2500);
  for (let i = 1; i <= 10; i++) {
    await wait(1500);
    await page.screenshot({ path: `store/tour-${String(i).padStart(2, '0')}.png` });
    done.push(`tour-${i}`);
    try {
      if (taps[i]) {
        const b = page.getByRole('button', { name: taps[i], exact: true }).last();
        const box = await b.boundingBox();
        console.log(`paso ${i}: pulso ${taps[i]} en ${Math.round(box.x)},${Math.round(box.y)}`);
        await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
      } else if (i < 10) {
        await page.getByRole('button', { name: 'Siguiente' }).first().click({ timeout: 8000 });
      }
    } catch (e) { console.log(`❌ paso ${i}: ${String(e.message || e).split('\n')[0]}`); }
  }
  console.log(`Capturas: ${done.length}`);
  await browser.close();
  process.exit(0);
}

await wait(6000);
await step('Inicio', async () => { await nav('Duelos'); await nav('Inicio'); await wait(6000); await shot('01-inicio'); });
await step('Resultados', async () => {
  await nav('Duelos'); await wait(3000);
  await tap('Duelo de tapas'); await wait(3000);
  await tap('Ver resultados'); await wait(4000); await shot('04-resultados');
  for (let i = 0; i < 10; i++) { await page.mouse.wheel(0, 500); await wait(400); }
  await wait(1500); await shot('04b-clasificacion');
  const first = page.getByRole('button', { name: /Según los demás/ }).first();
  if (await first.count()) { await first.click(); await wait(2500); }
  for (let i = 0; i < 2; i++) { await page.mouse.wheel(0, 500); await wait(400); }
  await wait(1200); await shot('04c-desplegado');
  for (let i = 0; i < 3; i++) { await page.mouse.wheel(0, 500); await wait(400); }
  await wait(1200); await shot('04d-tarjetas');
  for (let i = 0; i < 20; i++) { await page.mouse.wheel(0, 600); await wait(250); }
  const all = page.getByRole('button', { name: /Todas las notas/ }).first();
  if (await all.count()) { await all.click(); await wait(2500); for (let i = 0; i < 3; i++) { await page.mouse.wheel(0, 500); await wait(400); } await wait(1200); await shot('04e-todas'); }
});
await step('Mis stats', async () => { await nav('Mis stats'); await wait(5000); await shot('11-stats'); });
await step('Explorar', async () => {
  await nav('Inicio'); await tap('Explorar'); await wait(8000); await shot('09-explorar');
  await tap('Sin límite').catch(() => {}); await wait(3000);
  await tap('Cualquiera').catch(() => {}); await wait(1500);
  await page.getByRole('menuitem', { name: /MICHELIN/ }).or(page.getByText('MICHELIN')).last().click().catch(() => {});
  await wait(6000); await shot('10-explorar-michelin');
});

await browser.close();
console.log(`Capturas: ${done.join(', ')}`);
