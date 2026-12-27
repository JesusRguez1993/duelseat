import { initializeApp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js";
import { getFirestore, collection, addDoc, serverTimestamp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-firestore.js";
import { CONFIG } from "/config.js";
const db = getFirestore(initializeApp(CONFIG));
const f = document.getElementById("open"), msg = document.getElementById("omsg");
const t = (v, n) => String(v || "").trim().slice(0, n);
f.addEventListener("submit", async (e) => {
  e.preventDefault();
  const d = Object.fromEntries(new FormData(f));
  msg.className = "msg";
  if (d.website) return;                       // robots
  const email = t(d.email, 120).toLowerCase();
  const bad = (m) => { msg.className = "msg err"; msg.textContent = m; };
  if (t(d.name, 120).length < 2) return bad("Escribe el nombre del restaurante.");
  if (t(d.address, 200).length < 5 || t(d.city, 60).length < 2) return bad("Escribe la dirección y la ciudad.");
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return bad("Revisa el email.");
  if (!d.ok) return bad("Marca la casilla para poder publicarlo.");
  f.querySelector("button").disabled = true;
  try {
    await addDoc(collection(db, "openings"), {
      name: t(d.name, 120), address: t(d.address, 200), city: t(d.city, 60), cuisine: t(d.cuisine, 60),
      opening: /^\d{4}-\d{2}-\d{2}$/.test(d.opening || "") ? d.opening : "", role: t(d.role, 10), web: t(d.web, 200),
      email, source: new URLSearchParams(location.search).get("utm_source") || document.referrer.slice(0, 120) || "",
      consent: true, at: serverTimestamp(),
    });
    msg.className = "msg ok"; msg.textContent = "¡Recibido! Lo revisamos y te escribimos si falta algo.";
    dispatchEvent(new CustomEvent("de:conv", { detail: "alta_restaurante" }));
    f.reset();
  } catch (err) {
    bad("No se pudo enviar. Inténtalo de nuevo o escríbenos a hola@duelseat.com.");
  } finally { f.querySelector("button").disabled = false; }
});
