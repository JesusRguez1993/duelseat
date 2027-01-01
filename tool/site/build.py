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
<meta property="og:image" content="{base}{image}">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:locale" content="es_ES">
<meta property="og:site_name" content="DuelsEat">
<meta name="twitter:card" content="summary_large_image">
<meta name="robots" content="index, follow, max-image-preview:large">
<meta name="theme-color" content="#2A1533">
<link rel="icon" type="image/png" sizes="48x48" href="/favicon-48.png">
<link rel="icon" type="image/png" sizes="96x96" href="/favicon-96.png">
<link rel="icon" type="image/png" sizes="192x192" href="/img/icon-192.png">
<link rel="apple-touch-icon" href="/img/icon-192.png">
<link rel="stylesheet" href="/style.css">
{adsense}{extra}
</head>
<body>
<header class="top"><div class="wrap">
  <a class="brand" href="/"><img src="/img/icon-192.png" alt="">DuelsEat</a>
  <nav class="links">
    <a href="/#como-funciona">Cómo funciona</a>
    <a href="/sol/">Terrazas al sol</a>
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
<script type="module" src="/m.js"></script>
</body>
</html>
"""


def page(path, title, desc, body, extra="", image="/img/og.png"):
    url = BASE + "/" + (path[:-10] if path.endswith("index.html") else path)
    ads = (f'<script async src="https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js?client={ADSENSE}" '
           f'crossorigin="anonymous"></script>\n') if ADSENSE else ""
    s = HEAD.format(title=html.escape(title), desc=html.escape(desc), url=url, base=BASE, adsense=ads, extra=extra, image=image)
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
    <div class="feat"><div class="ico">☀️</div><h3>Terrazas al sol</h3><p>Calculamos el sol y la sombra de cada terraza según los edificios de alrededor. Elige sol o sombra antes de salir. <a href="/sol/">Pruébalo en el mapa</a>.</p></div>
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
    dispatchEvent(new CustomEvent("de:conv", { detail: "prueba" }));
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
    ('organizar-un-duelo-gastronomico', 'Cómo organizar un duelo gastronómico entre amigos',
     'Reglas, apartados y trucos para montar un reto de restaurantes con tus amigos y que sea justo y divertido.',
     'Duelos',
     """
<p>Un duelo gastronómico es un juego sencillo: cada persona propone un restaurante, vais todos juntos y cada uno puntúa en secreto. Al final se descubren las notas y gana quien eligió mejor. Parece fácil, pero unas pocas reglas claras marcan la diferencia entre una noche divertida y una discusión eterna.</p>
<h2>1. Decide quién juega y cuántos sitios</h2>
<p>Lo ideal son entre 3 y 6 personas. Con menos, el resultado depende demasiado de una sola nota; con más, el duelo se alarga meses. Lo habitual es que cada uno proponga un sitio. Si sois pocos y os pica el gusanillo, podéis hacer dos rondas.</p>
<h2>2. Elige los apartados antes de empezar</h2>
<p>Puntuar "en general" invita a votar por simpatía. Es mejor separar la nota en apartados concretos: comida, atención, ambiente, calidad-precio y tiempo de espera son un buen punto de partida. Si el duelo es temático (por ejemplo, el mejor cocido o la mejor hamburguesa), añadid un apartado específico, como el punto de la carne o el pan.</p>
<p>Decididlo antes del primer restaurante y no lo cambiéis a mitad: es la única forma de que todos jueguen con las mismas reglas.</p>
<h2>3. Tu nota a tu propio sitio, ¿cuenta?</h2>
<p>Es la pregunta que más discusiones genera. Nuestra recomendación: que gane quien consiga la mejor nota <strong>de los demás</strong>. Si cuenta tu propio voto, todo el mundo se pone un 10 y el duelo pierde gracia. Aun así, apuntar tu propia nota tiene valor: luego es divertido comparar lo que tú esperabas con lo que pensó el resto.</p>
<h2>4. Pon un premio (pequeño)</h2>
<p>El premio le da emoción, pero no hace falta que sea caro. Lo más clásico es que quien quede último pague la siguiente cena, o una ronda. En nuestra guía de <a href="/guias/ideas-de-premios-para-retos.html">ideas de premios</a> tienes un montón de opciones.</p>
<h2>5. Fija un final</h2>
<p>Los duelos sin fecha se mueren. Elegid una de dos: terminar cuando hayáis ido a todos los sitios, o poner una fecha límite (un mes suele funcionar). Si alguien no puede ir a un restaurante, es mejor que no lo puntúe a que lo puntúe de oídas.</p>
<h2>6. Notas en secreto hasta el final</h2>
<p>Si las notas se ven sobre la marcha, la gente se influye: "si Ana le ha puesto un 6, yo le pongo un 7". Guardad las notas hasta que termine el duelo y descubridlas todas a la vez. Ese momento, con la clasificación y los piques, es la mejor parte.</p>
<h2>Cómo lo hace DuelsEat</h2>
<p>En DuelsEat todo esto viene hecho: eliges a tus amigos, los apartados y el premio, cada uno propone su sitio y puntúa desde el móvil, las notas se guardan en secreto y al final la app enseña quién gana, la nota de cada sitio según los demás y quién puso qué. Si tenéis prisa, el duelo exprés se resuelve en una sola noche.</p>
"""),
    ('terrazas-al-sol-en-invierno', 'Terrazas al sol en invierno: cómo encontrar mesa con sol de diciembre a febrero',
     'Por qué en invierno hay tan pocas terrazas con sol, a qué horas buscarlas y qué orientación mirar.',
     'Terrazas',
     """
