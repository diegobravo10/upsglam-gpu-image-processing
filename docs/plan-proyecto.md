# UPSGlam · Plan de trabajo

> Proyecto de interciclo �?" Computación Paralela (Período 69)
> Plataforma móvil de imágenes con procesamiento paralelo en GPU.
>
> **Cierre de entrega:** lunes 30/11/2026, 17:59 (según `data/guia.pdf`).

---

## Estado actual vs. lo que pide la guía

| Actividad | Estado |
|---|---|
| 1. Filtros PyCUDA (6 + efecto UPS) | **Hecho** (6 oficiales + `glitch`/`neon` extra) |
| 2. Servicio REST GPU Python | **Hecho** (cola, métricas, errores, aislamiento) |
| 3. Backend Spring WebFlux + Supabase | **Implementado** (compila; falta prueba e2e con Supabase real) |
| 4. Storage + distribución de imágenes | **Implementado** (originals/processed + URLs firmadas desde el backend) |
| 5. App móvil Flutter (+ APK) | Hecho: código + app-release.apk; falta Supabase real y prueba en dispositivo |
| 6. Docker Compose backend + GPU, README | **Parcial** (compose gpu+backend, `.env.example`; falta levantar y README raíz) |
| Validación + carga/estrés/recuperación | **Falta** (`load-tests/` vacío) |
| Informe PDF, SQL, diagrama, presentación | **Falta** (`docs/` vacío) |

Filtros GPU ya disponibles: `media`, `nitidez`, `laplaciano`, `salesiano`, `montaje_don_bosco`, `comic` (oficiales) + `glitch`, `neon` (extras).

---

## Progreso de ejecución

- [x] **Fase 1 · Supabase** �?" esquema, RLS, Storage, Realtime, seed de filtros y README en `supabase/` (validado contra PostgreSQL 15).
- [~] Fase 2 · Backend Spring WebFlux �?" código completo + `mvn package` OK (pendiente prueba e2e con Supabase real)
- [~] Fase 3 · App Flutter: código + APK release OK; falta configurar credenciales y probar en dispositivo
- [ ] Fase 4 · Integración Docker + documentación
- [ ] Fase 5 · Validación y pruebas de carga
- [ ] Fase 6 · Entregables finales

---

## Arquitectura objetivo

```
Flutter (APK) �"?�"?HTTP�"?�"?�-� Spring WebFlux (integrador) �"?�"?WebClient�"?�"?�-� gpu-service (PyCUDA)
     �",                        �",
     �""�"?�"?Auth/Realtime�"?�"?�"?�"?�"?�"?�"?�"?�"?�"��"?�"?�-� Supabase (Auth + PostgreSQL + Storage + Realtime)
```

Responsabilidades:
- **Flutter:** autenticación, subida de imagen, selección de filtro/parámetros, visualización de estado, historial, feed y funciones sociales.
- **Spring WebFlux (integrador):** valida identidad (JWT Supabase), orquesta el flujo con el servicio GPU, persiste historial y métricas, gestiona Storage y expone la API para la app.
- **gpu-service (Python + PyCUDA):** ejecuta los kernels propios en la GPU y devuelve la imagen + métricas.
- **Supabase:** Auth, PostgreSQL (modelo relacional), Storage (imágenes) y Realtime (likes/comentarios/feed).

---

## Plan por fases (orden = camino crítico)

### Fase 1 · Supabase (base de todo) �?" primero

- Crear proyecto Supabase.
- Buckets de Storage: `originals` (privado) y `processed` (privado/público según permisos).
- `supabase/schema.sql` + políticas **RLS**. Tablas:
  - `profiles` (id = `auth.uid`, username, avatar_url, created_at)
  - `filters` (code, name, category, params_json, official)
  - `processing_requests` (id, user_id, filter_code, params, original_path, result_path, status, block, grid, total_threads, gpu_time_ms, h2d_ms, d2h_ms, timings_json, error, created_at)
  - `posts` (id, user_id, request_id, caption, image_path, created_at)
  - `comments` (id, post_id, user_id, body, created_at)
  - `likes` (post_id, user_id, PK compuesta, created_at)
- RLS: cada usuario solo modifica sus filas; lectura de posts públicos; Storage con políticas por dueño.
- Activar Realtime en `comments`, `likes`, `posts`.

**Aceptación:** schema reproducible desde cero; RLS impide modificar/publicar recursos ajenos.

---

### Fase 2 · Backend Spring WebFlux (integrador)

