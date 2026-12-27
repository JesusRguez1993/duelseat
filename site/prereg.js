import { initializeApp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js";
import { getFirestore, doc, setDoc, serverTimestamp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-firestore.js";
import { CONFIG } from "/config.js";
const db = getFirestore(initializeApp(CONFIG));
const f = document.getElementById("pre"), msg = document.getElementById("msg");
const DONE = "¡Hecho! Te avisaremos en cuanto puedas probarla.";
f.addEventListener("submit", async (e) => {
  e.preventDefault();
  const d = Object.fromEntries(new FormData(f));
  msg.className = "msg";
  if (d.website) return;                       // robots
  const email = (d.email || "").trim().toLowerCase();
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { msg.className = "msg err"; msg.textContent = "Revisa el email."; return; }
  if (!d.ok) { msg.className = "msg err"; msg.textContent = "Marca la casilla para poder avisarte."; return; }
  f.querySelector("button").disabled = true;
  try {
    await setDoc(doc(db, "preregistrations", email), {
      email, city: d.city || "", device: d.device || "", lang: navigator.language || "",
      source: new URLSearchParams(location.search).get("utm_source") || document.referrer.slice(0, 120) || "",
      consent: true, at: serverTimestamp(),
    });
    msg.className = "msg ok"; msg.textContent = DONE;
    dispatchEvent(new CustomEvent("de:conv", { detail: "prueba" }));
    f.reset();
  } catch (err) {
    // Si ya estaba apuntado se responde igual: así nadie puede averiguar qué emails lo están.
    const perm = String(err && err.code).includes("permission");
    msg.className = perm ? "msg ok" : "msg err";
    msg.textContent = perm ? DONE : "No se pudo enviar. Inténtalo de nuevo.";
  } finally { f.querySelector("button").disabled = false; }
});