<p>En invierno, una terraza al sol es oro. Pero también es cuando más difícil resulta encontrarla: a mediodía de diciembre el sol está tan bajo que un edificio de cinco plantas puede dejar en sombra toda la acera de enfrente. Entender por qué pasa ayuda mucho a elegir bien.</p>
<h2>El sol de invierno va bajo y por el sur</h2>
<p>En Madrid, a mediodía del 21 de diciembre el sol sube solo unos 26 grados sobre el horizonte; en junio supera los 70. Con el sol tan bajo, las sombras son muy largas: un edificio de 15 metros proyecta una sombra de unos 30 metros. Por eso en calles estrechas muchas terrazas no ven el sol en todo el día durante los meses fríos.</p>
<p>Además, en invierno el sol sale por el sureste y se pone por el suroeste, así que las terrazas que miran al norte quedan casi siempre en sombra.</p>
<h2>Qué buscar</h2>
<ul>
<li><strong>Orientación sur o suroeste.</strong> Son las que más horas de sol reciben en invierno, sobre todo después de comer.</li>
<li><strong>Espacios abiertos.</strong> Plazas, paseos anchos, frentes de río o de mar y parques. Cuanto más lejos esté el edificio de enfrente, mejor.</li>
<li><strong>Edificios bajos al sur.</strong> Una terraza con casas de dos plantas al otro lado de la calle tendrá mucho más sol que una con un bloque de ocho.</li>
<li><strong>Árboles de hoja caduca.</strong> En verano dan sombra y en invierno, sin hojas, dejan pasar casi todo el sol.</li>
</ul>
<h2>A qué hora ir</h2>
<p>En invierno, la franja buena suele ir de las 12:00 a las 15:30, según la ciudad y la calle. Antes, el sol aún está muy bajo y detrás de los edificios; después, empieza a esconderse pronto. En las ciudades del oeste de España, como Huelva o Vigo, el sol sale y se pone más tarde que en Barcelona, así que la franja buena también se retrasa un poco.</p>
<h2>Cuidado con los toldos y las sombrillas</h2>
<p>Muchas terrazas dejan los toldos puestos todo el año. Si buscas sol, fíjate en si la terraza tiene sombrillas móviles (que se pueden quitar) o toldos fijos. Y si eres de los que se enfrían pronto, las terrazas con estufas alargan mucho la temporada.</p>
<h2>Cómo te ayuda DuelsEat</h2>
<p>DuelsEat calcula, para miles de terrazas de España, a qué horas les da el sol cada día del año, usando la altura de los edificios del Catastro y la posición del sol. Puedes buscar "terraza al sol ahora" o elegir otra hora. Te contamos cómo lo hacemos en <a href="/guias/terrazas-al-sol.html">esta guía</a>.</p>
"""),
    ('ideas-de-premios-para-retos', '15 ideas de premios para un reto entre amigos (que no sean dinero)',
     'Premios divertidos y baratos para duelos de restaurantes, apuestas amistosas y retos de grupo.',
     'Planes',
     """
<p>Un buen premio convierte una cena normal en un reto con emoción. No hace falta que sea caro: lo que funciona es que tenga gracia y que todo el mundo lo quiera ganar (o no quiera perderlo). Aquí van ideas probadas.</p>
<h2>Premios de comida y bebida</h2>
<ol>
<li><strong>Paga la cena el último.</strong> El clásico. Funciona porque nadie quiere quedar último.</li>
<li><strong>Una ronda para todos.</strong> Más ligero que pagar la cena entera.</li>
<li><strong>El postre del ganador.</strong> En la siguiente quedada, quien pierde invita al postre o al café.</li>
<li><strong>El ganador elige el próximo sitio.</strong> Sin votaciones ni debates. Un premio sorprendentemente codiciado.</li>
<li><strong>Brunch de domingo.</strong> Quien pierde organiza (y paga) un brunch para el grupo.</li>
<li><strong>Cocina el perdedor.</strong> Una cena en casa preparada por quien quedó último. Muy divertido si no sabe cocinar.</li>
</ol>
<h2>Premios con gracia</h2>
<ol start="7">
<li><strong>El trofeo itinerante.</strong> Un objeto ridículo (un cucharón dorado, una figura de plástico) que el ganador guarda hasta el próximo duelo.</li>
<li><strong>Foto de perfil.</strong> El perdedor lleva una semana la foto que elija el ganador en el grupo.</li>
<li><strong>Título oficial.</strong> "Mejor paladar del grupo" hasta el próximo reto, con derecho a recordarlo.</li>
<li><strong>La reseña dictada.</strong> El perdedor escribe en el grupo una reseña épica del sitio del ganador.</li>
<li><strong>Elegir la peli o el plan.</strong> El ganador decide el próximo plan, sea cual sea.</li>
</ol>
<h2>Premios para parejas</h2>
<ol start="12">
<li><strong>Cena sorpresa.</strong> Quien pierde organiza una cena en un sitio que el otro no conozca.</li>
<li><strong>Semana sin fregar.</strong> Un premio que se valora más que muchos regalos.</li>
<li><strong>Desayuno en la cama.</strong> Sencillo y efectivo.</li>
<li><strong>Escapada gastronómica.</strong> Para retos largos: quien pierde planifica un fin de semana de comer bien.</li>
</ol>
<h2>Un consejo</h2>
<p>Acordad el premio antes de empezar y dejadlo por escrito en el grupo. Así nadie "se olvida" al final. En DuelsEat el premio se elige al crear el duelo y aparece en los resultados, para que no haya excusas.</p>
"""),
    ('cenas-de-grupo-sin-dramas', 'Cenas de grupo sin dramas: elegir sitio, reservar y pagar a medias',
     'Trucos para organizar cenas de grupo: cómo decidir el restaurante, cuándo reservar y cómo repartir la cuenta.',
     'Planes',
     """
