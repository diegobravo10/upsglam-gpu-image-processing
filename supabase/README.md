# UPSGlam · Fase 1 — Supabase

> **Diagrama entidad-relación, claves, restricciones y permisos:** [docs/modelo-relacional.md](../docs/modelo-relacional.md)

Configuración de Supabase: modelo relacional, seguridat (RLS), Storage y Realtime.

## Archivos

| Archivo | Contenido |
|---|---|
| `schema.sql` | Tablas, restricciones, índices, triggers y políticas RLS |
| `storage.sql` | Buckets `originals` / `processed` y sus políticas |
| `realtime.sql` | Publicación Realtime para `posts`, `comments`, `likes` |
| `seed.sql` | Catálogo de los 8 filtros (upsert idempotente) |

## Cómo aplicarlos

En el **SQL Editor** de Supabase, ejecutar en este orden:

```
1. schema.sql
2. storage.sql
3. realtime.sql
4. seed.sql
```

Si usas la CLI de Supabase, mueve los archivos a `supabase/migrations/` con un
prefijo de timestamp y ejecuta `supabase db push` (o `supabase db reset` en local).

> `realtime.sql` asume que la publicación `supabase_realtime` ya existe (viene
> por defecto en los proyectos de Supabase). Si no existiera, créala con
> `create publication supabase_realtime;` antes de ejecutar ese archivo.

## Modelo de datos

```
auth.users 1──1 profiles
profiles 1──* processing_requests ──* filters
profiles 1──* posts ──1 processing_requests   (opcional)
posts 1──* comments
posts 1──* likes (PK: post_id + user_id)
```

- `processing_requests` guarda el historial y las **métricas GPU** por solicitud
  (`block`, `grid`, `total_threads`, `gpu_time_ms`, `h2d_ms`, `d2h_ms`,
  `kernel_launches`, `launch_details`, `timings_ms`). Si la solicitud falla antes
  de lanzar kernels, esos campos quedan `NULL` (no se inventan valores).
- `posts` tiene contadores denormalizados `like_count` / `comment_count`
  mantenidos por triggers.
- `profiles` se crea automáticamente al registrarse un usuario (trigger sobre
  `auth.users`).

## Seguridad (RLS)

- La **app** usa el JWT del usuario (`authenticated`): cada usuario solo ve/edita
  sus propias filas; los posts públicos son visibles para todos.
- El **backend** usa la `SERVICE_ROLE_KEY` y por tanto omite RLS; debe validar
  igualmente la identidad con el JWT antes de operar.
- Storage: cada usuario escribe solo dentro de `{user_id}/...`. Las imágenes
  procesadas son legibles si el dueño las solicita o si pertenecen a un post
  público.

## Convención de rutas en Storage

```
originals/{user_id}/{request_id}.{ext}
processed/{user_id}/{request_id}.{ext}
```

Usar siempre el `user_id` en la primera carpeta: las políticas de Storage se
basan en `(storage.foldername(name))[1] = auth.uid()`.

## Variables de entorno

Tomar de `Settings → API` del proyecto Supabase y colocarlas en `.env`
(ver `.env.example` en la raíz). Nunca subir `.env` ni la `SERVICE_ROLE_KEY` a
la APK ni al repositorio.
