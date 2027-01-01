// Mapa público de terrazas al sol (duelseat.com/sol/). Sin registro y sin Firestore: lee los
// mismos ficheros públicos que la app (data.duelseat.com, con la caché de Cloudflare delante)
// y calcula la posición del sol en el navegador (algoritmo de la NOAA, igual que la app).
(() => {
  const box = document.getElementById("sol-app");
  if (!box || !window.L) return;
  const BASES = (box.dataset.data || "").split(",").filter(Boolean);
  const APP = box.dataset.app || "https://app.duelseat.com";
  const TZ = "Europe/Madrid";

  // ------------------------------------------------------------ Idioma (ES / EN)
  const q = new URLSearchParams(location.search);
  const LANG = (q.get("lang") || "").toLowerCase();
  const EN = LANG ? LANG.startsWith("en") : !/^es/i.test(navigator.language || "es");
  const T = EN ? {
    title: "Sunny terraces right now", badge: "☀️ Free, no sign-up", lead: "Every terrace in the city, with sun or shade calculated from the buildings around it. Move the time to plan ahead.",
    now: "Now", today: "Today", tomorrow: "Tomorrow", near: "Near me", zoom: "Zoom in to see the terraces",
    loading: "Loading terraces…", none: "No terraces with data here yet", sun: "in the sun", shade: "in the shade",
    until: "Sun until {0}", at: "Shade · sun at {0}", noSun: "No direct sun that day", gone: "No more sun today",
    open: "Save it in DuelsEat", tables: "{0} tables", cta: "Want to know which terrace your friends prefer? Try DuelsEat, it's free.",
    ctaBtn: "Open the app", trees: "Trees nearby", corner: "Corner", umb: "Umbrellas", awn: "Awning", encl: "Enclosure",
    heat: "Heaters", mist: "Misters", how: "How is it calculated?", city: "City", unnamed: "Terrace",
  } : {
    title: "Terrazas al sol ahora", lead: "Todas las terrazas de la ciudad, con el sol y la sombra calculados según los edificios de alrededor. Mueve la hora para planear.",
    now: "Ahora", today: "Hoy", tomorrow: "Mañana", near: "Cerca de mí", zoom: "Acércate para ver las terrazas",
    loading: "Cargando terrazas…", none: "Aún no hay terrazas con datos aquí", sun: "al sol", shade: "a la sombra",
    until: "Sol hasta las {0}", at: "Sombra · sol a las {0}", noSun: "Sin sol directo ese día", gone: "Ya no le da el sol",
    open: "Guárdala en DuelsEat", tables: "{0} mesas", cta: "¿Quieres saber qué terraza prefieren tus amigos? Prueba DuelsEat, es gratis.",
    ctaBtn: "Abrir la app", trees: "Árboles cerca", corner: "Esquina", umb: "Sombrillas", awn: "Toldo", encl: "Cerramiento",
    heat: "Estufas", mist: "Nebulizadores", how: "¿Cómo se calcula?", city: "Ciudad", unnamed: "Terraza",
  };
  const f = (s, ...a) => s.replace(/\{(\d)\}/g, (_, i) => a[+i]);
  const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  for (const el of document.querySelectorAll("[data-t]")) el.textContent = T[el.dataset.t] || el.textContent;
  if (EN) {
    document.documentElement.lang = "en";
    document.title = "Sunny terraces right now: live map · DuelsEat";
    for (const el of document.querySelectorAll("[data-lang]")) el.hidden = el.dataset.lang !== "en";
  }

  // ------------------------------------------------------------ Sol (NOAA)
  const rad = (d) => d * Math.PI / 180, deg = (r) => r * 180 / Math.PI;
  function sunPos(date, lat, lon) {
    const jd = date.getTime() / 86400000 + 2440587.5, jc = (jd - 2451545) / 36525;
    const l = (280.46646 + jc * (36000.76983 + jc * 0.0003032)) % 360;
    const m = 357.52911 + jc * (35999.05029 - 0.0001537 * jc);
    const e = 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc);
    const c = Math.sin(rad(m)) * (1.914602 - jc * (0.004817 + 0.000014 * jc)) + Math.sin(rad(2 * m)) * (0.019993 - 0.000101 * jc) + Math.sin(rad(3 * m)) * 0.000289;
    const om = 125.04 - 1934.136 * jc, app = l + c - 0.00569 - 0.00478 * Math.sin(rad(om));
    const mo = 23 + (26 + (21.448 - jc * (46.815 + jc * (0.00059 - jc * 0.001813))) / 60) / 60;
    const ob = mo + 0.00256 * Math.cos(rad(om)), decl = deg(Math.asin(Math.sin(rad(ob)) * Math.sin(rad(app))));
    const y = Math.tan(rad(ob / 2)) ** 2;
    const eq = 4 * deg(y * Math.sin(2 * rad(l)) - 2 * e * Math.sin(rad(m)) + 4 * e * y * Math.sin(rad(m)) * Math.cos(2 * rad(l)) - 0.5 * y * y * Math.sin(4 * rad(l)) - 1.25 * e * e * Math.sin(2 * rad(m)));
    const min = date.getUTCHours() * 60 + date.getUTCMinutes() + date.getUTCSeconds() / 60;
    const tst = (((min + eq + 4 * lon) % 1440) + 1440) % 1440, ha = tst / 4 >= 0 ? tst / 4 - 180 : tst / 4 + 180;
    const cz = Math.min(1, Math.max(-1, Math.sin(rad(lat)) * Math.sin(rad(decl)) + Math.cos(rad(lat)) * Math.cos(rad(decl)) * Math.cos(rad(ha))));
    const zen = deg(Math.acos(cz)), den = Math.cos(rad(lat)) * Math.sin(rad(zen));
    let az = 180;
    if (Math.abs(den) > 1e-9) {
      const a = deg(Math.acos(Math.min(1, Math.max(-1, (Math.sin(rad(lat)) * Math.cos(rad(zen)) - Math.sin(rad(decl))) / den))));
      az = ha > 0 ? (a + 180) % 360 : (540 - a) % 360;
    }
    return [az, 90 - zen];
  }
  const sunny = (h, lat, lon, d) => { const [az, el] = sunPos(d, lat, lon); return el > 0 && el > (h.length ? h[Math.round(az) % 360] / 2 : 0); };

  // ------------------------------------------------------------ Hora de Madrid
  const fmt = new Intl.DateTimeFormat("en-GB", { timeZone: TZ, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
  const parts = (d) => Object.fromEntries(fmt.formatToParts(d).filter((p) => p.type !== "literal").map((p) => [p.type, +p.value]));
  function madrid(y, mo, d, h, mi) { // fecha y hora de Madrid -> Date
    const guess = Date.UTC(y, mo - 1, d, h, mi), p = parts(new Date(guess));
    return new Date(guess - (Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute) - guess));
  }
  const hhmm = (d) => { const p = parts(d); return String(p.hour).padStart(2, "0") + ":" + String(p.minute).padStart(2, "0"); };
  const nowP = parts(new Date());
  let dayOffset = 0, minutes = Math.min(22 * 60, Math.max(7 * 60, nowP.hour * 60 + nowP.minute));
  // ?hora=13:30 (o ?time=) abre el mapa a esa hora; ?dia=manana (o ?day=tomorrow) mañana.
  const qt = /^(\d{1,2}):(\d{2})$/.exec(q.get("hora") || q.get("time") || "");
  if (qt) minutes = Math.min(22 * 60, Math.max(7 * 60, +qt[1] * 60 + +qt[2]));
  if (/^(manana|mañana|tomorrow)$/i.test(q.get("dia") || q.get("day") || "")) dayOffset = 1;
  const at = () => { const base = madrid(nowP.year, nowP.month, nowP.day, 12, 0); const d = parts(new Date(base.getTime() + dayOffset * 86400000)); return madrid(d.year, d.month, d.day, Math.floor(minutes / 60), minutes % 60); };
  function intervals(t, when) {
    const p = parts(when), out = []; let start = null;
    for (let m = 6 * 60; m <= 22 * 60; m += 5) {
      const d = madrid(p.year, p.month, p.day, Math.floor(m / 60), m % 60), s = t.eff.length ? sunny(t.eff, t.lat, t.lng, d) : false;
      if (s && !start) start = d;
      if (!s && start) { out.push([start, d]); start = null; }
    }
    if (start) out.push([start, madrid(p.year, p.month, p.day, 22, 0)]);
    return out;
  }
  function summary(iv, when) {
    for (const [a, b] of iv) if (when >= a && when < b) return [f(T.until, hhmm(b)), true];
    for (const [a] of iv) if (a > when) return [f(T.at, hhmm(a)), false];
    return [iv.length ? T.gone : T.noSun, false];
  }

  // ------------------------------------------------------------ Datos
  const b64 = (s) => { const bin = atob(s), a = new Array(bin.length); for (let i = 0; i < bin.length; i++) a[i] = bin.charCodeAt(i); return a; };
  let base = BASES[0], meta = null;
  async function getJSON(path) {
    for (const b of [base, ...BASES.filter((x) => x !== base)]) {
      try { const r = await fetch(b + path); if (r.ok) { base = b; return await r.json(); } } catch (_) {}
    }
    return null;
  }
  const tiles = new Map();
  function tile(x, y) {
    const k = x + "_" + y;
    if (!tiles.has(k)) tiles.set(k, getJSON(`/sun/${meta.version}/t/${k}.json`).then((m) => (m && m.p || []).filter((r) => Array.isArray(r) && r.length >= 12 && r[13] !== 1 && (String(r[1]).trim() || String(r[6]).trim())).map((r) => {
      const h = b64(String(r[4])), h2 = r[15] ? b64(String(r[15])) : [];
      return { id: r[0], name: String(r[1]).trim(), lat: +r[2], lng: +r[3], addr: String(r[6] || ""), tables: +r[7] || 0, eq: String(r[12] || ""),
        trees: !!(r[14] || r[16]), corner: h2.length === h.length && h2.length > 0,
        eff: h2.length === h.length && h2.length ? h.map((v, i) => Math.min(v, h2[i])) : h };
    })).catch(() => { tiles.delete(k); return []; }));
    return tiles.get(k);
  }

  // ------------------------------------------------------------ Mapa
  const CITIES = [["Madrid", 40.4203, -3.7035], ["Barcelona", 41.3851, 2.1734], ["Valencia", 39.4740, -0.3760], ["Sevilla", 37.3891, -5.9945],
    ["Málaga", 36.7205, -4.4200], ["Zaragoza", 41.6520, -0.8800], ["Granada", 37.1760, -3.5990], ["Huelva", 37.2585, -6.9500]];
  const start = (() => { const c = CITIES.find((c) => c[0].toLowerCase() === (q.get("ciudad") || q.get("city") || "").toLowerCase()) || CITIES[0]; return [c[1], c[2]]; })();
  const map = L.map("sol-map", { preferCanvas: true, zoomControl: true }).setView(start, 16);
  // Teselas oficiales de OpenStreetMap (con su atribución, como pide su política de uso).
  L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
    maxZoom: 19,
    attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
  }).addTo(map);
  const layer = L.layerGroup().addTo(map);
  const status = document.getElementById("sol-status");
  const sel = document.getElementById("sol-city");
  sel.innerHTML = CITIES.map((c, i) => `<option value="${i}">${c[0]}</option>`).join("");
  sel.addEventListener("change", () => { const c = CITIES[+sel.value]; map.setView([c[1], c[2]], 16); });

  let shown = [];
  function paint() {
    const when = at();
    layer.clearLayers();
    let s = 0;
    for (const t of shown) {
      const on = t.eff.length ? sunny(t.eff, t.lat, t.lng, when) : false;
      if (on) s++;
      L.circleMarker([t.lat, t.lng], { radius: map.getZoom() >= 17 ? 8 : 6, weight: 1.5, color: on ? "#8a5a00" : "#4b3f55",
        fillColor: on ? "#ffc23d" : "#9b91a6", fillOpacity: on ? 0.95 : 0.7 }).on("click", (ev) => popup(t, ev.latlng)).addTo(layer);
    }
    status.textContent = shown.length ? `☀️ ${s} ${T.sun} · 🌥️ ${shown.length - s} ${T.shade}` : status.dataset.msg || "";
  }
  function popup(t, ll) {
    const when = at(), iv = intervals(t, when), [txt, on] = summary(iv, when);
    const eq = [t.eq.includes("S") && "⛱️ " + T.umb, t.eq.includes("T") && "🎪 " + T.awn, t.eq.includes("C") && "🏠 " + T.encl,
      t.eq.includes("E") && "🔥 " + T.heat, t.eq.includes("N") && "💦 " + T.mist, t.trees && "🌳 " + T.trees, t.corner && "↱ " + T.corner].filter(Boolean);
    const bar = iv.map(([a, b]) => { const p = parts(a), pb = parts(b); const l = ((p.hour * 60 + p.minute) - 360) / 960 * 100, w = ((pb.hour * 60 + pb.minute) - (p.hour * 60 + p.minute)) / 960 * 100; return `<i style="left:${l}%;width:${w}%"></i>`; }).join("");
    const title = t.name || (t.addr ? t.addr : T.unnamed);
    L.popup({ maxWidth: 280 }).setLatLng(ll).setContent(
      `<div class="sol-pop"><b>${esc(title)}</b>${t.name && t.addr ? `<small>${esc(t.addr)}</small>` : ""}
       <div class="sol-sum ${on ? "on" : ""}">${on ? "☀️" : "🌥️"} ${esc(txt)}</div>
       <div class="sol-bar">${bar}</div><div class="sol-ticks"><span>06</span><span>14</span><span>22</span></div>
       ${eq.length ? `<div class="sol-eq">${eq.map(esc).join(" · ")}</div>` : ""}
       ${t.tables ? `<small>${f(T.tables, t.tables)}</small>` : ""}
       <a class="btn small" href="${APP}" target="_blank" rel="noopener">${esc(T.open)}</a></div>`).openOn(map);
  }

  let seq = 0;
  async function load() {
    const my = ++seq;
    if (!meta) meta = await getJSON("/sun/latest.json");
    if (!meta) { status.dataset.msg = T.none; shown = []; paint(); return; }
    const tl = meta.tile || 0.02, b = map.getBounds();
    const xs = [Math.floor(b.getWest() / tl), Math.floor(b.getEast() / tl)], ys = [Math.floor(b.getSouth() / tl), Math.floor(b.getNorth() / tl)];
    const n = (xs[1] - xs[0] + 1) * (ys[1] - ys[0] + 1);
    if (map.getZoom() < 14 || n > 16) { status.dataset.msg = T.zoom; shown = []; paint(); return; }
    status.dataset.msg = T.loading; if (!shown.length) paint();
    const lists = await Promise.all(Array.from({ length: n }, (_, i) => tile(xs[0] + (i % (xs[1] - xs[0] + 1)), ys[0] + Math.floor(i / (xs[1] - xs[0] + 1)))));
    if (my !== seq) return;
    const all = lists.flat();
    shown = all.filter((t) => b.pad(0.1).contains([t.lat, t.lng]));
    status.dataset.msg = all.length ? "" : T.none;
    paint();
  }
  map.on("moveend", load);

  // ------------------------------------------------------------ Controles de hora
  const slider = document.getElementById("sol-time"), label = document.getElementById("sol-label");
  const showTime = () => { label.textContent = (dayOffset ? T.tomorrow : T.today) + " · " + String(Math.floor(minutes / 60)).padStart(2, "0") + ":" + String(minutes % 60).padStart(2, "0"); };
  slider.value = minutes;
  slider.addEventListener("input", () => { minutes = +slider.value; showTime(); paint(); });
  for (const btn of box.querySelectorAll("[data-day]")) btn.addEventListener("click", () => {
    dayOffset = +btn.dataset.day;
    box.querySelectorAll("[data-day]").forEach((b) => b.classList.toggle("on", b === btn));
    showTime(); paint();
  });
  document.getElementById("sol-now").addEventListener("click", () => {
    const p = parts(new Date()); dayOffset = 0; minutes = Math.min(22 * 60, Math.max(7 * 60, p.hour * 60 + p.minute)); slider.value = minutes;
    box.querySelectorAll("[data-day]").forEach((b) => b.classList.toggle("on", b.dataset.day === "0"));
    showTime(); paint();
  });
  document.getElementById("sol-near").addEventListener("click", () => {
    navigator.geolocation?.getCurrentPosition((p) => map.setView([p.coords.latitude, p.coords.longitude], 17), () => {}, { timeout: 8000 });
  });
  box.querySelectorAll("[data-day]").forEach((b) => b.classList.toggle("on", +b.dataset.day === dayOffset));
  showTime();
  load();
})();