<p>Organizar una cena de grupo tiene tres momentos críticos: elegir el sitio, conseguir mesa y pagar. En cada uno hay una forma de evitar el típico hilo de 200 mensajes en el grupo.</p>
<h2>Elegir el sitio: menos opciones, mejor</h2>
<p>Preguntar "¿dónde vamos?" a ocho personas es la receta del caos. Funciona mucho mejor que una persona proponga <strong>tres opciones</strong> concretas y el grupo vote. Al elegirlas, ten en cuenta:</p>
<ul>
<li><strong>Restricciones.</strong> Pregunta antes por alergias, vegetarianos o quien no come algo. Mejor descartarlo al principio que descubrirlo en la mesa.</li>
<li><strong>Presupuesto.</strong> Dar un rango orientativo ("unos 30 € por persona") evita que alguien se sienta incómodo.</li>
<li><strong>Ubicación.</strong> Algo bien comunicado para todos, no al lado de casa de quien organiza.</li>
</ul>
<p>Tener una lista compartida de sitios pendientes ayuda muchísimo: cuando toca decidir, ya hay candidatos que a todos les apetecían.</p>
<h2>Reservar: antes de lo que crees</h2>
<p>Para grupos de más de seis, muchos restaurantes piden reserva con varios días de antelación, sobre todo en fin de semana y en diciembre. Al reservar, confirma el número exacto, pregunta si hay menú cerrado para grupos y si piden señal. Y el día antes, recuerda la reserva en el grupo.</p>
<h2>Pagar: decide el método antes de pedir</h2>
<ul>
<li><strong>A partes iguales.</strong> Lo más rápido. Funciona cuando todos piden parecido.</li>
<li><strong>Cada uno lo suyo.</strong> Más justo si hay mucha diferencia (quien no bebe vino, quien pide marisco), pero más lento.</li>
<li><strong>Bote.</strong> Cada uno pone una cantidad al principio y se paga con eso. Ideal para rutas de tapas.</li>
</ul>
<p>Lo importante es decirlo antes de pedir, no al llegar la cuenta.</p>
<h2>Y para la próxima, un reto</h2>
<p>Si el grupo repite cenas, convertidlas en un <a href="/guias/organizar-un-duelo-gastronomico.html">duelo gastronómico</a>: cada uno organiza una y al final se decide quién eligió mejor. Así nunca falta quien proponga sitio.</p>
"""),
]

cards = '<div class="cards">' + "".join(
    f'<a href="/guias/{slug}.html"><span class="tag">{tag}</span><h3>{html.escape(t)}</h3><p>{html.escape(d)}</p></a>'
    for slug, t, d, tag, _ in GUIDES[:3]) + "</div>"
page("index.html", "DuelsEat · Puntúa restaurantes, comparte listas y reta a tus amigos",
     "Apunta los restaurantes a los que vas, puntúalos por apartados, comparte listas con tu pareja, reta a tus amigos y encuentra terrazas al sol.",
     HOME.replace("{cards}", cards),
     extra='<script type="application/ld+json">' + json.dumps([
         {"@context": "https://schema.org", "@type": "Organization", "name": "DuelsEat", "url": BASE + "/",
          "logo": BASE + "/img/icon-512.png", "email": "hola@" + DOMAIN},
         {"@context": "https://schema.org", "@type": "WebSite", "name": "DuelsEat", "url": BASE + "/", "inLanguage": "es-ES"},
     ], ensure_ascii=False) + '</script>\n')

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
# Puerta de entrada de las aperturas: guía general para abrir un restaurante en España, con un
# apartado por comunidad autónoma (desplegable) y páginas propias para las que tienen datos
# comprobados. Todas llevan el formulario para añadir el restaurante gratis.
# Comunidades autónomas para "Abrir un restaurante". Cada una tiene un resumen (desplegable en
# la página general) y, las que tienen datos propios comprobados, una página propia.
# Solo afirmamos lo que está en fuentes oficiales enlazadas; el resto remite a la sede oficial.
REGIONS = [
    {"slug": "madrid", "name": "Comunidad de Madrid", "short": "Madrid", "page": True,
     "cities": "Madrid, Alcalá de Henares, Móstoles, Getafe o Alcobendas",
     "local": "En la ciudad de Madrid el control del local lo lleva la Agencia de Actividades. Según la actividad y las obras, puede no hacer falta comunicar nada, bastar una declaración responsable o requerir una licencia.",
     "local_link": ("Decálogo de licencias y declaraciones responsables (Ayuntamiento de Madrid)", "https://www.madrid.es/UnidadesDescentralizadas/AgenciaActividades/Ficheros/DecalogoGeneral_OLDRUAM.pdf"),
     "tourism": "Los establecimientos de restauración presentan una declaración responsable de inicio de actividad ante la Comunidad de Madrid, en su sede electrónica. No tiene tasas.",
     "tourism_link": ("Inicio de actividad de establecimientos de restauración", "https://sede.comunidad.madrid/comunicaciones-declaraciones/inicio-actividad-restauracion"),
     "health": "Los bares y restaurantes se inscriben en el Registro de Empresas Alimentarias de Comercio al por Menor de la Comunidad de Madrid, creado en 2026 (Decreto 26/2026). Los que deban estar en el registro nacional (RGSEAA) siguen inscribiéndose en él.",
     "health_link": ("Registros de empresas alimentarias (Comunidad de Madrid)", "https://www.comunidad.madrid/node/73681")},
    {"slug": "cataluna", "name": "Cataluña", "short": "Cataluña", "page": True,
     "cities": "Barcelona, L'Hospitalet, Badalona, Terrassa, Sabadell, Girona, Tarragona o Lleida",
     "local": "La apertura se tramita en el ayuntamiento. Para establecimientos con proyecto técnico existe la comunicación previa de inicio de actividad (trámite FUE municipal), que se presenta a través de la Generalitat o del propio ayuntamiento.",
     "local_link": ("Comunicació prèvia d'obertura (Generalitat de Catalunya)", "https://tramits.gencat.cat/es/tramits/tramits-temes/Comunicacio-previa-dobertura-00001"),
     "tourism": "",
     "tourism_link": None,
     "health": "Las industrias alimentarias se inscriben en el Registre Sanitari d'Indústries i Productes Alimentaris de Catalunya (RSIPAC). Los restaurantes, como establecimientos minoristas, se inscriben en el registro municipal que corresponda; en Barcelona, en el Registre d'Establiments Minoristes d'Alimentació (REMAB).",
     "health_link": ("Criterios de registro sanitario (Salut Pública, Generalitat)", "https://salutpublica.gencat.cat/web/shared/OVT/Departaments/SLT/Documents/Formularis_pdf/SAL011_RSIPAC-Criteris-per-al-registre-de-les-empreses-que-comercialitzin-aliments-per-Internet.pdf")},
    {"slug": "andalucia", "name": "Andalucía", "short": "Andalucía", "page": True,
     "cities": "Sevilla, Málaga, Córdoba, Granada, Almería, Cádiz, Huelva, Jaén, Marbella o Jerez",
     "local": "El local se tramita en el ayuntamiento, que según la actividad pedirá declaración responsable o licencia.",
     "local_link": None,
     "tourism": "Los establecimientos de restauración turística deben figurar en el Registro de Turismo de Andalucía (RTA). La inscripción se hace con una declaración responsable ante la Consejería de Turismo, y presentarla basta para entender cumplido el deber de inscripción y empezar la actividad.",
     "tourism_link": ("Registro de Turismo de Andalucía: cómo presentar la declaración responsable", "https://www.juntadeandalucia.es/sites/default/files/inline-files/2024/03/Gu%C3%ADa%20de%20presentaci%C3%B3n%20con%20certificado.pdf"),
     "health": "Bares y restaurantes se censan en el Registro Sanitario de Empresas y Establecimientos Alimentarios de Andalucía, que gestionan los distritos sanitarios.",
     "health_link": ("Aspectos relevantes de la normativa de registro (Junta de Andalucía)", "https://cdn.juntadeandalucia.es/export/drupaljda/salud_5aeb2cc711fd2_aspectos_relevantes_normativa.pdf")},
    {"slug": "comunidad-valenciana", "name": "Comunitat Valenciana", "short": "Comunitat Valenciana", "page": True,
     "cities": "València, Alicante, Elche, Castellón, Benidorm, Torrevieja o Gandia",
     "local": "El local se tramita en el ayuntamiento con declaración responsable o licencia, según la actividad y las obras.",
     "local_link": None,
     "tourism": "La inscripción de los restaurantes en el Registro de Turismo de la Comunitat Valenciana es voluntaria y se hace por declaración responsable, solo por vía electrónica.",
     "tourism_link": None,
     "health": "Los establecimientos alimentarios menores, como la mayoría de bares y restaurantes, se inscriben en el Registro Sanitario de Establecimientos Alimentarios Menores (REM), regulado por el Decreto 13/2025. Los demás, en el registro nacional (RGSEAA).",
     "health_link": ("Certificados de RGSEAA y REM (Generalitat Valenciana)", "https://www.gva.es/pdf/PR14039_es_amp.pdf")},
    {"slug": "baleares", "name": "Illes Balears", "short": "Baleares", "page": True,
     "cities": "Palma, Ibiza, Manacor, Calvià, Maó, Ciutadella o Santa Eulària",
     "local": "El local se tramita en el ayuntamiento, según la ley balear de actividades.",
     "local_link": None,
     "tourism": "La restauración es actividad turística en Baleares: antes de empezar hay que presentar la declaración responsable de inicio de actividad turística (DRIAT), y el restaurante queda inscrito en el registro insular de empresas y establecimientos turísticos.",
     "tourism_link": None,
     "health": "Las empresas alimentarias presentan una declaración responsable de inicio de actividad para inscribirse en el Registro de Empresas, Establecimientos y Productos del Sector Alimentario de las Illes Balears (Decreto 99/2012).",
     "health_link": ("Modelo de declaración responsable del registro alimentario balear", "https://www.caib.es/seucaib/ca/arxiuServlet?id=6425202")},
    {"slug": "canarias", "name": "Canarias", "short": "Canarias", "page": True,
     "cities": "Las Palmas de Gran Canaria, Santa Cruz de Tenerife, San Bartolomé de Tirajana, Adeje o Arrecife",
     "local": "El local se tramita en el ayuntamiento, según la normativa canaria de actividades clasificadas.",
     "local_link": None,
     "tourism": "En Canarias la restauración es una actividad turística regulada por el Decreto 90/2010, que fija los tipos de establecimiento y el inicio de la actividad mediante declaración responsable.",
     "tourism_link": None,
     "health": "Las empresas alimentarias se inscriben en el Registro de Empresas Alimentarias de Canarias, creado en 2021, mediante comunicación previa o autorización sanitaria según la actividad.",
     "health_link": None},
    {"slug": "pais-vasco", "name": "País Vasco / Euskadi", "short": "País Vasco", "page": True,
     "cities": "Bilbao, Donostia / San Sebastián, Vitoria-Gasteiz, Getxo o Barakaldo",
     "local": "El local se tramita en el ayuntamiento con comunicación previa o licencia de actividad.",
     "local_link": None,
     "tourism": "",
     "tourism_link": None,
     "health": "Todos los establecimientos alimentarios de Euskadi deben inscribirse en el Registro de Establecimientos Alimentarios de la Comunidad Autónoma Vasca (REACAV). En comedores y cocinas de platos preparados no industriales, la comunicación al Departamento de Salud supone la inscripción.",
     "health_link": ("Registro de establecimientos alimentarios (Euskadi)", "https://www.euskadi.eus/registro/registro-de-establecimientos-alimentarios/web01-tramite/es/")},
    {"slug": "", "name": "Castilla-La Mancha", "short": "Castilla-La Mancha", "page": False,
     "health": "El Decreto 56/2021 regula el Registro Sanitario de Empresas y Establecimientos Alimentarios de Castilla-La Mancha (RSEA-CLM), con procedimientos de comunicación previa y autorización.",
     "site": "https://www.castillalamancha.es"},
    {"slug": "", "name": "Castilla y León", "short": "Castilla y León", "page": False,
     "health": "Las empresas alimentarias se inscriben a través de la Junta, que tramita también la inscripción en el registro nacional cuando corresponde.",
     "site": "https://www.saludcastillayleon.es"},
    {"slug": "", "name": "Galicia", "short": "Galicia", "page": False,
     "health": "Las empresas que no van al registro nacional se inscriben en el Registro Gallego Sanitario de Empresas y Establecimientos Alimentarios (REGASA).",
     "site": "https://sede.xunta.gal"},
    {"slug": "", "name": "Región de Murcia", "short": "Murcia", "page": False,
     "health": "La Región está regulando su registro autonómico de establecimientos y empresas alimentarias, complementario del registro nacional. Consulta en la Consejería de Salud el procedimiento vigente.",
     "site": "https://www.carm.es"},
    {"slug": "", "name": "Extremadura", "short": "Extremadura", "page": False,
     "health": "La Junta tramita la inscripción en el registro sanitario de empresas alimentarias.",
     "site": "https://www.juntaex.es"},
    {"slug": "", "name": "Aragón", "short": "Aragón", "page": False, "health": "", "site": "https://www.aragon.es"},
    {"slug": "", "name": "Principado de Asturias", "short": "Asturias", "page": False, "health": "", "site": "https://sede.asturias.es"},
    {"slug": "", "name": "Cantabria", "short": "Cantabria", "page": False, "health": "", "site": "https://sede.cantabria.es"},
    {"slug": "", "name": "Comunidad Foral de Navarra", "short": "Navarra", "page": False, "health": "", "site": "https://www.navarra.es"},
    {"slug": "", "name": "La Rioja", "short": "La Rioja", "page": False, "health": "", "site": "https://www.larioja.org"},
    {"slug": "", "name": "Ceuta", "short": "Ceuta", "page": False, "health": "", "site": "https://www.ceuta.es"},
    {"slug": "", "name": "Melilla", "short": "Melilla", "page": False, "health": "", "site": "https://www.melilla.es"},
]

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
    dispatchEvent(new CustomEvent("de:conv", { detail: "alta_restaurante" }));
    f.reset();
  } catch (err) {
    bad("No se pudo enviar. Inténtalo de nuevo o escríbenos a hola@duelseat.com.");
  } finally { f.querySelector("button").disabled = false; }
});
"""

