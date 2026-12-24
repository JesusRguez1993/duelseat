// Prueba de humo de la web: carga la app de prueba en un móvil simulado, mide cuánto
// tarda en pintar, guarda capturas y apunta errores de la consola. No entra con ninguna cuenta.
import fs from 'node:fs';
import { chromium, devices } from 'playwright';

const URL = process.env.APP_URL || 'https://duelseat-dev.web.app';
const out = [];
const browser = await chromium.launch();
for (const [label, dev] of [['Móvil (Pixel 7)', devices['Pixel 7']], ['Ordenador', { viewport: { width: 1280, height: 800 } }]]) {
  const ctx = await browser.newContext({ ...dev, locale: 'es-ES' });
  const page = await ctx.newPage();
  const errors = [];
  page.on('console', (m) => { if (m.type() === 'error') errors.push(m.text().slice(0, 200)); });
  page.on('pageerror', (e) => errors.push(String(e).slice(0, 200)));
  const t0 = Date.now();
  let ms = null;
  try {
    await page.goto(URL, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.waitForSelector('flutter-view, flt-glass-pane', { timeout: 60000 });
    ms = Date.now() - t0;
    await page.waitForTimeout(5000);
  } catch (e) { errors.push(`No cargó: ${String(e).slice(0, 160)}`); }
  const file = `smoke-${label.startsWith('Móvil') ? 'movil' : 'pc'}.png`;
  await page.screenshot({ path: file }).catch(() => {});
  out.push({ label, ms, errors: [...new Set(errors)].slice(0, 8), file });
  await ctx.close();
}
await browser.close();
const L = ['', '## Web (sin entrar)', ''];
for (const o of out) {
  L.push(`- ${o.ms ? '✅' : '❌'} ${o.label}: ${o.ms ? `pinta en ${(o.ms / 1000).toFixed(1)} s` : 'no cargó'}`
    + (o.errors.length ? ` · errores de consola: ${o.errors.join(' | ')}` : ' · sin errores de consola'));
}
fs.appendFileSync('report.md', L.join('\n') + '\n');
console.log(L.join('\n'));
