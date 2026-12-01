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
| `SUPABASE_JWT_SECRET` | Validación HS256 del JWT de usuario (si aplica) |
| `SUPABASE_JWKS_URI` | Alternativa asimétrica (si el proyecto usa JWKS) |
| `SUPABASE_DB_URL` | R2DBC, p. ej. `r2dbc:postgresql://host:6543/postgres?schema=public` |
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