OWNER_FAQ = [
    ("¿Cuánto cuesta añadir mi restaurante a DuelsEat?",
     "Nada. Añadir el restaurante es gratis y lo seguirá siendo. Las notas las ponen los clientes y no se pueden comprar."),
    ("¿Cuándo aparece mi restaurante?",
     "Revisamos cada alta a mano para evitar fichas falsas. Lo normal es que aparezca en el buscador de DuelsEat en uno o dos días, aunque todavía no hayas abierto."),
    ("¿Necesito licencia para abrir un restaurante?",
     "Depende del municipio, del local y de las obras. Muchos ayuntamientos tramitan los restaurantes con una declaración responsable o una comunicación previa, y reservan la licencia para los casos más complejos. Además, cada comunidad autónoma tiene su registro sanitario y, en varias, un trámite turístico. Lo resumimos por comunidad en esta página."),
    ("¿Es obligatorio informar de los alérgenos?",
     "Sí. Los restaurantes deben informar de los 14 alérgenos de declaración obligatoria en cada plato. En España se puede dar la información de palabra, siempre que haya un cartel visible que indique dónde y cómo consultarla y que esté también por escrito."),
    ("¿Puedo dar de alta el restaurante antes de abrir?",
     "Sí, y es lo recomendable. Cuanto antes estés en Google, TripAdvisor y DuelsEat, antes te encontrará la gente que busca sitios nuevos. Indica la fecha de apertura prevista."),
    ("¿Qué datos publicáis de mi restaurante?",
     "Solo los del local: nombre, dirección, tipo de cocina, web y redes. El email de contacto es para hablar contigo y no se publica."),
]

