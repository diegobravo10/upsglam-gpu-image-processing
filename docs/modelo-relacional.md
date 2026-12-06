# Modelo relacional de UPSGlam (Supabase PostgreSQL)

Scripts que lo crean, en orden: [`supabase/schema.sql`](../supabase/schema.sql) → [`storage.sql`](../supabase/storage.sql) →
[`realtime.sql`](../supabase/realtime.sql) → [`seed.sql`](../supabase/seed.sql) → [`social.sql`](../supabase/social.sql) →
[`missions.sql`](../supabase/missions.sql). Los diagramas están en Mermaid: GitHub y VS Code los muestran
directamente. Las fuentes son [`modelo-relacional.mmd`](modelo-relacional.mmd) y
[`modelo-relacional-social.mmd`](modelo-relacional-social.mmd). Para obtener un PNG para el informe, se
pegan en https://mermaid.live y se exporta, o se usa `npx @mermaid-js/mermaid-cli -i docs/modelo-relacional.mmd -o docs/modelo-relacional.png`.

Las contraseñas y la autenticación son responsabilidad de **Supabase Auth** (`auth.users`); el modelo propio
empieza en `profiles`, que comparte la clave primaria con `auth.users` (relación 1:1).

## 1. Núcleo evaluado: usuarios, filtros, procesamiento, publicaciones, likes y comentarios

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "1:1 (id), trigger on_auth_user_created"
    PROFILES ||--o{ PROCESSING_REQUESTS : "solicita"
    FILTERS ||--o{ PROCESSING_REQUESTS : "se aplica en"
    PROFILES ||--o{ POSTS : "publica"
    PROCESSING_REQUESTS |o--o{ POSTS : "resultado publicado"
    POSTS ||--o{ COMMENTS : "tiene"
    PROFILES ||--o{ COMMENTS : "escribe"
    POSTS ||--o{ LIKES : "recibe"
    PROFILES ||--o{ LIKES : "da"

    AUTH_USERS {
        uuid id PK "Supabase Auth (email, contraseña)"
    }
    PROFILES {
        uuid id PK,FK "= auth.users.id, ON DELETE CASCADE"
        citext username UK "único"
        text display_name
        text avatar_url
        text bio "CHECK <= 500"
        timestamptz created_at
        timestamptz updated_at
    }
    FILTERS {
        text code PK "media, nitidez, laplaciano, ..."
        text name
        text category "convolución / transformación / composición"
        text description
        boolean official "cuenta entre los 6 evaluados"
        jsonb params_schema "tipo, rango, valor por defecto"
        integer sort_order
    }
    PROCESSING_REQUESTS {
        uuid id PK
        uuid user_id FK "profiles.id, ON DELETE CASCADE"
        text request_id UK "CHECK ^[A-Za-z0-9_-]{1,64}$, = id en el servicio GPU y en sus logs"
        text filter_code FK "filters.code"
        jsonb params
        text status "CHECK QUEUED|PROCESSING|DONE|FAILED|REJECTED"
        text original_path "Storage originals/{user}/{request}"
        text result_path "Storage processed/{user}/{request}"
        integer width "CHECK > 0"
        integer height "CHECK > 0"
        jsonb block "CHECK longitud 3"
        jsonb grid "CHECK longitud 3"
        integer kernel_launches "CHECK >= 0"
        bigint total_threads "CHECK >= 0"
        numeric gpu_time_ms "eventos CUDA, CHECK >= 0"
        numeric h2d_ms
        numeric d2h_ms
        jsonb launch_details "kernel, bloque, grid, hilos, ms por lanzamiento"
        jsonb timings_ms "decode, cola, gpu, encode, total"
        jsonb error "código y mensaje si falló"
        timestamptz created_at
        timestamptz finished_at
    }
    POSTS {
        uuid id PK
        uuid user_id FK "profiles.id, ON DELETE CASCADE"
        uuid processing_id FK "processing_requests.id, ON DELETE SET NULL"
        text caption "CHECK <= 2000"
        text image_path "Storage processed/..."
        text visibility "CHECK public|private"
        integer like_count "CHECK >= 0, mantenido por trigger"
        integer comment_count "CHECK >= 0, mantenido por trigger"
        timestamptz created_at
    }
    COMMENTS {
        uuid id PK
        uuid post_id FK "posts.id, ON DELETE CASCADE"
        uuid user_id FK "profiles.id, ON DELETE CASCADE"
        text body "CHECK 1..2000"
        timestamptz created_at
    }
    LIKES {
        uuid post_id PK,FK "posts.id, ON DELETE CASCADE"
        uuid user_id PK,FK "profiles.id, ON DELETE CASCADE"
        timestamptz created_at
    }
```

**Historial y métricas GPU.** Cada fila de `processing_requests` es una solicitud: une al usuario, el filtro,
los parámetros, la imagen original y el resultado (rutas de Storage) con las métricas GPU de esa ejecución.
`request_id` es el mismo identificador que viaja al servicio PyCUDA y aparece en sus logs, lo que permite
contrastar lo persistido con lo registrado. Si la solicitud falla antes del lanzamiento, las métricas quedan
en `NULL` (nunca se inventan) y `error` guarda el código.

## 2. Funciones sociales y misiones (extensión)

```mermaid
erDiagram
    PROFILES ||--o{ FOLLOWS : "sigue (follower_id)"
    PROFILES ||--o{ FOLLOWS : "es seguido (following_id)"
    PROFILES ||--o{ SAVES : "guarda"
    POSTS ||--o{ SAVES : "guardada"
    PROFILES ||--o{ STORIES : "publica"
    PROCESSING_REQUESTS |o--o{ STORIES : "imagen"
    STORIES ||--o{ STORY_VIEWS : "vista"
    PROFILES ||--o{ STORY_VIEWS : "ve"
    CONVERSATIONS ||--o{ CONVERSATION_MEMBERS : "miembros"
    PROFILES ||--o{ CONVERSATION_MEMBERS : "participa"
    CONVERSATIONS ||--o{ MESSAGES : "contiene"
    PROFILES ||--o{ MESSAGES : "envía"
    POSTS |o--o{ MESSAGES : "compartida"
    FILTERS |o--o{ MISSIONS : "filtro requerido"
    MISSIONS ||--o{ USER_MISSIONS : "asignada"
    PROFILES ||--o{ USER_MISSIONS : "avanza"
    POSTS |o--o{ USER_MISSIONS : "evidencia"

    FOLLOWS {
        uuid follower_id PK,FK
        uuid following_id PK,FK "CHECK follower <> following"
    }
    SAVES {
        uuid user_id PK,FK
        uuid post_id PK,FK
    }
    STORIES {
        uuid id PK
        uuid user_id FK
        uuid processing_id FK "ON DELETE SET NULL"
        text image_path
        timestamptz expires_at "now() + 24 h"
    }
    STORY_VIEWS {
        uuid story_id PK,FK
        uuid viewer_id PK,FK
    }
    CONVERSATIONS {
        uuid id PK
        timestamptz last_message_at
    }
    CONVERSATION_MEMBERS {
        uuid conversation_id PK,FK
        uuid user_id PK,FK
        timestamptz last_read_at
    }
    MESSAGES {
        uuid id PK
        uuid conversation_id FK
        uuid sender_id FK
        text body "CHECK <= 2000; body o post_id"
        uuid post_id FK "ON DELETE SET NULL"
    }
    MISSIONS {
        uuid id PK
        text code UK
        integer xp "CHECK > 0"
        text kind "CHECK daily|weekly|special"
        text required_filter FK "filters.code"
        text place
    }
    USER_MISSIONS {
        uuid id PK
        uuid user_id FK
        uuid mission_id FK
        text period_key "UNIQUE (user_id, mission_id, period_key)"
        text status "CHECK IN_PROGRESS|COMPLETED"
        uuid post_id FK
        integer xp_awarded "CHECK >= 0"
    }
```

## 3. Integridad y permisos

| Mecanismo | Dónde |
|---|---|
| Claves primarias simples (`uuid`, `text code`) y **compuestas** (`likes`, `follows`, `saves`, `story_views`, `conversation_members`) | evitan likes/seguimientos duplicados |
| Claves foráneas con `ON DELETE CASCADE` (dependientes del usuario o del post) y `SET NULL` (referencias opcionales) | `schema.sql`, `social.sql`, `missions.sql` |
| `UNIQUE`: `profiles.username`, `processing_requests.request_id`, `missions.code`, `(user_id, mission_id, period_key)` | |
| `CHECK`: estados, visibilidad, longitudes de texto, métricas no negativas, `block`/`grid` de 3 componentes, formato de `request_id`, no seguirse a sí mismo | |
| **RLS** en todas las tablas: cada usuario inserta/edita/borra solo lo suyo (`user_id = auth.uid()`); lectura de posts públicos o propios | `schema.sql`, `social.sql` |
| **Storage**: buckets privados `originals` y `processed`; cada usuario escribe solo en `{su uid}/...`; un resultado es legible por otros solo si está en un post público | `storage.sql` |
| Contadores `like_count` / `comment_count` mantenidos por triggers | `schema.sql` |

La validación V6 y V7 ([validation/VALIDACION_FUNCIONAL.md](../validation/VALIDACION_FUNCIONAL.md)) comprueba
estas reglas contra la base real.
