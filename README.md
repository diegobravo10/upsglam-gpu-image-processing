# UPSGlam · Plataforma móvil de imágenes con Procesamiento Paralelo en GPU

Proyecto de interciclo · Computación Paralela · Universidad Politécnica Salesiana · Período 69

UPSGlam es una red social de fotos para la comunidad UPS. Los usuarios toman o cargan una imagen, le aplican **filtros calculados en GPU con kernels CUDA propios (PyCUDA)** y comparten el resultado en un feed con likes, comentarios, historias, mensajes y **Misiones Universitarias**.

| | |
|---|---|
| App móvil | Flutter (Android) · `mobile/` |
| Backend integrador | Java 21 + Spring WebFlux · `backend/` |
| Servicio de procesamiento | Python + FastAPI + **PyCUDA** · `gpu-service/` |
| Datos, login, archivos y tiempo real | Supabase (Auth, PostgreSQL, Storage, Realtime) · `supabase/` |
| Despliegue | Docker Compose con acceso a GPU NVIDIA + Cloudflare Tunnel |

---

## 1. Arquitectura

```
 Celular (APK Flutter)
   │  HTTPS  https://upsglam.bravoserver.fun  (o http://<IP-LAN>:8080)
   ▼
 Cloudflare Tunnel ──► upsglam-backend  (Spring WebFlux :8080)
                         │  http://gpu-service:8000   (red interna de Docker, nunca localhost)
                         ▼
                       upsglam-gpu  (FastAPI + PyCUDA :8000) ──► GPU NVIDIA
                         
 Backend ──► Supabase PostgreSQL (R2DBC) · Supabase Storage (REST) · valida JWT de Supabase Auth
 App     ──► Supabase Auth (login/registro) · Supabase Realtime (likes, comentarios, mensajes en vivo)
```

**Responsabilidades**

| Componente | Responsabilidad |
|---|---|
| **App Flutter** | Autenticación, cámara y galería, selección de filtro y parámetros, estado de la solicitud, comparación antes/después, guardado en galería, feed, perfil, historial, likes, comentarios, historias, mensajes y misiones. |
| **Backend WebFlux** | Valida la identidad (JWT de Supabase), orquesta el procesamiento (Storage → servicio GPU → Storage → BD), persiste historial y métricas GPU, aplica permisos de propietario y expone la API REST de la app. Es no bloqueante de punta a punta. |
| **Servicio GPU** | Valida la imagen y los parámetros, encola la solicitud, ejecuta los kernels CUDA propios en un único hilo dueño del contexto CUDA, mide con eventos CUDA y devuelve la imagen y las métricas. |
| **Supabase** | Usuarios y contraseñas (Auth), modelo relacional con RLS (PostgreSQL), imágenes originales y procesadas (Storage) y notificaciones en vivo (Realtime). |

**Flujo de una solicitud:** `POST /api/process` → el backend valida el JWT → registra `processing_requests` (QUEUED) → sube el original a Storage → llama a `gpu-service` con el mismo `request_id` → kernels CUDA → descarga el resultado → lo sube a Storage → guarda las métricas (DONE) → libera la tarea en el servicio GPU → responde a la app con la URL firmada y las métricas. El **`request_id`** une la fila de la BD, los logs del servicio GPU y la respuesta.

---

## 2. Filtros en GPU (kernels propios con PyCUDA)

| # | Filtro | Tipo | Operación |
|---|---|---|---|
| 1 | **Media** | Convolución | Máscara k×k de coeficientes 1/k² (k impar 3–15). Bordes: replicar, espejo o cero |
| 2 | **Nitidez** | Convolución | Centro 1+4a (o 1+8a), vecinos −a; la suma de coeficientes es 1 |
| 3 | **Laplaciano** | Convolución | Máscara de 4 u 8 vecinos (suma 0) sobre escala de grises; visualización \|v\|·g o v·g+128 |
| 4 | **Montaje Don Bosco** *(identidad UPS)* | Detección + convolución + composición | Detección de piel con reducción paralela en memoria compartida, desenfoque del fondo (media k×k) y silueta de Don Bosco con colores institucionales mezclada sobre el rostro |
| 5 | **Firma Don Bosco** *(identidad UPS)* | Convolución + composición | Nitidez 3×3 + firma de Don Bosco con sombra (gaussiana k×k en GPU) sobre un velo degradado |
| 6 | **Cómic pop-art** | Sobel + transformación de color | Bordes Sobel como tinta, posterización y semitono a 45° |
| — | Glitch, Neón | Extras | No cuentan entre los seis evaluados |