FORM_HTML = """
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
        <input name="city" placeholder="Ciudad" required maxlength="60" autocomplete="address-level2" value="{city}">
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
<script type="module" src="/openings.js"></script>
"""

COMMON_HYGIENE = """
<ul class="check">
  <li>Un sistema de autocontrol de higiene basado en el análisis de peligros (APPCC) adaptado al tamaño del local.</li>
  <li>Formación en higiene alimentaria para el personal que manipula alimentos.</li>
  <li>Información de alérgenos: hay que informar de los 14 alérgenos de declaración obligatoria en cada plato. En España se puede dar de palabra, con un cartel visible que indique cómo consultarla y la información también por escrito (<a href="https://www.boe.es/eli/es/rd/2015/02/27/126/con" rel="nofollow">Real Decreto 126/2015</a>).</li>
  <li>Hojas de reclamaciones a disposición de los clientes y el cartel que lo anuncia.</li>
</ul>"""

PROMOTE = """
<h2 id="darte-a-conocer">Cómo darte a conocer antes de abrir</h2>
<p>Los primeros meses deciden mucho. Quien busca sitios nuevos mira el móvil, y los directorios grandes pueden tardar semanas en mostrarte. Lo que mejor funciona:</p>
<ol>
  <li><strong>Perfil de empresa en Google</strong>, con la fecha de apertura, fotos y horario.</li>
  <li><strong>TripAdvisor</strong>: el alta de un restaurante nuevo puede tardar varias semanas en aprobarse, así que conviene pedirla pronto.</li>
  <li><strong>DuelsEat</strong>: lo añadimos en uno o dos días, aunque aún no hayas abierto, y lo mostramos como apertura a quien busca sitios nuevos cerca.</li>
  <li><strong>Redes sociales</strong> con el proceso de apertura: la obra, la carta, el equipo.</li>
  <li><strong>Una inauguración con vecinos y gente del barrio</strong>: las primeras notas y recomendaciones llegan de ahí.</li>
</ol>"""


def link(t):
    return f' <span class="note">Más información: <a href="{t[1]}" rel="nofollow">{html.escape(t[0])}</a>.</span>' if t else ""


def region_summary(r):
    parts = []
    if r.get("local"): parts.append(f"<p><strong>Ayuntamiento.</strong> {r['local']}</p>")
    if r.get("tourism"): parts.append(f"<p><strong>Turismo.</strong> {r['tourism']}</p>")
    if r.get("health"): parts.append(f"<p><strong>Registro sanitario.</strong> {r['health']}</p>")
    if not parts:
        parts.append("<p>Se siguen los pasos generales de esta guía: trámite del local en el ayuntamiento e inscripción en el registro sanitario que indique la consejería de sanidad de la comunidad.</p>")
    if r.get("page"):
        parts.append(f'<p><a href="/abrir-un-restaurante/{r["slug"]}/">Guía completa para abrir un restaurante en {html.escape(r["short"])} →</a></p>')
    elif r.get("site"):
        parts.append(f'<p class="note">Sede oficial: <a href="{r["site"]}" rel="nofollow">{r["site"].split("//")[1]}</a></p>')
    return f"<details><summary>{html.escape(r['name'])}</summary>{''.join(parts)}</details>"


