import { initializeApp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js";
import { getFirestore, collection, addDoc, serverTimestamp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-firestore.js";
import { CONFIG } from "/config.js";
if (!navigator.webdriver && !/bot|crawl|spider|lighthouse|headless/i.test(navigator.userAgent)) {
  const db = getFirestore(initializeApp(CONFIG, "m"));
  const q = new URLSearchParams(location.search);
  let fresh = false;
  try { fresh = !sessionStorage.getItem("de"); sessionStorage.setItem("de", "1"); } catch (_) {}
  let ref = "";
  try { const r = document.referrer ? new URL(document.referrer).hostname : ""; ref = r === location.hostname ? "" : r.replace(/^www\./, ""); } catch (_) {}
  const base = () => ({
    path: location.pathname.slice(0, 120),
    dev: Math.min(screen.width, innerWidth) < 760 ? "m" : "d",
    lang: (navigator.language || "").slice(0, 5),
    tz: (Intl.DateTimeFormat().resolvedOptions().timeZone || "").slice(0, 40),
    at: serverTimestamp(),
  });
  const send = (e) => addDoc(collection(db, "webEvents"), { ...base(), ...e }).catch(() => {});
  send({ t: "pv", fresh, ref: ref.slice(0, 80), src: (q.get("utm_source") || "").slice(0, 40),
         med: (q.get("utm_medium") || "").slice(0, 40), camp: (q.get("utm_campaign") || "").slice(0, 60), label: "" });
  // Clics en botones y enlaces importantes (llamadas a la acción).
  document.addEventListener("click", (ev) => {
    const a = ev.target.closest("a.btn, button.btn, nav a, .cards a, details summary");
    if (!a) return;
    send({ t: "click", fresh: false, ref: "", src: "", med: "", camp: "", label: (a.textContent || "").trim().slice(0, 60) });
  }, { passive: true });
  // Formularios enviados con éxito (los marca prereg.js / openings.js).
  addEventListener("de:conv", (ev) => send({ t: "conv", fresh: false, ref: "", src: "", med: "", camp: "", label: String(ev.detail || "").slice(0, 30) }));
}