- **Paralelización:** un hilo por píxel, bloques de 16×16 = 256 hilos y grid de ⌈W/16⌉×⌈H/16⌉; los hilos fuera de la imagen terminan con `if (x>=W || y>=H) return;`. La máscara de convolución vive en memoria `__constant__`, el resultado intermedio en `float32` y la salida en `uint8`.
- **Métricas por solicitud:** filtro, ancho, alto, bloque, grid, total de hilos (todas las dimensiones), número de kernels, tiempo GPU con eventos CUDA (ms), transferencias CPU→GPU y GPU→CPU, y estado. Si falla antes de lanzar un kernel, las métricas quedan en `null`.
- Detalle de cada kernel, de la política de concurrencia y de los errores: **[gpu-service/README.md](gpu-service/README.md)**.

---

## 3. Funciones de la app

- Registro, inicio y cierre de sesión (Supabase Auth).
- **Cámara a pantalla completa**; el filtro se aplica al tocarlo y se ajustan sus parámetros. Comparador antes/después y guardado en la galería.
- Publicar, editar y eliminar publicaciones propias; **feed cronológico**; likes y comentarios **en tiempo real**.
- Perfil, seguidores y seguidos, búsqueda de personas, Explorar y publicaciones guardadas.
- **Historias** de 24 h con contador de vistas, y **mensajes directos** en tiempo real (se pueden compartir publicaciones).
- Notificaciones de likes, comentarios y nuevos seguidores.
- **Misiones Universitarias:** retos con lugar de la U y filtro requerido; otorgan XP y suben de nivel (el backend valida el filtro y evita puntos duplicados).
- Historial de procesamientos con estado y detalles técnicos (Ajustes → Mis procesamientos).
- URL de la API configurable (Ajustes).

---

## 4. Estructura del repositorio

```
├── docker-compose.yml   ← gpu-service + backend + túnel (perfil "public")
├── .env.example         ← variables necesarias (sin credenciales reales)
├── gpu-service/         ← kernels CUDA (upsglam_gpu/kernels), motor PyCUDA, API FastAPI, pruebas
├── backend/             ← Spring WebFlux: web/ service/ repository/ config/
├── mobile/              ← app Flutter: lib/screens, lib/widgets, lib/core
├── supabase/            ← SQL: esquema, RLS, Storage, Realtime, datos iniciales, social y misiones
├── load-tests/          ← pruebas de carga, estrés y recuperación
└── docs/                ← documentación y evidencias
```

---

## 5. Entorno utilizado

| Elemento | Versión / configuración |
|---|---|
| GPU | NVIDIA GeForce RTX 4070 Laptop · 8 GB · compute capability 8.9 |
| Controlador NVIDIA | 617.42 (CUDA 13.4 en el controlador) |
| CUDA en el contenedor | `nvidia/cuda:12.6.3-devel-ubuntu24.04` |
| CPU / RAM | Intel Core Ultra 9 185H · 31.5 GB |
| Sistema operativo | Windows 11 Home 10.0.26300 + Docker Desktop (WSL 2) |
| Python / PyCUDA | 3.12 · PyCUDA 2026.1 · NumPy 2.5.1 · FastAPI 0.165 |
| Java / Spring | Java 21 · Spring Boot 3 + WebFlux + R2DBC |
| Docker | 29.6.2 con soporte de GPU (`deploy.resources.reservations.devices: driver nvidia`) |
| Flutter / Dart | 3.50.1 / 3.14 · Android Gradle Plugin 9.3.1 · Gradle 9.5 |

**Exponer la GPU al contenedor:** Docker Desktop con backend WSL 2 y un controlador NVIDIA reciente; el `docker-compose.yml` reserva la GPU con `driver: nvidia, count: 1, capabilities: [gpu]`. Comprobación: `docker exec upsglam-gpu nvidia-smi`.