- Stack: Spring Boot 3.x + Java 21 (`WebFlux`, `WebClient`, `Spring Data R2DBC`, `spring-boot-starter-oauth2-resource-server` para validar el JWT de Supabase vía JWKS).
- Endpoints REST documentados:
  - `GET /api/filters` �?" proxy de `/filters` del GPU.
  - `POST /api/process` (multipart: imagen + filtro + params) �?" sube original a Storage, crea `processing_requests`, llama `GPU_SERVICE_URL`, sube resultado, persiste métricas y devuelve la solicitud.
  - `GET /api/requests/{id}` · `GET /api/me/history` · `GET /api/me/profile`.
  - `POST /api/posts`, `GET /api/feed`, `PATCH/DELETE /api/posts/{id}` (solo dueño).
  - `POST/DELETE /api/posts/{id}/likes`, `POST /api/posts/{id}/comments`.
- No bloqueante: `Mono/Flux`; manejo de `503/504/409`, timeouts y reintentos controlados.
- Persistir **siempre** las métricas GPU correlacionadas por `request_id` + `user_id`.
- `backend/Dockerfile` (multi-stage) + servicio en compose con `GPU_SERVICE_URL=http://gpu-service:8000` (nunca `localhost`).

**Aceptación:** flujo autenticado `subir �?' procesar �?' persistir historial/métricas �?' publicar` funcionando; documentación de endpoints, campos y errores.

---

### Fase 3 · App Flutter (obligatoria, APK)

- Paquetes: `supabase_flutter` (auth + realtime + storage), `image_picker`, `http`/`dio`, `flutter_riverpod`, `cached_network_image`, `shared_preferences`.
- Pantallas:
  - Login / Registro
  - Feed (Realtime)
  - Subir / Procesar (imagen + filtro + parámetros)
  - Historial
  - Detalle de post (likes / comentarios)
  - Perfil
  - Ajustes (URL de API)
- Flujo de procesamiento: elegir imagen �?' elegir filtro y parámetros (desde `/api/filters`) �?' enviar �?' mostrar **estado** (`QUEUED`/`PROCESSING`/`DONE`/`FAILED`) �?' original vs resultado �?' guardar/descargar �?' publicar.
- Prevención de envíos duplicados: botón bloqueado + `request_id` idempotente.
- URL de API configurable vía `--dart-define=API_URL=...` + campo en Ajustes.
- Compilar `app-release.apk` instalable.

**Aceptación:** flujo completo desde la APK: iniciar sesión �?' cargar �?' procesar �?' visualizar �?' guardar �?' publicar �?' consultar en el feed.

---

### Fase 4 · Integración Docker + documentación

- Añadir `backend` a `docker-compose.yml` (red `upsglam-net`, `depends_on: gpu-service: condition: service_healthy`).
- `README.md` raíz: arquitectura, configuración de Supabase, variables de entorno, build/run/test.
- Completar `.env.example` (backend y Flutter).
- `docs/`: diagrama ER + script SQL/migraciones.

**Aceptación:** `docker compose up` levanta backend + GPU; acceso desde otro dispositivo demostrado.

---

### Fase 5 · Validación y pruebas de carga

Checklist funcional de la guía:
- 6 filtros con entradas conocidas (valores antes del recorte cuando aplique).
- Uso real de GPU: logs por `request_id` con kernels, block, grid, hilos y tiempo.
- Flujo completo desde APK.
- Aislamiento: 2 usuarios con imágenes distintas, simultáneos.
- Entradas inválidas (archivo no válido, excede límites, filtro desconocido, parámetros no permitidos).
- Acceso y funciones sociales (permisos, likes/comentarios entre dos sesiones).
- Historial, métricas y modelo relacional.
- Recuperación tras una solicitud fallida.

Carga / estrés / recuperación con **k6** (más rápido de escribir que JMeter):
- Login de usuarios de prueba �?' subir imagen fija �?' consultar tarea �?' descargar resultado.
- **Carga:** 3 niveles de VUs (ej. 5/15/30) por ventana fija documentada.
- **Estrés:** rampa progresiva hasta degradación/límite definido.
- **Recuperación:** bajar carga y repetir solicitudes válidas.
- Métricas: p50, p95, procesamientos exitosos/s, errores y rechazos; salida CSV/JSON; calentamiento separado.

**Aceptación:** scripts reproducibles, datos/configuración documentados, resultados exportados y análisis con evidencia.

---

### Fase 6 · Entregables finales

- Informe **PDF**: objetivo, arquitectura, modelo relacional, responsabilidades, filtros y efecto UPS, paralelización, entorno, pruebas funcionales, metodología y resultados de carga/estrés/recuperación, tablas, gráficas, análisis, limitaciones, conclusiones y contribuciones.
- **APK** instalable con instrucciones de configuración de la API.
- **Presentación** + demostración desde la APK (incluye efecto UPS e interacción entre usuarios).
- Evidencias y pruebas automatizadas subidas al AVAC; acceso al repositorio en el informe.

