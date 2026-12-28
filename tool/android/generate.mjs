// Genera el proyecto Android (TWA) de DuelsEat a partir del manifest de la web.
// Uso: node generate.mjs <carpeta> <versionCode>
import { TwaManifest, TwaGenerator, ConsoleLog } from '@bubblewrap/core';

const [dir, code] = process.argv.slice(2);
const url = new URL('https://app.duelseat.com/manifest.json');
const web = await (await fetch(url)).json();
const m = TwaManifest.fromWebManifestJson(url, web);
Object.assign(m, {
  packageId: 'app.duelseat',
  host: 'app.duelseat.com',
  name: 'DuelsEat',
  launcherName: 'DuelsEat',
  startUrl: '/',
  appVersionCode: Number(code),
  appVersionName: `1.0.${code}`,
  enableNotifications: true,
  fallbackType: 'customtabs',
  orientation: 'portrait',
  minSdkVersion: 24,
  signingKey: { path: './upload.jks', alias: 'upload' },
});
const errs = m.validate?.();
if (errs) { console.error(errs); process.exit(1); }
await new TwaGenerator().createTwaProject(dir, m, new ConsoleLog('twa'));
console.log('Proyecto generado:', m.packageId, m.appVersionName);