OWNERS_HTML = """
<section class="hero owners"><div class="wrap" style="grid-template-columns:1fr">
  <div>
    <span class="eyebrow">Para restaurantes · gratis</span>
    <h1>Cómo abrir un restaurante <em>y que te encuentren desde el primer día</em></h1>
    <p class="lead">Los trámites para abrir un restaurante en España, resumidos para cada comunidad autónoma, y la forma más rápida de que los clientes te descubran: añádelo gratis a DuelsEat, incluso antes de abrir.</p>
    <a class="btn peach" href="#anadir">Añadir mi restaurante gratis</a>
  </div>
</div></section>

<article class="doc">
<p class="meta">Equipo de DuelsEat · actualizado el {today}</p>

<div class="toc"><strong>En esta guía</strong><ol>
  <li><a href="#antes">Antes de firmar el local</a></li>
  <li><a href="#altas">Empresa, Hacienda y Seguridad Social</a></li>
  <li><a href="#licencia">El local: licencia, declaración responsable o comunicación previa</a></li>
  <li><a href="#turismo">Trámite turístico de tu comunidad</a></li>
  <li><a href="#sanitario">Registro sanitario, higiene y alérgenos</a></li>
  <li><a href="#terraza">Terraza</a></li>
  <li><a href="#comunidades">Qué cambia en cada comunidad autónoma</a></li>
  <li><a href="#checklist">Lista de comprobación</a></li>
  <li><a href="#darte-a-conocer">Cómo darte a conocer antes de abrir</a></li>
  <li><a href="#anadir">Añade tu restaurante a DuelsEat</a></li>
</ol></div>

<h2 id="antes">1. Antes de firmar el local</h2>
<p>El error más caro al abrir un restaurante es firmar un alquiler en un local donde no se puede ejercer la actividad, o donde adaptarlo cuesta más de lo previsto. Antes de firmar, comprueba con el ayuntamiento o con un técnico:</p>
<ul class="check">
  <li>Que el planeamiento urbanístico permite el uso de restauración en ese local y en esa calle.</li>
  <li>Qué trámite pedirá el ayuntamiento: según el municipio, la actividad y las obras, puede bastar una declaración responsable o una comunicación previa, o hacer falta una licencia.</li>
  <li>Si el local cumple ya lo básico: salida de humos, ventilación, accesibilidad, aseos, aislamiento acústico y protección contra incendios.</li>
  <li>Si hay licencia anterior de la misma actividad: un cambio de titularidad suele ser más sencillo que una actividad nueva.</li>
</ul>

<h2 id="altas">2. Empresa, Hacienda y Seguridad Social</h2>
<p>Como cualquier negocio, necesitas elegir la forma jurídica (autónomo o sociedad), darte de alta en Hacienda en el censo de empresarios y en la Seguridad Social, y contratar un seguro de responsabilidad civil. Si vas a tener personal, también hay que darlo de alta antes de que empiece a trabajar. Una gestoría puede llevar todo esto en pocos días.</p>

<h2 id="licencia">3. El local: licencia, declaración responsable o comunicación previa</h2>
<p>El control del local lo hace el ayuntamiento, con su propia ordenanza. En la mayoría de grandes ciudades, un restaurante se tramita con una <strong>declaración responsable</strong> o una <strong>comunicación previa</strong>: presentas la documentación técnica firmada y puedes empezar, y el ayuntamiento comprueba después. Las actuaciones más complejas requieren una <strong>licencia</strong> previa. Más abajo tienes lo que cambia en cada comunidad.</p>
<div class="callout"><strong>Consejo:</strong> si tienes que hacer obras, el proyecto técnico debe recoger desde el principio la actividad de restaurante (cocina, extracción de humos, aforo). Así no tendrás que modificarlo después.</div>

<h2 id="turismo">4. Trámite turístico de tu comunidad</h2>
<p>En varias comunidades la restauración es una actividad turística y hay que comunicar el inicio de actividad a la consejería de turismo, normalmente con una declaración responsable. Es el caso, por ejemplo, de la Comunidad de Madrid, Andalucía, Baleares y Canarias; en la Comunitat Valenciana la inscripción turística de los restaurantes es voluntaria.</p>

<h2 id="sanitario">5. Registro sanitario, higiene y alérgenos</h2>
<p>Todo negocio que elabora o sirve comida debe estar inscrito en un registro sanitario. Según la actividad, es el <strong>Registro General Sanitario de Empresas Alimentarias y Alimentos</strong> (RGSEAA, regulado por el Real Decreto 191/2011 y gestionado por la <a href="https://aesan.gob.es/fr/registro-sanitario" rel="nofollow">AESAN</a>) o el registro de tu comunidad autónoma, que es donde van la mayoría de bares y restaurantes. Además necesitas:</p>
{hygiene}

<h2 id="terraza">6. Terraza</h2>
<p>La terraza en la vía pública se autoriza aparte de la actividad del local, con su propia solicitud ante el ayuntamiento, y suele tener condiciones de horario, superficie y mobiliario. Si la terraza es importante para tu negocio, pídela con tiempo. Y un detalle que tus clientes valoran: en DuelsEat calculamos a qué horas le da el sol a cada terraza.</p>

<h2 id="comunidades">7. Qué cambia en cada comunidad autónoma</h2>
<p>Pulsa en tu comunidad para ver sus trámites propios. Las que tienen guía completa llevan el enlace al final.</p>
{regions}

<h2 id="checklist">8. Lista de comprobación</h2>
<table class="doc">
  <tr><th>Trámite</th><th>Dónde</th><th>Cuándo</th></tr>
  <tr><td>Comprobar que el local admite restauración</td><td>Ayuntamiento / técnico</td><td>Antes de firmar</td></tr>
  <tr><td>Forma jurídica, alta en Hacienda y Seguridad Social</td><td>Agencia Tributaria y Seguridad Social</td><td>Antes de empezar</td></tr>
  <tr><td>Seguro de responsabilidad civil</td><td>Aseguradora</td><td>Antes de abrir</td></tr>
  <tr><td>Declaración responsable, comunicación o licencia del local</td><td>Ayuntamiento</td><td>Antes de obras y apertura</td></tr>
  <tr><td>Inicio de actividad turística (si tu comunidad lo pide)</td><td>Consejería de turismo</td><td>Al abrir</td></tr>
  <tr><td>Registro sanitario</td><td>Consejería de sanidad</td><td>Antes de abrir</td></tr>
  <tr><td>APPCC, formación en higiene, alérgenos</td><td>El propio negocio</td><td>Antes de abrir</td></tr>
  <tr><td>Terraza</td><td>Ayuntamiento</td><td>Con tiempo, aparte</td></tr>
  <tr><td>Google, TripAdvisor y DuelsEat</td><td>En internet</td><td>Antes de abrir</td></tr>
</table>
<p class="note">Esta guía es orientativa y no sustituye el asesoramiento de un profesional. Los requisitos cambian según el municipio, la comunidad autónoma y el tipo de local.</p>
{promote}
</article>
{form}
<section class="alt"><div class="wrap">
  <h2>Preguntas frecuentes</h2>
  {faq}
</div></section>
"""

