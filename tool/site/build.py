"""Genera la web pública de DuelsEat (site/): portada con preregistro, guías, legales,
robots.txt, sitemap.xml y ads.txt. Uso: python tool/site/build.py [dominio]

Es estática a propósito: Google (buscador y AdSense) tiene que poder leer el contenido sin
entrar en la app. La app sigue en su propia dirección (app.duelseat.com cuando haya dominio).
"""
import datetime
import html
import json
import os
import re
import sys

DOMAIN = (sys.argv[1] if len(sys.argv) > 1 else os.environ.get("SITE_DOMAIN", "duelseat.com")).strip("/")
BASE = f"https://{DOMAIN}"
APP = os.environ.get("APP_URL", f"https://app.{DOMAIN}")
ADSENSE = os.environ.get("ADSENSE_PUB", "")  # ca-pub-XXXXXXXXXXXXXXXX cuando lo den
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "site")
TODAY = datetime.date.today().isoformat()

HEAD = """<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<meta name="description" content="{desc}">
<link rel="canonical" href="{url}">
<meta property="og:type" content="website">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{desc}">
<meta property="og:url" content="{url}">
<meta property="og:image" content="{base}/img/icon-512.png">
<meta name="theme-color" content="#2A1533">
<link rel="icon" href="/favicon.png">
<link rel="apple-touch-icon" href="/img/icon-192.png">
<link rel="stylesheet" href="/style.css">
{adsense}{extra}
</head>
<body>
<header class="top"><div class="wrap">
  <a class="brand" href="/"><img src="/img/icon-192.png" alt="">DuelsEat</a>
  <nav class="links">
    <a href="/#como-funciona">Cómo funciona</a>
    <a href="/guias/">Guías</a>
    <a href="/abrir-un-restaurante/">Para restaurantes</a>
    <a class="btn small" href="/#apuntarme">Apuntarme</a>
  </nav>
</div></header>
"""

FOOT = """
<footer><div class="wrap">
  <span class="copy">© {year} DuelsEat · Hecho en España con hambre</span>
  <a href="/guias/">Guías</a>
  <a href="/abrir-un-restaurante/">¿Abres un restaurante?</a>
  <a href="/contacto.html">Contacto</a>
  <a href="/privacidad.html">Privacidad</a>
  <a href="/terminos.html">Términos</a>
  <a href="/cookies.html">Cookies</a>
</div></footer>
</body>
</html>
"""