---

## 6. Configuración de Supabase

1. Crear un proyecto en [supabase.com](https://supabase.com).
2. En **SQL Editor**, ejecutar en orden: `schema.sql` → `storage.sql` → `realtime.sql` → `seed.sql` → `social.sql` → `missions.sql` (carpeta `supabase/`).
3. **Authentication → Sign In / Providers → Email:** proveedor activado. Para pruebas, desactivar *Confirm email*.
4. **Settings → API Keys:** copiar la *publishable key* (anon) y la *secret key* (service role).
5. **Connect → Session pooler:** copiar el host y el usuario de la base de datos (puerto 5432).
6. Los tokens se firman con **ES256 (JWKS)**: dejar `SUPABASE_JWT_SECRET` vacío; el backend obtiene las claves públicas de `SUPABASE_URL`.

Modelo relacional ([diagrama](docs/modelo-relacional.md)): `profiles` (1:1 con `auth.users`), `filters`, `processing_requests` (historial + métricas GPU), `posts`, `comments`, `likes` (PK compuesta), `follows`, `saves`, `stories`, `story_views`, `conversations`, `conversation_members`, `messages`, `missions` y `user_missions`. Todas con **RLS**. Detalle en [supabase/README.md](supabase/README.md).

---

## 7. Variables de entorno

Copiar `.env.example` a `.env` y completar. **El `.env` nunca se sube al repositorio.**

| Variable | Uso |
|---|---|
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | Proyecto de Supabase (la *anon key* también va en la APK) |
| `SUPABASE_SERVICE_ROLE_KEY` | Solo backend (Storage). **Nunca en la APK** |
| `SUPABASE_JWT_SECRET` / `SUPABASE_JWKS_URI` | Vacíos con JWKS (ES256) |
| `SUPABASE_DB_URL`, `SUPABASE_DB_USER`, `SUPABASE_DB_PASSWORD` | `r2dbc:postgresql://aws-…pooler.supabase.com:5432/postgres` |
| `SUPABASE_ORIGINALS_BUCKET`, `SUPABASE_PROCESSED_BUCKET` | `originals`, `processed` |
| `GPU_QUEUE_CAPACITY`, `GPU_MAX_IMAGE_MB`, `GPU_MAX_SIDE_PX` | Límites del servicio GPU (16 en cola, 10 MB, 4096 px) |
| `R2DBC_POOL_MAX_SIZE` | Conexiones del backend a PostgreSQL (10). Es el cuello de botella medido en las pruebas de carga |
| `LOADTEST_PASSWORD` | Contraseña de las cuentas de prueba `loadtestNN@upsglam.test` (validación y carga) |
| `COMPOSE_PROFILES=public`, `CLOUDFLARE_TUNNEL_TOKEN` | Opcional: publica el backend en el dominio (sin token, `docker compose up` funciona igual) |

---

## 8. Construir y ejecutar

```bash
# Servicios (desde la raíz; requiere Docker Desktop con GPU NVIDIA)
docker compose up -d --build
docker compose ps                                  # upsglam-gpu, upsglam-backend (y upsglam-tunnel)
curl http://localhost:8080/actuator/health          # {"status":"UP"}
curl http://localhost:8000/health                   # GPU detectada, cpu_fallback:false
docker compose down                                 # apagar
```

**App móvil (APK):**
```bash
cd mobile
flutter pub get
flutter build apk --debug \
  --dart-define=SUPABASE_URL=https://<proyecto>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-key> \
  --dart-define=API_URL=https://upsglam.bravoserver.fun     # o http://<IP-LAN>:8080
```
La URL de la API también se cambia dentro de la app: **Perfil → ☰ → Ajustes**. En el emulador de Android, usar `http://10.0.2.2:8080`.

**Acceso desde otro dispositivo:**
- **Red local:** `http://<IP-de-la-laptop>:8080`, con el puerto 8080 abierto en el firewall.
- **Remoto:** Cloudflare Tunnel en `https://upsglam.bravoserver.fun`. Solo se publica el backend; el servicio GPU queda en la red interna.

---

## 9. Pruebas

| Qué | Cómo | Resultado / evidencia |
|---|---|---|
| Pruebas unitarias de filtros y servicio GPU (entradas de resultado conocido, límites, cola, aislamiento, sin GPU) | `docker exec upsglam-gpu python -m pytest -v -p no:cacheprovider` | `validation/evidence/V1_filtros/pytest_gpu.txt` |
| **Validación funcional** (8 pruebas de la rúbrica contra el sistema desplegado: filtros, uso real de GPU, flujo completo, aislamiento, entradas inválidas, permisos y social con Realtime, historial y métricas, recuperación) | `py validation/run_functional.py` | [validation/VALIDACION_FUNCIONAL.md](validation/VALIDACION_FUNCIONAL.md) |
| Flujo completo desde la **APK** (demostración) | Lista de pasos y capturas | [validation/apk/README.md](validation/apk/README.md) |
| **Carga, estrés y recuperación** (k6, usuarios autenticados, API de la app) | ver [load-tests/README.md](load-tests/README.md) | [load-tests/results/RESULTADOS.md](load-tests/results/RESULTADOS.md) · [ANALISIS.md](load-tests/results/ANALISIS.md) |
| Concurrencia directa contra el servicio GPU (diagnóstico) | `docker exec upsglam-gpu python scripts/smoke_concurrency.py --users 4 --requests 40` | [docs/pruebas-carga-estres-recuperacion.md](docs/pruebas-carga-estres-recuperacion.md) |

Las pruebas de validación y de carga usan cuentas de prueba `loadtestNN@upsglam.test`, que se crean con
`py load-tests/scripts/provision_users.py` (requiere `SUPABASE_SERVICE_ROLE_KEY` y `LOADTEST_PASSWORD` en `.env`).

Evidencia de uso real de la GPU: `docker logs upsglam-gpu` o `gpu-service/logs/gpu-service.log`. Cada
solicitud registra `request_received → request_queued → gpu_start → gpu_done → request_finished` con el
mismo `request_id`, junto con el dispositivo, los kernels, el grid, el bloque, los hilos y el tiempo.

---

## 10. Concurrencia, errores y archivos

- **Concurrencia:** el servicio GPU acepta solicitudes en paralelo, pero un **único hilo ejecuta los kernels**, porque el contexto CUDA pertenece a ese hilo y la máscara `__constant__` es compartida. Las demás esperan en una **cola FIFO de 16**; si se llena, se responde **503 QUEUE_FULL** con `Retry-After`. El backend marca esa solicitud como `REJECTED`.
- **Validación:** se revisa la firma real del archivo (un `.txt` renombrado da 415), el tamaño (413), las dimensiones (413), el filtro (400) y los parámetros (422). Sin GPU, se responde 503 con diagnóstico y **nunca se procesa en CPU**.
- **Recuperación:** después de un error CUDA se verifica el contexto y, si quedó dañado, se recrea; el servicio sigue atendiendo.
- **Archivos temporales y fallidos:** el original se guarda en `originals/{user}/{request}`. El resultado vive en memoria del servicio GPU hasta que el backend lo sube a `processed/{user}/{request}` y lo libera (`DELETE /tasks/{id}`); si nunca se reclama, expira a los 300 s. Una solicitud fallida queda como `FAILED`/`REJECTED`, con el error y sin resultado ni métricas inventadas.
- **Permisos:** cada usuario escribe solo en su carpeta de Storage. Los buckets son privados y la app recibe **URLs firmadas** (1 h). Solo el dueño edita o elimina sus publicaciones y comentarios.

---

## 11. Documentación por componente

| Documento | Contenido |
|---|---|
| [gpu-service/README.md](gpu-service/README.md) | API del servicio GPU, **cada filtro (operación, coeficientes, bordes)**, paralelización, memoria, concurrencia y evidencia de GPU |
| [backend/README.md](backend/README.md) | Endpoints REST, **concurrencia y no bloqueo en WebFlux**, Storage y errores |
| [supabase/README.md](supabase/README.md) | Modelo de datos, RLS y Storage |
| [docs/modelo-relacional.md](docs/modelo-relacional.md) | **Diagrama entidad-relación**, claves, restricciones y permisos |
| [mobile/README.md](mobile/README.md) | Compilación y configuración de la app |