REGION_HTML = """
<section class="hero owners"><div class="wrap" style="grid-template-columns:1fr">
  <div>
    <span class="eyebrow"><a href="/abrir-un-restaurante/" style="color:inherit">Abrir un restaurante</a> · {short}</span>
    <h1>Cómo abrir un restaurante en {short}</h1>
    <p class="lead">Los trámites para abrir un bar o restaurante en {name}, paso a paso, con los enlaces oficiales. Y cuando lo tengas, añádelo gratis a DuelsEat para que te descubran desde el primer día.</p>
    <a class="btn peach" href="#anadir">Añadir mi restaurante gratis</a>
  </div>
</div></section>
<article class="doc">
<p class="meta">Equipo de DuelsEat · actualizado el {today} · Válido para {cities} y el resto de municipios de {name}.</p>
<h2>1. Antes de firmar el local</h2>
<p>Comprueba con el ayuntamiento o con un técnico que el planeamiento permite la restauración en ese local, qué trámite te pedirán y si el local ya cumple lo básico (salida de humos, ventilación, accesibilidad, aislamiento acústico, incendios). Un cambio de titularidad de un restaurante anterior suele ser más sencillo que una actividad nueva.</p>
<h2>2. Empresa, Hacienda y Seguridad Social</h2>
<p>Forma jurídica, alta en el censo de Hacienda y en la Seguridad Social, alta del personal antes de que empiece a trabajar y seguro de responsabilidad civil.</p>
<h2>3. El local en el ayuntamiento</h2>
<p>{local}{local_link}</p>
{tourism_block}
<h2>{n_health}. Registro sanitario</h2>
<p>{health}{health_link}</p>
<h2>{n_hyg}. Higiene y alérgenos</h2>
{hygiene}
<h2>{n_ter}. Terraza</h2>
<p>La terraza en la vía pública se pide aparte al ayuntamiento, con sus condiciones de horario, superficie y mobiliario. En DuelsEat calculamos a qué horas le da el sol a cada terraza, algo que tus clientes valoran.</p>
<p class="note">Guía orientativa: no sustituye el asesoramiento profesional y los requisitos cambian según el municipio y el tipo de local. Para el resto de comunidades, consulta la <a href="/abrir-un-restaurante/">guía general para abrir un restaurante en España</a>.</p>
{promote}
</article>
{form}
"""


def ld_article(title, desc, url):
    return {"@context": "https://schema.org", "@type": "Article", "headline": title, "description": desc,
            "inLanguage": "es-ES", "datePublished": "2026-12-26", "dateModified": TODAY,
            "author": {"@type": "Organization", "name": "DuelsEat", "url": BASE},
            "publisher": {"@type": "Organization", "name": "DuelsEat", "logo": {"@type": "ImageObject", "url": BASE + "/img/icon-512.png"}},
            "mainEntityOfPage": url}


def ld_crumbs(items):
    return {"@context": "https://schema.org", "@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": i + 1, "name": n, "item": u} for i, (n, u) in enumerate(items)]}