def page(path, title, desc, body, extra=""):
    url = BASE + "/" + (path[:-10] if path.endswith("index.html") else path)
    ads = (f'<script async src="https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js?client={ADSENSE}" '
           f'crossorigin="anonymous"></script>\n') if ADSENSE else ""
    s = HEAD.format(title=html.escape(title), desc=html.escape(desc), url=url, base=BASE, adsense=ads, extra=extra)
    s += body + FOOT.format(year=datetime.date.today().year)
    full = os.path.join(OUT, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    with open(full, "w", encoding="utf-8") as f:
        f.write(s)
    PAGES.append(url)


PAGES = []

# ------------------------------------------------------------------ Portada
HOME = """
<section class="hero"><div class="wrap">
  <div>
    <span class="eyebrow">Muy pronto en Android y en la web</span>
    <h1>Tus restaurantes, <em>tus notas</em>, tus duelos.</h1>
    <p class="lead">Apunta dónde has comido, puntúa lo que de verdad te importa y descubre quién de tus amigos
    tiene mejor ojo. Con listas para compartir con tu pareja y terrazas al sol.</p>
    <a class="btn peach" href="#apuntarme">Quiero probarla antes que nadie</a>
  </div>
  <div class="phone" aria-hidden="true">
    <div class="card"><div class="row"><div><b>Casa Lola</b><br><small>Tapas · Malasaña</small></div><div class="score">4,6</div></div>
      <div style="margin-top:10px"><small>Comida</small><div class="bar"><i style="width:94%"></i></div>
      <small>Atención</small><div class="bar"><i style="width:86%"></i></div>
      <small>Calidad-precio</small><div class="bar"><i style="width:80%"></i></div></div></div>
    <div class="vs">DUELO DE TAPAS</div>
    <div class="card"><div class="row"><span>🥇 Marta</span><b>4,4</b></div></div>
    <div class="card"><div class="row"><span>🥈 Jesús</span><b>4,1</b></div></div>
    <div class="card" style="margin:0"><div class="row"><span>☀️ Terraza al sol</span><small>hasta las 18:40</small></div></div>
  </div>
</div></section>

<section class="alt" id="que-es"><div class="wrap">
  <h2>Todo lo que no te deja hacer una libreta de notas</h2>
  <p class="sub">DuelsEat nace de una pregunta que siempre acaba en discusión: ¿y aquel sitio tan bueno, cómo se llamaba?</p>
  <div class="grid">
    <div class="feat"><div class="ico">⭐</div><h3>Puntúa por apartados</h3><p>Comida, atención, ambiente, calidad-precio, espera… Tú decides qué cuenta. Y cada visita queda guardada para ver si mejora o empeora.</p></div>
    <div class="feat"><div class="ico">❤️</div><h3>Listas con tu pareja</h3><p>Una lista compartida de sitios pendientes y visitados. Se acabó el "elige tú" a las diez de la noche.</p></div>
    <div class="feat"><div class="ico">⚔️</div><h3>Duelos entre amigos</h3><p>Cada uno propone un restaurante, todos puntúan a ciegas y la app decide quién gana. El último, paga.</p></div>
    <div class="feat"><div class="ico">☀️</div><h3>Terrazas al sol</h3><p>Calculamos el sol y la sombra de cada terraza según los edificios de alrededor. Elige sol o sombra antes de salir.</p></div>
    <div class="feat"><div class="ico">🧭</div><h3>Recomendaciones que aciertan</h3><p>Sitios cerca de ti según lo que te ha gustado antes, sin reseñas compradas ni estrellas infladas.</p></div>
    <div class="feat"><div class="ico">🔒</div><h3>Tus datos son tuyos</h3><p>No vendemos datos personales. Las medias de la comunidad solo aparecen cuando hay al menos 5 personas.</p></div>
  </div>
</div></section>

<section id="como-funciona"><div class="wrap">
  <h2>Cómo funciona</h2>
  <p class="sub">En menos de un minuto tienes tu primer sitio guardado.</p>
  <div class="steps">
    <div class="step"><h3>Busca el restaurante</h3><p>Más de un millón de sitios de España ya están en el buscador, con dirección y contacto.</p></div>
    <div class="step"><h3>Guárdalo o puntúalo</h3><p>"Quiero ir" para los pendientes, "He ido" con tu nota para los que ya conoces.</p></div>
    <div class="step"><h3>Comparte y reta</h3><p>Crea una lista con tu pareja o monta un duelo con tus amigos con un código.</p></div>
  </div>
</div></section>

<section id="apuntarme"><div class="wrap">
  <div class="signup">
    <div>
      <h2>Apúntate a la prueba</h2>
      <p>Estamos terminando la primera versión. Déjanos tu email y te avisamos en cuanto puedas instalarla.
      Solo te escribiremos para eso, y puedes darte de baja cuando quieras.</p>
    </div>
    <form class="pre" id="pre" novalidate>
      <input type="email" name="email" placeholder="Tu email" required autocomplete="email">
      <select name="city" aria-label="Ciudad">
        <option value="">¿Dónde sueles comer fuera?</option>
        <option>Madrid</option><option>Barcelona</option><option>Valencia</option><option>Sevilla</option>
        <option>Málaga</option><option>Bilbao</option><option>Zaragoza</option><option>Otra</option>
      </select>
      <select name="device" aria-label="Móvil">
        <option value="">¿Qué móvil tienes?</option><option value="android">Android</option><option value="iphone">iPhone</option>
      </select>
      <input class="hp" type="text" name="website" tabindex="-1" autocomplete="off" aria-hidden="true">
      <label class="chk"><input type="checkbox" name="ok" required> <span>Acepto que me escribáis para avisarme del lanzamiento, según la <a href="/privacidad.html">política de privacidad</a>.</span></label>
      <button class="btn peach" type="submit">Avisadme</button>
      <div class="msg" id="msg" role="status"></div>
    </form>
  </div>
</div></section>

<section class="alt"><div class="wrap">
  <h2>Guías para comer mejor</h2>
  <p class="sub">Consejos prácticos para elegir restaurante, puntuar con criterio y organizar planes.</p>
  {cards}
  <p style="margin-top:22px"><a href="/guias/">Ver todas las guías →</a></p>
</div></section>

<section class="alt"><div class="wrap">
  <h2>¿Vas a abrir un restaurante?</h2>
  <p class="sub">Añádelo gratis y aparecerá en DuelsEat desde el primer día, sin esperar meses a que lo recojan los grandes directorios. Y si aún estás con los papeles, tenemos una guía completa de trámites.</p>
  <a class="btn" href="/abrir-un-restaurante/#anadir">Añadir mi restaurante gratis</a>
  &nbsp; <a href="/abrir-un-restaurante/">Leer la guía para abrir un restaurante →</a>
</div></section>

<section id="preguntas"><div class="wrap">
  <h2>Preguntas frecuentes</h2>
  <details><summary>¿Cuánto cuesta?</summary><p>Nada. DuelsEat es gratis. En el futuro puede haber anuncios discretos y enlaces para reservar en restaurantes.</p></details>
  <details><summary>¿Cuándo sale?</summary><p>Primero en Android y en la web, en una prueba cerrada. Si te apuntas, te avisamos en cuanto entres. iPhone llegará después.</p></details>
  <details><summary>¿Mis notas son públicas?</summary><p>No. Tus notas son tuyas. Solo ven tus valoraciones las personas con las que compartes una lista o un duelo. La "Media DuelsEat" de un restaurante es anónima y solo aparece con 5 personas o más.</p></details>
  <details><summary>¿Vendéis mis datos?</summary><p>Nunca vendemos datos personales. Lo explicamos con detalle en la <a href="/privacidad.html">política de privacidad</a>.</p></details>
  <details><summary>¿Cómo funciona lo del sol en las terrazas?</summary><p>Usamos la altura de los edificios del Catastro y la posición del sol a cada hora del año para saber cuándo da el sol en cada terraza. Lo contamos en <a href="/guias/terrazas-al-sol.html">esta guía</a>.</p></details>
</div></section>

<script type="module" src="/prereg.js"></script>
"""

PREREG_JS = r"""import { initializeApp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js";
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
    f.reset();
  } catch (err) {
    // Si ya estaba apuntado se responde igual: así nadie puede averiguar qué emails lo están.
    const perm = String(err && err.code).includes("permission");
    msg.className = perm ? "msg ok" : "msg err";
    msg.textContent = perm ? DONE : "No se pudo enviar. Inténtalo de nuevo.";
  } finally { f.querySelector("button").disabled = false; }
});
"""

# -------------------------------------------------------------------- Guías
GUIDES = [
    ("como-puntuar-un-restaurante", "Cómo puntuar un restaurante con criterio (y que tu nota sirva de algo)",
     "Una guía práctica para valorar restaurantes por apartados: comida, atención, ambiente, calidad-precio y espera.",
     "Valorar",
     """
<p>Todos hemos dado alguna vez un "está bien" a un restaurante que, meses después, no recordamos. Puntuar con criterio no es ser exigente: es dejarte pistas a ti mismo para la próxima vez que tengas que elegir.</p>
<h2>1. Separa la comida de todo lo demás</h2>
<p>El error más común es mezclarlo todo en una sola nota. Un sitio puede tener un plato memorable y un servicio lento, o un ambiente precioso y una carta normal. Si los separas, sabrás a qué volver: a cenar con calma, a una comida rápida o a una celebración.</p>
<p>Los apartados que mejor funcionan son: <strong>comida</strong>, <strong>bebida</strong>, <strong>atención</strong>, <strong>ambiente</strong>, <strong>calidad-precio</strong> y <strong>tiempo de espera</strong>. Si algo no aplica (no pediste postre), mejor dejarlo en blanco que inventarte una nota.</p>
<h2>2. Usa toda la escala</h2>
<p>Si todo tiene un 4, la nota no dice nada. Reserva el 5 para lo que repetirías sin dudar y el 3 para lo correcto sin más. Un 2 no es un insulto: es una advertencia útil para tu yo del futuro.</p>
<h2>3. Puntúa el mismo día</h2>
<p>La memoria suaviza todo. Lo que a las once de la noche era "la espera fue eterna", a la semana se convierte en "bueno, estaba lleno". Apunta la nota antes de llegar a casa.</p>
<h2>4. Vuelve a puntuar cuando repitas</h2>
<p>Los restaurantes cambian: de cocinero, de carta, de dueños. Guardar cada visita por separado te deja ver si un sitio va a mejor o a peor, y evita que una buena noche de hace tres años decida por ti hoy.</p>
<h2>5. La calidad-precio es relativa a lo que esperabas</h2>
<p>Un menú del día de 14 euros y una cena de degustación de 90 pueden tener la misma nota de calidad-precio. La pregunta no es "¿era barato?", sino "¿lo que pagué tenía sentido para lo que me dieron?".</p>
<div class="callout"><strong>En DuelsEat</strong> cada apartado se puntúa de 0 a 5 estrellas, puedes marcar "No aplica" y cada visita queda en tu historial con su fecha.</div>
"""),
    ("terrazas-al-sol", "Terrazas al sol: cómo sabemos cuándo da el sol en cada terraza",
     "Así calculamos el sol y la sombra de las terrazas usando la altura de los edificios del Catastro y la posición del sol.",
     "Terrazas",
     """
<p>En invierno buscamos el sol; en verano, la sombra. Y casi siempre lo descubrimos al llegar. Por eso calculamos, para cada terraza, a qué horas le da el sol a lo largo del año.</p>
<h2>Los datos de partida</h2>
<p>Partimos de los censos públicos de terrazas que publican los ayuntamientos (con su ubicación y número de mesas) y de la <strong>cartografía del Catastro</strong>, que incluye la huella de cada edificio y su número de plantas.</p>
<h2>El horizonte de cada terraza</h2>
<p>Desde cada terraza miramos en todas las direcciones, grado a grado, y calculamos el ángulo del edificio más alto que tapa el cielo. El resultado es un "horizonte": una silueta de 360 valores que dice hasta qué altura está tapado el cielo en cada dirección.</p>
<h2>La posición del sol</h2>
<p>La posición del sol en el cielo (su dirección y su altura) se calcula con precisión para cualquier fecha y hora. Si el sol está por encima del horizonte de la terraza en esa dirección, da el sol; si no, está a la sombra.</p>
<h2>Lo que no vemos</h2>
<p>Los árboles, los toldos y las sombrillas cambian mucho la experiencia. Cuando la terraza tiene toldos o sombrillas registrados lo indicamos, y estamos añadiendo los árboles de las calles allí donde hay datos públicos. Aun así, es una estimación: el cielo nublado no lo arreglamos.</p>
<h2>Consejos para elegir</h2>
<ul>
<li>En calles estrechas orientadas de este a oeste, el sol suele llegar pocas horas en invierno.</li>
<li>Las plazas abiertas son la apuesta segura para comer al sol de diciembre a febrero.</li>
<li>En verano, busca terrazas con sombra a partir de las cinco de la tarde, cuando el sol está bajo y entra de lado.</li>
</ul>
"""),
    ("planes-en-pareja", "Cómo dejar de discutir sobre dónde cenar: el método de la lista compartida",
     "Ideas prácticas para elegir restaurante en pareja sin discusiones: lista compartida, turnos y duelos.",
     "Planes",
     """
<p>"¿Dónde cenamos?" "Me da igual, elige tú." Si esta conversación te suena, no estás solo. El problema no es la falta de sitios, es que nadie se acuerda de ellos en el momento de decidir.</p>
<h2>Una lista, dos personas</h2>
<p>La solución más sencilla es tener una lista compartida de pendientes. Cada vez que alguien os recomienda un sitio, o pasáis por delante de uno que tiene buena pinta, va a la lista. Cuando toca elegir, ya no partís de cero.</p>
<h2>Turnos con veto</h2>
<p>Alternad quién elige, con una regla: el otro puede vetar una vez al mes. Funciona sorprendentemente bien y evita la parálisis.</p>
<h2>Puntuad por separado</h2>
<p>Después de cenar, cada uno pone su nota sin ver la del otro. Comparar luego es la mejor parte: descubriréis que a uno le importa mucho más el ambiente y al otro la cantidad.</p>
<h2>Convertidlo en un juego</h2>
<p>Un duelo es una forma divertida de probar sitios nuevos: cada uno propone un restaurante, los dos puntúan a ciegas y el que pierde paga la siguiente cena. Funciona igual con un grupo de amigos.</p>
<div class="callout"><strong>En DuelsEat</strong> las listas compartidas y los duelos se crean en segundos y se comparten con un código.</div>
"""),
    ("elegir-restaurante-sin-resenas-falsas", "Cómo elegir restaurante sin fiarte de reseñas infladas",
     "Señales para detectar valoraciones poco fiables y alternativas para acertar al elegir dónde comer.",
     "Elegir",
     """
<p>Las valoraciones de internet ayudan, pero tienen trampas: reseñas a cambio de un postre gratis, cuentas recién creadas, o la simple tendencia a puntuar solo cuando algo sale muy bien o muy mal.</p>
<h2>Señales de alerta</h2>
<ul>
<li>Muchas reseñas de cinco estrellas en pocos días y con textos muy parecidos.</li>
<li>Reseñas que hablan del local pero no de ningún plato concreto.</li>
<li>Notas altísimas con fotos que no coinciden con la carta actual.</li>
</ul>
<h2>Fíate más de quien se parece a ti</h2>
<p>La opinión de alguien con gustos parecidos a los tuyos vale más que la media de mil desconocidos. Por eso las recomendaciones de amigos funcionan: sabes qué les gusta y cómo puntúan.</p>
<h2>Tu propio historial es el mejor filtro</h2>
<p>Si sabes que te encantan los sitios pequeños de cocina casera y que no soportas esperar, ya tienes medio filtro hecho. Apuntar lo que te gusta te ayuda a reconocer el patrón.</p>
<div class="callout"><strong>En DuelsEat</strong> la "Media DuelsEat" de un restaurante solo aparece cuando la han dado al menos 5 personas, y las recomendaciones se basan en lo que tú has valorado.</div>
"""),
]

cards = '<div class="cards">' + "".join(
    f'<a href="/guias/{slug}.html"><span class="tag">{tag}</span><h3>{html.escape(t)}</h3><p>{html.escape(d)}</p></a>'
    for slug, t, d, tag, _ in GUIDES[:3]) + "</div>"
page("index.html", "DuelsEat · Puntúa restaurantes, comparte listas y reta a tus amigos",
     "Apunta los restaurantes a los que vas, puntúalos por apartados, comparte listas con tu pareja, reta a tus amigos y encuentra terrazas al sol.",
     HOME.replace("{cards}", cards))

idx = '<article class="doc"><h1>Guías</h1><p class="meta">Consejos para comer fuera mejor.</p><div class="cards" style="grid-template-columns:1fr">' + "".join(
    f'<a href="/guias/{slug}.html"><span class="tag">{tag}</span><h3>{html.escape(t)}</h3><p>{html.escape(d)}</p></a>'
    for slug, t, d, tag, _ in GUIDES) + "</div></article>"
page("guias/index.html", "Guías · DuelsEat", "Guías prácticas para elegir restaurante, puntuar con criterio y organizar planes.", idx)
for slug, t, d, tag, body in GUIDES:
    page(f"guias/{slug}.html", f"{t} · DuelsEat", d,
         f'<article class="doc"><span class="tag">{tag}</span><h1>{html.escape(t)}</h1>'
         f'<p class="meta">Equipo de DuelsEat · actualizado el {TODAY}</p>{body}'
         f'<p style="margin-top:34px"><a class="btn" href="/#apuntarme">Apúntate a la prueba de DuelsEat</a></p></article>')

# ------------------------------------------------------ Para restaurantes
# Página pensada para quien va a abrir (o acaba de abrir) un restaurante: guía de trámites +
# formulario para añadirlo gratis. Es la puerta de entrada de las aperturas y de los restaurantes.
OWNER_FAQ = [
    ("¿Cuánto cuesta añadir mi restaurante a DuelsEat?",
     "Nada. Añadir el restaurante es gratis y lo seguirá siendo. Las notas las ponen los clientes y no se pueden comprar."),
    ("¿Cuándo aparece mi restaurante?",
     "Revisamos cada alta a mano para evitar fichas falsas. Lo normal es que aparezca en el buscador de DuelsEat en uno o dos días, aunque todavía no hayas abierto: lo marcamos como próxima apertura."),
    ("¿Necesito licencia para abrir un restaurante en Madrid?",
     "Depende del local y de las obras. En Madrid muchas actividades se tramitan con una declaración responsable y otras, más complejas, con licencia. Además hay que presentar la declaración responsable de inicio de actividad de restauración en la Comunidad de Madrid y la inscripción en el registro sanitario que corresponda. Lo explicamos paso a paso más arriba."),
    ("¿Es obligatorio informar de los alérgenos?",
     "Sí. Los restaurantes deben informar de los 14 alérgenos de declaración obligatoria en cada plato. En España se puede dar la información de palabra, siempre que haya un cartel visible que indique dónde y cómo consultarla y que esté también por escrito."),
    ("¿Puedo dar de alta el restaurante antes de abrir?",
     "Sí, y es lo recomendable. Cuanto antes estés en Google, TripAdvisor y DuelsEat, antes te encontrará la gente que busca sitios nuevos. Indica la fecha de apertura prevista y la actualizamos cuando abras."),
    ("¿Qué datos publicáis de mi restaurante?",
     "Solo los del local: nombre, dirección, tipo de cocina, web y redes. El email de contacto es para hablar contigo y no se publica."),
]

OWNERS_HTML = """
<section class="hero owners"><div class="wrap" style="grid-template-columns:1fr">
  <div>
    <span class="eyebrow">Para restaurantes · gratis</span>
    <h1>Cómo abrir un restaurante <em>y que te encuentren desde el primer día</em></h1>
    <p class="lead">La guía de trámites para abrir un restaurante en España (con el caso de Madrid paso a paso) y la forma más rápida de que los clientes te descubran: añádelo gratis a DuelsEat, incluso antes de abrir.</p>
    <a class="btn peach" href="#anadir">Añadir mi restaurante gratis</a>
  </div>
</div></section>

<article class="doc">
<p class="meta">Equipo de DuelsEat · actualizado el {today}</p>

<div class="toc"><strong>En esta guía</strong><ol>
  <li><a href="#antes">Antes de firmar el local</a></li>
  <li><a href="#altas">Empresa, Hacienda y Seguridad Social</a></li>
  <li><a href="#licencia">Licencia o declaración responsable del local</a></li>
  <li><a href="#madrid">Inicio de actividad en la Comunidad de Madrid</a></li>
  <li><a href="#sanitario">Registro sanitario, higiene y alérgenos</a></li>
  <li><a href="#terraza">Terraza</a></li>
  <li><a href="#checklist">Lista de comprobación</a></li>
  <li><a href="#darte-a-conocer">Cómo darte a conocer antes de abrir</a></li>
  <li><a href="#anadir">Añade tu restaurante a DuelsEat</a></li>
</ol></div>

<h2 id="antes">1. Antes de firmar el local</h2>
<p>El error más caro al abrir un restaurante es firmar un alquiler en un local donde no se puede ejercer la actividad, o donde adaptarlo cuesta más de lo previsto. Antes de firmar, comprueba con el ayuntamiento o con un técnico:</p>
<ul class="check">
  <li>Que el planeamiento urbanístico permite el uso de restauración en ese local y en esa calle.</li>
  <li>Qué tipo de trámite necesitarás: en Madrid, según la actividad y las obras, puede no hacer falta comunicar nada, bastar una declaración responsable o requerir una licencia.</li>
  <li>Si el local cumple ya lo básico: salida de humos, ventilación, accesibilidad, aseos, aislamiento acústico y protección contra incendios.</li>
  <li>Si hay licencia anterior de la misma actividad: un cambio de titularidad suele ser más sencillo que una actividad nueva.</li>
</ul>
<p class="note">Referencia: <a href="https://www.madrid.es/UnidadesDescentralizadas/AgenciaActividades/Ficheros/DecalogoGeneral_OLDRUAM.pdf" rel="nofollow">Ayuntamiento de Madrid, decálogo de la ordenanza de licencias y declaraciones responsables</a>.</p>

<h2 id="altas">2. Empresa, Hacienda y Seguridad Social</h2>
<p>Como cualquier negocio, necesitas elegir la forma jurídica (autónomo o sociedad), darte de alta en Hacienda en el censo de empresarios y en la Seguridad Social, y contratar un seguro de responsabilidad civil. Si vas a tener personal, también hay que darlo de alta antes de que empiece a trabajar. Una gestoría puede llevar todo esto en pocos días.</p>

<h2 id="licencia">3. Licencia o declaración responsable del local</h2>
<p>El control del local lo hace el ayuntamiento. En la ciudad de Madrid se encarga la Agencia de Actividades, y la mayoría de restaurantes se tramitan con una <strong>declaración responsable</strong>: presentas la documentación técnica firmada y puedes empezar, y el ayuntamiento comprueba después. Las actuaciones más complejas o delicadas requieren una <strong>licencia</strong> previa. En otras ciudades el sistema es parecido, pero cada ayuntamiento tiene su ordenanza: consulta la de tu municipio.</p>
<div class="callout"><strong>Consejo:</strong> si tienes que hacer obras, el proyecto técnico debe recoger desde el principio la actividad de restaurante (cocina, extracción de humos, aforo). Así no tendrás que modificarlo después.</div>

<h2 id="madrid">4. Inicio de actividad en la Comunidad de Madrid</h2>
<p>Además del trámite municipal, en la Comunidad de Madrid los establecimientos de restauración presentan una <strong>declaración responsable de inicio de actividad</strong> ante la Comunidad. Se hace en la sede electrónica y no tiene tasas.</p>
<p class="note">Trámite oficial: <a href="https://sede.comunidad.madrid/comunicaciones-declaraciones/inicio-actividad-restauracion" rel="nofollow">Inicio de actividad de establecimientos de restauración (Comunidad de Madrid)</a>. En otras comunidades autónomas existe un trámite equivalente en su sede de turismo.</p>

<h2 id="sanitario">5. Registro sanitario, higiene y alérgenos</h2>
<p>Todo negocio que elabora o sirve comida debe estar inscrito en un registro sanitario. Según la actividad, es el <strong>Registro General Sanitario de Empresas Alimentarias y Alimentos</strong> (RGSEAA, regulado por el Real Decreto 191/2011) o un registro autonómico. En la Comunidad de Madrid, los bares y restaurantes de venta directa al consumidor se inscriben en el nuevo <strong>Registro de Empresas Alimentarias de Comercio al por Menor</strong>, creado en 2026.</p>
<p>Además necesitas:</p>
<ul class="check">
  <li>Un sistema de autocontrol de higiene basado en el análisis de peligros (APPCC) adaptado al tamaño del local.</li>
  <li>Formación en higiene alimentaria para el personal que manipula alimentos.</li>
  <li>Información de alérgenos: hay que informar de los 14 alérgenos de declaración obligatoria en cada plato. En España se puede dar de palabra, pero con un cartel visible que indique cómo consultarla y con la información también por escrito.</li>
  <li>Hojas de reclamaciones a disposición de los clientes y el cartel que lo anuncia.</li>
</ul>
<p class="note">Referencias: <a href="https://aesan.gob.es/fr/registro-sanitario" rel="nofollow">AESAN, Registro General Sanitario</a> · <a href="https://www.comunidad.madrid/node/73681" rel="nofollow">Comunidad de Madrid, registros de empresas alimentarias</a> · <a href="https://www.boe.es/eli/es/rd/2015/02/27/126/con" rel="nofollow">Real Decreto 126/2015, información alimentaria y alérgenos</a>.</p>

<h2 id="terraza">6. Terraza</h2>
<p>La terraza en la vía pública se autoriza aparte de la actividad del local, con su propia solicitud ante el ayuntamiento, y suele tener condiciones de horario, superficie y mobiliario. Si la terraza es importante para tu negocio, pídela con tiempo. Y un detalle que tus clientes valoran: en DuelsEat calculamos a qué horas le da el sol a cada terraza.</p>

<h2 id="checklist">7. Lista de comprobación</h2>
<table class="doc">
  <tr><th>Trámite</th><th>Dónde</th><th>Cuándo</th></tr>
  <tr><td>Comprobar que el local admite restauración</td><td>Ayuntamiento / técnico</td><td>Antes de firmar</td></tr>
  <tr><td>Forma jurídica, alta en Hacienda y Seguridad Social</td><td>Agencia Tributaria y Seguridad Social</td><td>Antes de empezar</td></tr>
  <tr><td>Seguro de responsabilidad civil</td><td>Aseguradora</td><td>Antes de abrir</td></tr>
  <tr><td>Declaración responsable o licencia del local</td><td>Ayuntamiento</td><td>Antes de obras y apertura</td></tr>
  <tr><td>Inicio de actividad de restauración</td><td>Comunidad autónoma</td><td>Al abrir</td></tr>
  <tr><td>Registro sanitario</td><td>Comunidad autónoma (sanidad)</td><td>Antes de abrir</td></tr>
  <tr><td>APPCC, formación en higiene, alérgenos</td><td>El propio negocio</td><td>Antes de abrir</td></tr>
  <tr><td>Terraza</td><td>Ayuntamiento</td><td>Con tiempo, aparte</td></tr>
  <tr><td>Google, TripAdvisor y DuelsEat</td><td>En internet</td><td>Antes de abrir</td></tr>
</table>
<p class="note">Esta guía es orientativa y no sustituye el asesoramiento de un profesional. Los requisitos cambian según el municipio, la comunidad autónoma y el tipo de local.</p>

<h2 id="darte-a-conocer">8. Cómo darte a conocer antes de abrir</h2>
<p>Los primeros meses deciden mucho. Quien busca sitios nuevos mira el móvil, y los directorios grandes pueden tardar semanas en mostrarte. Lo que mejor funciona:</p>
<ol>
  <li><strong>Perfil de empresa en Google</strong>, con la fecha de apertura, fotos y horario.</li>
  <li><strong>TripAdvisor</strong>: el alta de un restaurante nuevo puede tardar varias semanas en aprobarse, así que conviene pedirla pronto.</li>
  <li><strong>DuelsEat</strong>: lo añadimos en uno o dos días, aunque aún no hayas abierto, y lo mostramos como apertura a la gente que busca sitios nuevos cerca.</li>
  <li><strong>Redes sociales</strong> con el proceso de apertura: la obra, la carta, el equipo.</li>
  <li><strong>Una inauguración con vecinos y gente del barrio</strong>: las primeras notas y recomendaciones llegan de ahí.</li>
</ol>
</article>

<section id="anadir"><div class="wrap">
  <div class="signup owners">
    <div>
      <h2>Añade tu restaurante a DuelsEat</h2>
      <p>Gratis, en un minuto. Lo revisamos a mano y aparecerá en el buscador como apertura, para que la gente de tu zona lo descubra y lo guarde en su lista de "Quiero ir". Te escribiremos solo para confirmar los datos.</p>
    </div>
    <form class="pre" id="open" novalidate>
      <input name="name" placeholder="Nombre del restaurante" required maxlength="120" autocomplete="organization">
      <input name="address" placeholder="Dirección (calle y número)" required maxlength="200" autocomplete="street-address">
      <div class="two">
        <input name="city" placeholder="Ciudad" required maxlength="60" autocomplete="address-level2">
        <input name="cuisine" placeholder="Tipo de cocina" maxlength="60">
      </div>
      <div class="two">
        <label style="color:rgba(255,255,255,.85);font-size:14px">Fecha de apertura<input type="date" name="opening" style="margin-top:6px"></label>
        <select name="role" aria-label="Tu relación con el restaurante" style="align-self:end">
          <option value="">¿Quién eres?</option><option value="owner">Dueño o socio</option>
          <option value="staff">Trabajo allí</option><option value="agency">Agencia o gestoría</option><option value="fan">Soy cliente</option>
        </select>
      </div>
      <input name="web" placeholder="Web o Instagram" maxlength="200" inputmode="url">
      <input type="email" name="email" placeholder="Email de contacto (no se publica)" required maxlength="120" autocomplete="email">
      <input class="hp" type="text" name="website" tabindex="-1" autocomplete="off" aria-hidden="true">
      <label class="chk"><input type="checkbox" name="ok" required> <span>Acepto que DuelsEat publique los datos del local y me escriba para confirmarlos, según la <a href="/privacidad.html">política de privacidad</a>.</span></label>
      <button class="btn peach" type="submit">Añadir restaurante</button>
      <div class="msg" id="omsg" role="status"></div>
    </form>
  </div>
</div></section>

<section class="alt"><div class="wrap">
  <h2>Preguntas frecuentes</h2>
  {faq}
</div></section>
<script type="module" src="/openings.js"></script>
"""

OPENINGS_JS = r"""import { initializeApp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js";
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
    f.reset();
  } catch (err) {
    bad("No se pudo enviar. Inténtalo de nuevo o escríbenos a hola@duelseat.com.");
  } finally { f.querySelector("button").disabled = false; }
});
"""

faq_html = "".join(f"<details><summary>{html.escape(q)}</summary><p>{html.escape(a)}</p></details>" for q, a in OWNER_FAQ)
OWNER_LD = json.dumps([
    {"@context": "https://schema.org", "@type": "Article",
     "headline": "Cómo abrir un restaurante y que te encuentren desde el primer día",
     "description": "Trámites para abrir un restaurante en España y en Madrid: local, licencia o declaración responsable, registro sanitario, alérgenos, terraza y cómo darte a conocer.",
     "inLanguage": "es-ES", "datePublished": "2026-12-26", "dateModified": TODAY,
     "author": {"@type": "Organization", "name": "DuelsEat", "url": BASE},
     "publisher": {"@type": "Organization", "name": "DuelsEat", "logo": {"@type": "ImageObject", "url": BASE + "/img/icon-512.png"}},
     "mainEntityOfPage": BASE + "/abrir-un-restaurante/"},
    {"@context": "https://schema.org", "@type": "FAQPage",
     "mainEntity": [{"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in OWNER_FAQ]},
    {"@context": "https://schema.org", "@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": 1, "name": "DuelsEat", "item": BASE + "/"},
        {"@type": "ListItem", "position": 2, "name": "Abrir un restaurante", "item": BASE + "/abrir-un-restaurante/"}]},
], ensure_ascii=False)
page("abrir-un-restaurante/index.html",
     "Cómo abrir un restaurante: trámites y licencias en España y Madrid | DuelsEat",
     "Guía para abrir un restaurante: local, licencia o declaración responsable, registro sanitario, alérgenos, terraza y lista de comprobación. Añade gratis tu restaurante a DuelsEat antes de abrir.",
     OWNERS_HTML.replace("{today}", TODAY).replace("{faq}", faq_html),
     extra=f'<script type="application/ld+json">{OWNER_LD}</script>\n')
with open(os.path.join(OUT, "openings.js"), "w", encoding="utf-8") as f:
    f.write(OPENINGS_JS)

# ------------------------------------------------------------------ Legales
LEGAL_SRC = os.path.join(os.path.dirname(__file__), "..", "..", "web", "legal")


def legal(src, dst, title, desc):
    s = open(os.path.join(LEGAL_SRC, src), encoding="utf-8").read()
    m = re.search(r"<main>(.*)</main>", s, re.S)
    page(dst, f"{title} · DuelsEat", desc, f'<article class="doc">{m.group(1) if m else s}</article>')


legal("privacidad.html", "privacidad.html", "Política de privacidad", "Qué datos usa DuelsEat, para qué y cómo controlarlos.")
legal("terminos.html", "terminos.html", "Términos de uso", "Condiciones de uso de DuelsEat.")
page("cookies.html", "Cookies · DuelsEat", "Qué cookies usa la web de DuelsEat.", """
<article class="doc"><h1>Política de cookies</h1><p class="meta">Última actualización: """ + TODAY + """</p>
<p>Esta web no usa cookies propias de seguimiento. El formulario de preregistro guarda tu email en nuestra base de datos (Google Firebase) solo para avisarte del lanzamiento.</p>
<h2>Publicidad</h2>
<p>Si en el futuro mostramos anuncios de Google AdSense, Google y sus socios podrán usar cookies para mostrar anuncios. Antes te pediremos permiso con un aviso de consentimiento, y podrás cambiar tu elección en cualquier momento. Puedes saber más en <a href="https://policies.google.com/technologies/ads?hl=es" rel="nofollow">cómo usa Google las cookies en la publicidad</a>.</p>
<h2>Cómo borrarlas</h2>
<p>Puedes borrar o bloquear las cookies desde los ajustes de tu navegador.</p>
</article>""")
page("contacto.html", "Contacto · DuelsEat", "Cómo contactar con el equipo de DuelsEat.", """
<article class="doc"><h1>Contacto</h1>
<p>¿Tienes una idea, has encontrado un fallo o tienes un restaurante y quieres saber más? Escríbenos a
<a href="mailto:hola@""" + DOMAIN + """">hola@""" + DOMAIN + """</a>.</p>
<p>Si quieres darte de baja del aviso de lanzamiento o borrar tu email, escríbenos desde esa dirección y lo eliminamos.</p>
</article>""")

# ------------------------------------------------------------- Para Google
with open(os.path.join(OUT, "robots.txt"), "w") as f:
    f.write(f"User-agent: *\nAllow: /\n\nSitemap: {BASE}/sitemap.xml\n")
with open(os.path.join(OUT, "sitemap.xml"), "w") as f:
    f.write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n')
    for u in PAGES:
        f.write(f"  <url><loc>{u}</loc><lastmod>{TODAY}</lastmod></url>\n")
    f.write("</urlset>\n")
with open(os.path.join(OUT, "ads.txt"), "w") as f:
    pub = ADSENSE.replace("ca-", "")
    f.write(f"google.com, {pub}, DIRECT, f08c47fec0942fa0\n" if pub else "# Se rellena al aprobar AdSense\n")
with open(os.path.join(OUT, "prereg.js"), "w", encoding="utf-8") as f:
    f.write(PREREG_JS)
with open(os.path.join(OUT, "404.html"), "w", encoding="utf-8") as f:
    f.write('<!DOCTYPE html><meta charset="utf-8"><title>No encontrado · DuelsEat</title><link rel="stylesheet" href="/style.css">'
            '<article class="doc"><h1>Esta página no existe</h1><p><a href="/">Volver a DuelsEat</a></p></article>')
print(f"Web generada para {BASE}: {len(PAGES)} páginas")
