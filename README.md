# DuelsEat

Apunta restaurantes, valóralos y reta a los tuyos en **duelos**: cada uno propone sitios, vais juntos, todos puntuáis en secreto y al final se ve quién elige mejor.

Flutter (web, Android, iOS) + Firebase (Auth, Firestore, Hosting), todo en el **plan gratuito**. Compila y despliega GitHub Actions: no hace falta instalar nada en local.

| Entorno | URL | Cuándo se publica |
|---|---|---|
| Pruebas | https://duelseat-dev.web.app | Cada push a `main` |
| Producción | https://duelseat-prod.web.app | Manual: *Actions → Deploy PROD → Run workflow* |

## Qué hay en la v0.1

- Login con Google y con email/contraseña (con recuperar contraseña).
- Perfil: alias, foto (comprimida y guardada en Firestore), ciudad y "sobre mí". Eliminar cuenta.
- **Mis sitios**: pendientes y visitados, con valoración de 0 a 5 estrellas (medias estrellas y "No aplica") por apartados.
- **Listas compartidas** con código de invitación: pendientes/visitados y la nota de cada miembro.
- **Duelos** (2–10 personas):
  - Fin por tiempo (1 semana, 2 semanas, 1 mes, 3 meses u otra fecha) o por nº de restaurantes por persona.
  - Apartados elegibles + apartados propios. Premio para el ganador. Regla de victoria: nota de los demás o nota total.
  - Sala de espera con código → el creador lo empieza → proponer, puntuar en secreto → cierre automático.
  - Resultados: ganador, clasificación, premios de broma (el más agarrado, el Lobo de Wall Street, MasterChef…), tabla por apartados con y sin la nota propia. Nunca se muestran las notas individuales.

## Estructura

```
lib/
  main.dart                  arranque
  firebase_options.dart      config dev/prod (--dart-define=ENV=dev|prod)
  models/                    perfil, restaurante, lista/duelo, apartados
  logic/duel_scoring.dart    cálculo de resultados (Dart puro, con tests)
  logic/awards.dart          premios de broma
  services/                  auth y Firestore
  screens/ widgets/          interfaz
test/                        tests de la lógica del duelo
firestore.rules              reglas de seguridad (se despliegan solas)
.github/workflows/           deploy-dev, deploy-prod y check (PRs)
```

### Datos (Firestore)

```
users/{uid}                        perfil
users/{uid}/restaurants/{id}       restaurantes personales (privado)
lists/{id}                         lista compartida o duelo
lists/{id}/restaurants/{rid}       restaurantes / propuestas (ratedBy = quién ya puntuó)
lists/{id}/ratings/{rid}_{uid}     nota de cada miembro
invites/{code}                     código de invitación → lista
```

### Cómo se calcula el duelo

Para cada restaurante y apartado se hace la media de las notas (sin contar "No aplica"); la nota del restaurante es la media de sus apartados; la de cada participante, la media de sus restaurantes (todos pesan igual). Se calcula con la nota propia y sin ella.

**Limitación conocida (plan gratuito):** los resultados los calcula la propia app al terminar el duelo, así que, técnicamente, un participante con conocimientos podría leer las notas individuales una vez terminado. La app no las muestra. Para un secreto total habría que mover el cálculo a una Cloud Function (plan Blaze).

## Configuración necesaria (una vez)

En GitHub → *Settings → Secrets and variables → Actions → Secrets*:

- `FIREBASE_SA_DEV`: JSON de la cuenta de servicio `github-deploy` de `duelseat-dev`.
- `FIREBASE_SA_PROD`: lo mismo para `duelseat-prod`.

Roles de la cuenta de servicio: Administrador de Firebase, Usuario de cuenta de servicio y Visualizador de claves de API.

## Pendiente

- Android/iOS: registrar las apps en Firebase y generar las carpetas de plataforma desde CI.
- Login con Apple (cuando haya cuenta de Apple Developer).
- Notificaciones, fotos de platos, búsqueda de restaurantes con mapa.


## Métricas y monetización (v0.3)

- **Medición propia** (sin cookies ni terceros): `activity/{uid}_{día}` cuando el usuario abre la app y `events/` para acciones clave (`booking_click`, `voucher_interest`, `join_code`, `place_search`, `invite_copy`, `contact_click`). Los clientes solo escriben.
- **Cálculo diario** (`.github/workflows/metrics.yml`, `tool/metrics/compute.mjs`): usuarios, DAU/WAU/MAU, retención D1/D7/D30, duelos, restaurantes, social y monetización → `stats/latest` + histórico, copia JSON en la rama `metrics`. Borra datos de uso de más de 13 meses y de cuentas eliminadas.
- **Media DuelsEat** (`restaurantStats/`): medias anónimas por restaurante solo con ≥ 5 personas; duelos solo cuando han terminado; respeta el interruptor de privacidad del perfil.
- **Administradores**: variable de repositorio `ADMIN_EMAILS` (emails separados por comas). Ven *Perfil → Métricas (admin)*.
- **Monetización preparada**: botón Reservar en las fichas (medido), prueba de interés del bono del premio en los resultados del duelo.
- **Legal (borrador)**: `web/legal/privacidad.html` y `web/legal/terminos.html`, pendientes de datos del responsable y revisión por abogado.