faq_html = "".join(f"<details><summary>{html.escape(q)}</summary><p>{html.escape(a)}</p></details>" for q, a in OWNER_FAQ)
main_url = BASE + "/abrir-un-restaurante/"
main_title = "Cómo abrir un restaurante en España: trámites y licencias por comunidad | DuelsEat"
main_desc = "Guía para abrir un restaurante en España: local, licencia o declaración responsable, registro sanitario, alérgenos, terraza y lo que cambia en cada comunidad autónoma. Añade tu restaurante gratis."
ld = [ld_article("Cómo abrir un restaurante y que te encuentren desde el primer día", main_desc, main_url),
      {"@context": "https://schema.org", "@type": "FAQPage",
       "mainEntity": [{"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in OWNER_FAQ]},
      ld_crumbs([("DuelsEat", BASE + "/"), ("Abrir un restaurante", main_url)])]
page("abrir-un-restaurante/index.html", main_title, main_desc,
     OWNERS_HTML.replace("{today}", TODAY).replace("{faq}", faq_html).replace("{hygiene}", COMMON_HYGIENE)
     .replace("{regions}", "".join(region_summary(r) for r in REGIONS)).replace("{promote}", PROMOTE)
     .replace("{form}", FORM_HTML.replace("{city}", "")),
     extra=f'<script type="application/ld+json">{json.dumps(ld, ensure_ascii=False)}</script>\n', image="/img/og-restaurantes.png")

for r in REGIONS:
    if not r.get("page"):
        continue
    url = f"{BASE}/abrir-un-restaurante/{r['slug']}/"
    n = 4
    tourism_block = ""
    if r["tourism"]:
        tourism_block = f"<h2>4. Inicio de actividad turística</h2><p>{r['tourism']}{link(r['tourism_link'])}</p>"
        n = 5
    title = f"Cómo abrir un restaurante en {r['short']}: trámites, licencias y registro sanitario | DuelsEat"
    desc = f"Trámites para abrir un bar o restaurante en {r['name']}: ayuntamiento, {'inicio de actividad turística, ' if r['tourism'] else ''}registro sanitario, alérgenos y terraza, con enlaces oficiales. Añade tu restaurante gratis a DuelsEat."
    body = (REGION_HTML.replace("{short}", html.escape(r["short"])).replace("{name}", html.escape(r["name"]))
            .replace("{today}", TODAY).replace("{cities}", html.escape(r["cities"]))
            .replace("{local}", r["local"]).replace("{local_link}", link(r["local_link"]))
            .replace("{tourism_block}", tourism_block)
            .replace("{n_health}", str(n)).replace("{health}", r["health"]).replace("{health_link}", link(r["health_link"]))
            .replace("{n_hyg}", str(n + 1)).replace("{n_ter}", str(n + 2))
            .replace("{hygiene}", COMMON_HYGIENE).replace("{promote}", PROMOTE)
            .replace("{form}", FORM_HTML.replace("{city}", "")))
    ld = [ld_article(f"Cómo abrir un restaurante en {r['short']}", desc, url),
          ld_crumbs([("DuelsEat", BASE + "/"), ("Abrir un restaurante", main_url), (r["short"], url)])]
    page(f"abrir-un-restaurante/{r['slug']}/index.html", title, desc, body,
         extra=f'<script type="application/ld+json">{json.dumps(ld, ensure_ascii=False)}</script>\n', image="/img/og-restaurantes.png")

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
<p>Esta web no usa cookies de seguimiento. Para saber cuántas visitas recibimos, cada página vista se registra de forma anónima (página, web de procedencia, tipo de dispositivo, idioma y zona horaria), sin cookies, sin dirección IP y sin ningún identificador que permita reconocerte. Solo se guarda en tu navegador, mientras la pestaña está abierta, una marca para saber si la visita acaba de empezar. Los formularios guardan los datos que escribes en nuestra base de datos (Google Firebase) solo para lo que indican.</p>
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


# ------------------------------------------------------------- Medición propia
# Medición de visitas sin cookies ni identificadores: cada página vista se guarda como un
# evento anónimo (página, de dónde viene, campaña, tipo de dispositivo, idioma y zona horaria).
# sessionStorage solo recuerda en esta pestaña si la visita ya empezó, para contar sesiones y
# páginas de entrada; no sale del navegador. El cálculo diario lo agrega y borra lo antiguo.
M_JS = r"""import { initializeApp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js";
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
"""
with open(os.path.join(OUT, "m.js"), "w", encoding="utf-8") as f:
    f.write(M_JS)


# ------------------------------------------------------------ Mapa del sol
SOL = f"""
<section class="sol-head"><div class="wrap">
  <span class="eyebrow" data-t="badge">☀️ Gratis y sin registro</span>
  <h1 data-t="title">Terrazas al sol ahora</h1>
  <p class="lead" data-t="lead">Todas las terrazas de la ciudad, con el sol y la sombra calculados según los edificios de alrededor. Mueve la hora para planear.</p>
</div></section>
<section class="sol-wrap"><div class="wrap" id="sol-app" data-data="https://data.{DOMAIN},https://duelseat-prod-data.web.app" data-app="{APP}">
  <div class="sol-controls">
    <label class="sol-city"><span data-t="city">Ciudad</span> <select id="sol-city" aria-label="Ciudad"></select></label>
    <button class="chip on" data-day="0" data-t="today">Hoy</button>
    <button class="chip" data-day="1" data-t="tomorrow">Mañana</button>
    <button class="chip" id="sol-now" data-t="now">Ahora</button>
    <button class="chip" id="sol-near" data-t="near">Cerca de mí</button>
  </div>
  <div class="sol-time"><b id="sol-label">Hoy</b><input id="sol-time" type="range" min="420" max="1320" step="15" aria-label="Hora"></div>
  <div id="sol-map" role="application" aria-label="Mapa de terrazas"></div>
  <p id="sol-status" class="sol-status" aria-live="polite"></p>
  <div class="sol-cta"><span data-t="cta">¿Quieres saber qué terraza prefieren tus amigos? Prueba DuelsEat, es gratis.</span>
    <a class="btn peach" href="{APP}" data-t="ctaBtn">Abrir la app</a></div>
</div></section>
<section><div class="wrap doc-narrow">
  <h2 data-t="how">¿Cómo se calcula?</h2>
  <div data-lang="en" hidden>
  <p>For each terrace we compute its <b>horizon</b>: how high the surrounding buildings rise in all 360 directions, using the
  footprint and number of floors of every building in Spain's <b>Cadastre</b>. Your browser then works out where the sun is at
  each moment (NOAA algorithm) and compares it with that horizon. If the sun is above the rooftops, there's sun.</p>
  <p>Madrid terraces come from the City Council's official census (with umbrellas, awnings and heaters); Barcelona from its open
  data; the rest of Spain from OpenStreetMap. Clouds, open awnings and most trees are not taken into account yet. The Basque
  Country and Navarre have their own cadastre and are not included yet.</p>
  </div>
  <div data-lang="es">
  <p>Para cada terraza calculamos su <b>horizonte</b>: la altura de los edificios que la rodean en las 360 direcciones,
  a partir de la huella y las plantas de cada edificio del <b>Catastro</b>. Después, tu navegador calcula dónde está el sol
  en cada momento (algoritmo de la NOAA) y lo compara con ese horizonte. Si el sol queda por encima de los edificios, hay sol.</p>
  <p>Las terrazas de Madrid salen del censo oficial del Ayuntamiento (con sombrillas, toldos y estufas); las de Barcelona, de sus
  datos abiertos, y en el resto de España, de OpenStreetMap. No tenemos en cuenta nubes, toldos abiertos ni, de momento, todos los árboles. País Vasco y Navarra tienen
  catastro propio y aún no están.</p>
  </div>
  <p class="small">Datos: Dirección General del Catastro, Ayuntamiento de Madrid y Ajuntament de Barcelona (datos abiertos), © colaboradores de OpenStreetMap.
  Mapa: © colaboradores de OpenStreetMap. <a href="/guias/terrazas-al-sol.html">Guía: cómo encontrar terrazas al sol</a>.</p>
</div></section>
<script src="/vendor/leaflet/leaflet.js" defer></script>
<script src="/sol.js" defer></script>
"""
page("sol/index.html", "Terrazas al sol ahora: mapa en directo · DuelsEat",
     "Mapa gratuito de terrazas con sol o sombra en Madrid y el resto de España, calculado con los edificios del Catastro. Mueve la hora y planea.",
     SOL, extra='<link rel="stylesheet" href="/vendor/leaflet/leaflet.css">')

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
