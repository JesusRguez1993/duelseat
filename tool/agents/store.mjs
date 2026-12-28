// Capturas para la ficha de Google Play: entra en la app de PRUEBA como Bot1 (con los datos
// ficticios de "seed.mjs" en modo STORE) y fotografía las pantallas principales a 1080×2160.
// Nunca se fotografía la pantalla de entrar (saldría el email).
import fs from 'node:fs';
import { chromium, devices } from 'playwright';

const URL = process.env.APP_URL || 'https://duelseat-dev.web.app';
const base = (process.env.ADMIN_EMAILS || '').split(/[,\s]+/)[0] || '';
const [local, domain] = base.split('@');
fs.mkdirSync('store', { recursive: true });
const done = [];

const browser = await chromium.launch();
const ctx = await browser.newContext({
  ...devices['Pixel 7'],
  viewport: { width: 360, height: 720 }, screen: { width: 360, height: 720 }, deviceScaleFactor: 3,
  locale: 'es-ES', timezoneId: 'Europe/Madrid',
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
const shot = async (name) => { await wait(1500); await page.screenshot({ path: `store/${name}.png` }); done.push(name); };
const step = async (name, fn) => {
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

await step('Inicio', async () => { await shot('01-inicio'); });
await step('Duelos', async () => { await tap('Duelos'); await shot('02-duelos'); });
await step('Resultado del duelo', async () => {
  await tap('Duelo de tapas'); await wait(2500); await shot('03-duelo');
  const r = page.getByRole('button', { name: /resultado|Ver la historia|historia/i }).first();
  if (await r.count()) { await r.click(); await wait(3500); await shot('04-historia'); await back(); }
  await back();
});
await step('Lista compartida', async () => { await tap('Inicio'); await tap('Mis sitios'); await tap('Cenas con amigos'); await wait(2500); await shot('05-lista'); await back(); });
await step('Mis sitios', async () => { await tap('Mis sitios'); await shot('06-mis-sitios'); });
await step('Terrazas al sol', async () => { await tap('Inicio'); await tap('Terrazas al sol'); await wait(6000); await shot('07-terrazas'); await back(); });
await step('Explorar', async () => { await tap('Inicio'); await tap('Explorar'); await wait(6000); await shot('08-explorar'); await back(); });
await step('Mis stats', async () => { await tap('Mis stats'); await wait(2500); await shot('09-stats'); });

await browser.close();
console.log(`Capturas: ${done.join(', ')}`);