---

## Recomendación por el poco tiempo

Priorizar un **vertical slice funcional** (lo que más pesa en la rúbrica):

1. Supabase schema (Fase 1)
2. Backend auth + `/api/process` + posts/feed (Fase 2)
3. Flutter auth + upload + procesar + publicar + feed (Fase 3)
4. Realtime (likes/comentarios)
5. k6 (Fase 5)
6. Informe + presentación (Fase 6)

Los filtros GPU (5 pts) ya están: no romperlos y documentarlos.

---

## Mapa entregables �?" rúbrica

| Criterio (pts) | Evidencia |
|---|---|
| 1. Procesamiento paralelo PyCUDA (5) | Kernels, 6 filtros + UPS, docs de paralelización, logs de uso real de GPU |
| 2. Validación y rendimiento (4) | Pruebas funcionales + k6 (carga/estrés/recuperación), CSV/JSON, gráficas |
| 3. Integración funcional (4) | APK + WebFlux + PyCUDA + Supabase; auth, perfil, feed, likes, comentarios realtime; historial/métricas |
| 4. Despliegue y reproducibilidad (2) | Dockerfile(s), compose, README, `.env.example`, diagrama, SQL/migraciones, acceso remoto |
| 5. Presentación y defensa (5) | Diapositivas, demo desde APK, defensa individual |


## Handoff / notas para otra sesion

Estado al cerrar esta sesion (2026-11-30):
- Fase 1 (Supabase SQL + RLS + realtime + seed): lista en `supabase/`.
- Fase 2 (backend Spring WebFlux): compila con Maven 3.9.9 (wrapper incluido); imagen Docker `upsglam/backend:1.0` construida; `docker compose config --quiet` OK con warnings por variables Supabase no definidas.
- Fase 3 (Flutter): `flutter analyze` sin issues, 3 tests OK, APK release generada en `mobile/build/app/outputs/flutter-apk/app-release.apk` (21,9 MB).
- No se hicieron commits; revisar `git status` antes de continuar.

Pendiente / hacer en otra sesion:
1. Configurar Supabase real:
   - Copiar `.env.example` a `.env` y llenar SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_JWT_SECRET o JWKS, SUPABASE_DB_URL (R2DBC, puerto directo 5432), buckets y service key.
   - Aplicar SQL en orden: `supabase/schema.sql`, `storage.sql`, `realtime.sql`, `seed.sql` (ver `supabase/README.md`).
2. Recompilar la APK con valores reales (la actual usa placeholders):
   `flutter build apk --release --dart-define=API_URL=http://<IP_LAN>:8080 --dart-define=SUPABASE_URL=https://<proyecto>.supabase.co --dart-define=SUPABASE_ANON_KEY=<anon-key>`
   - Emulador: `http://10.0.2.2:8080`. Dispositivo fisico: IP LAN del servidor, misma red.
   - `API_URL` tambien se puede cambiar en la pantalla Ajustes sin recompilar; SUPABASE_URL y la key requieren rebuild.
3. Levantar stack y probar e2e (quedo pospuesto por el usuario):
   `docker compose up -d --build`
   Verificar `gpu-service` healthcheck, `/actuator/health`, login/registro desde la APK, procesar imagen, historial/metricas, feed, likes/comentarios realtime.
4. Instalar la APK en dispositivo/emulador; no se probo en ejecucion real.
5. Opcional pero rubrica: cargo/estres con k6 y evidencias (CSV/JSON + graficas), diagrama, README raiz y diapositivas/defensa.

Entorno / detalles utiles:
- Java 21.0.6; Maven wrapper en `backend/` (`./mvnw.cmd` -> 3.9.9); Docker 28.5.1; Flutter 3.19.6 / Dart 3.3.4.
- Android SDK 34 instalado en `%LOCALAPPDATA%\Android\Sdk` y registrado con `flutter config --android-sdk`; licenses aceptadas; build tools 30.0.3 y 34.0.0.
- Durante `assembleRelease` aparecen warnings de Kotlin metadata (1.8.0 vs 1.6.0) pero la compilacion termina OK; no bloquean.
- Fecha limite: lunes 30/11/2026, 17:59 (segun `data/guia.pdf`).
- Codigo principal: `mobile/lib/` (config, core, screens), `backend/src/main/java/ec/edu/ups/upsglam/`, `gpu-service/`, `supabase/`.