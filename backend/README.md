# UPSGlam · Backend (Spring WebFlux)

Integrador entre la app Flutter, Supabase (Auth/PostgreSQL/Storage) y el
`gpu-service` (PyCUDA). Reactivo de extremo a extremo (`Mono`/`Flux`, `WebClient`,
Spring Data R2DBC). Valida el JWT de Supabase y **persiste siempre** las métricas
GPU correlacionadas por `request_id` + `user_id`.

```
Flutter ──JWT──► backend (8080) ──multipart──► gpu-service (8000)
                    └──REST/service-role──► Supabase (DB + Storage)
```

## Requisitos

- Java 21+
- Maven ≥ 3.6.3 **o** el wrapper incluido (`mvnw` / `mvnw.cmd`, fija Maven 3.9.9)
- Un proyecto Supabase con `supabase/schema.sql` + `supabase/storage.sql` aplicados
- `gpu-service` accesible en `GPU_SERVICE_URL`

## Configuración

Copiar `.env.example` (raíz del repo) a `.env` y completar. Variables que consume el backend:

| Variable | Uso |
|---|---|
| `SUPABASE_URL` | Base de Auth/Storage (`.../auth/v1`, `.../storage/v1`) |
| `SUPABASE_ANON_KEY` | (no usada por el backend; la usa la app) |
| `SUPABASE_SERVICE_ROLE_KEY` | Acceso a Postgres/Storage omitiendo RLS |
| `SUPABASE_JWT_SECRET` | Vacío con ES256/JWKS (por defecto). Solo con el secreto heredado HS256 |
| `SUPABASE_JWKS_URI` | Alternativa asimétrica (si el proyecto usa JWKS) |
| `SUPABASE_DB_URL` | R2DBC, p. ej. `r2dbc:postgresql://aws-…pooler.supabase.com:5432/postgres` (session pooler) |
| `SUPABASE_DB_USER` / `SUPABASE_DB_PASSWORD` | Credenciales R2DBC |
| `SUPABASE_ORIGINALS_BUCKET` / `SUPABASE_PROCESSED_BUCKET` | Buckets privados |
| `SUPABASE_SIGNED_URL_TTL` | Segundos de validez de URLs firmadas (def. 3600) |
| `GPU_SERVICE_URL` | `http://gpu-service:8000` en Docker (nunca `localhost`) |
| `GPU_TIMEOUT_MS` | Timeout de la llamada al GPU (def. 120000) |
| `BACKEND_PORT` | Puerto HTTP (def. 8080) |

## Build y ejecución

```bash
cd backend
./mvnw -B -DskipTests package            # genera target/upsglam-backend-1.0.0.jar
java -jar target/upsglam-backend-1.0.0.jar
# o en Docker (recomendado; ver docker-compose.yml en la raíz):
#   docker compose up --build backend
```

Health: `GET /actuator/health`.

## Endpoints

Todos (salvo health) requieren `Authorization: Bearer <jwt-de-supabase>`.

### Filtros
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/api/filters` | Filtros disponibles (desde `filters`, con `params` JSON) |

### Procesamiento
| Método | Ruta | Descripción |
|---|---|---|
| POST | `/api/process` | `multipart/form-data`: `image` (archivo), `filter` (code), `params` (JSON opcional), `output_format` (`png`/`jpg`) |
| GET | `/api/requests/{id}` | Estado + métricas de una solicitud del usuario |
| GET | `/api/me/history?limit=20&offset=0` | Historial del usuario |

Flujo de `POST /api/process`: sube original a Storage → crea `processing_requests`
(`QUEUED`) → `PROCESSING` → llama al GPU → sube resultado a Storage → persiste
métricas (`block`, `grid`, `kernel_launches`, `total_threads`, `gpu_time_ms`,
`h2d_ms`, `d2h_ms`, `timings`, `extra`) → `DONE`/`FAILED`. Devuelve el
`ProcessingDto` con `originalUrl`/`resultUrl` firmadas.

### Concurrencia y no bloqueo en WebFlux

- **Modelo de hilos.** El backend corre sobre Reactor Netty con un *event loop* de pocos hilos (≈ núcleos
  de CPU). Ningún hilo espera a la GPU ni a Supabase: cada solicitud es una cadena `Mono` que se suspende
  mientras la E/S está pendiente y continúa cuando llega la respuesta. Así, decenas de solicitudes en curso
  no ocupan decenas de hilos. En el código no hay `.block()`, `Thread.sleep` ni JDBC.
- **Llamadas al servicio GPU.** Se hacen con `WebClient` reactivo (`GpuClient`) a `http://gpu-service:8000`
  (nombre del servicio en Docker Compose). Tienen un timeout de conexión de 10 s y de respuesta de
  `GPU_TIMEOUT_MS` (120 s por defecto). Se llama a `POST /process`, que es síncrono del lado del servicio:
  el backend espera **sin bloquear** hasta que la tarea termina. Luego pide `GET /tasks/{id}/result` y, al
  final, `DELETE /tasks/{id}`.
- **Supabase.** PostgreSQL se usa con **R2DBC** (driver reactivo, pool de 2 a 10 conexiones). Una conexión se
  ocupa solo durante cada consulta, no mientras se espera a la GPU. Storage se usa por REST con `WebClient`.
- **Orden y paralelismo.** Dentro de una solicitud los pasos dependen uno del otro, por lo que van en
  secuencia con `flatMap`/`then`: fila `QUEUED`, subida del original, `PROCESSING`, GPU, resultado, subida,
  `DONE`. Las dos URLs firmadas de la respuesta se piden **en paralelo** con `Mono.zip`. Las solicitudes de
  distintos usuarios avanzan de forma concurrente e independiente.
- **Esperas y capacidad.** El backend no tiene cola propia. La capacidad la define el servicio GPU: cola
  FIFO de 16 y un solo hilo de kernels. Si la cola está llena, el GPU responde `503 QUEUE_FULL`; el backend
  lo propaga como 503, marca la fila `REJECTED` y la app muestra el mensaje.
- **Fallos.** Cualquier error de la cadena (Storage, GPU, timeout) cae en `onErrorResume`. Ahí se marca la
  fila como `FAILED` o `REJECTED` con el código y el mensaje, sin métricas inventadas, y se responde con
  `{error, message, requestId}`. Liberar la tarea en el servicio GPU es *best effort*: si falla, el
  resultado expira a los 300 s.
- **Operaciones bloqueantes.** Las únicas son la lectura del multipart (`DataBufferUtils.join`, que es
  asíncrona) y la (de)serialización JSON en memoria (Jackson, en CPU y corta). No hay E/S bloqueante que
  requiera `boundedElastic`.
- **Limitación conocida.** El `WebClient` de Supabase no fija un timeout de respuesta propio y usa los
  valores por defecto de Reactor Netty. Una mejora sería agregar `responseTimeout` y reintentos con
  *backoff* para errores transitorios de Storage.

### Perfil
| Método | Ruta | Descripción |
|---|---|---|
| GET | `/api/me` | Perfil propio |
| PATCH | `/api/me` | `{ displayName?, bio?, avatarUrl? }` |
| GET | `/api/users/{id}` | Perfil público |

### Publicaciones / feed
| Método | Ruta | Descripción |
|---|---|---|
| POST | `/api/posts` | `{ processingId, caption?, visibility? }` |
| GET | `/api/feed?limit=20&offset=0` | Feed (visibles para el usuario) |
| GET | `/api/users/{id}/posts` | Posts de un usuario |
| GET | `/api/posts/{id}` | Detalle |
| PATCH | `/api/posts/{id}` | `{ caption?, visibility? }` (solo dueño) |
| DELETE | `/api/posts/{id}` | (solo dueño) |

### Likes y comentarios
| Método | Ruta | Descripción |
|---|---|---|
| POST / DELETE | `/api/posts/{id}/likes` | Dar / quitar like (idempotente) |
| GET | `/api/posts/{id}/comments` | Listar comentarios |
| POST | `/api/posts/{id}/comments` | `{ body }` |
| DELETE | `/api/comments/{id}` | (solo dueño del comentario) |

## Storage

Buckets privados; el backend sube con service role y expone **URLs firmadas**:
- `originals/{user_id}/{request_id}.{ext}`
- `processed/{user_id}/{request_id}.{png|jpg}`

## Errores

Formato `{ "error": "CODE", "message": "...", "requestId": "..." }`:

| HTTP | `error` | Causa |
|---|---|---|
| 400 | `EMPTY_FILE`, `UNKNOWN_FILTER`, `INVALID_ID`, `INVALID_BODY` | Entrada inválida |
| 401 | `UNAUTHENTICATED`, `INVALID_SUBJECT` | Falta/invalidó el JWT |
| 404 | `NOT_FOUND`, `PROFILE_NOT_FOUND`, `POST_NOT_FOUND`, `PROCESSING_NOT_FOUND`, `COMMENT_NOT_FOUND` | Recurso inexistente o ajeno (no se revela su existencia) |
| 409 | `CONFLICT`, `RESULT_NOT_READY` | Duplicado (p. ej. like) o resultado aún no `DONE` |
| 422 | `INVALID_BODY`, `INVALID_PARAMS` | Cuerpo/parámetros no válidos |
| 502 | `PROCESSING_ERROR`, `STORAGE_UPLOAD_ERROR`, `STORAGE_SIGN_ERROR` | Fallo del GPU o de Storage (incluye timeouts de `WebClient`) |
| 503 | código del `gpu-service` (p. ej. cola llena/GPU ocupada) | GPU no disponible (la solicitud queda `REJECTED`) |

Los errores del `gpu-service` (4xx/5xx con `{error, message}`) se propagan con su
código y estado originales.

## Estructura

```
src/main/java/ec/edu/ups/upsglam/
├── config/      AppProperties, WebConfig (WebClient/CORS), SecurityConfig (JWT)
├── domain/      Rows (mapeo a tablas)
├── repository/  Filter/Processing/Profile/Post/Comment/Like (DatabaseClient)
├── service/     GpuClient, StorageService, ProcessingService, ProfileService, PostService
├── web/         Controllers, CurrentUser, GlobalExceptionHandler
└── dto/         Dtos (records de entrada/salida)
```

> Nota: `block` y `grid` se guardan como `jsonb` en `processing_requests` porque los
> kernels usan bloques 1D/2D; el Mapper los expone tal cual en `metrics`.
