-- =============================================================================
-- UPSGlam · Esquema relacional + RLS (Supabase / PostgreSQL)
-- Ejecutar en el SQL Editor de Supabase, en orden:
--   1) schema.sql   2) storage.sql   3) realtime.sql   4) seed.sql
-- La autenticación y las contraseñas son responsabilidad de Supabase Auth.
-- El backend usa la SERVICE ROLE KEY (omite RLS); la app usa el JWT del usuario.
-- =============================================================================

create extension if not exists "citext";
create extension if not exists "pgcrypto";

-- -----------------------------------------------------------------------------
-- 1. Perfiles  (id = auth.users.id)
-- -----------------------------------------------------------------------------
create table if not exists public.profiles (
    id           uuid primary key references auth.users (id) on delete cascade,
    username     citext not null unique,
    display_name text,
    avatar_url   text,
    bio          text check (bio is null or char_length(bio) <= 500),
    created_at   timestamptz not null default now(),
    updated_at   timestamptz not null default now()
);

-- -----------------------------------------------------------------------------
-- 2. Catálogo de filtros (poblado por seed.sql; solo service role escribe)
-- -----------------------------------------------------------------------------
create table if not exists public.filters (
    code          text primary key,
    name          text not null,
    category      text not null,
    description   text not null default '',
    official      boolean not null default false,
    params_schema jsonb not null default '[]'::jsonb,
    sort_order    integer not null default 0,
    created_at    timestamptz not null default now()
);

-- -----------------------------------------------------------------------------
-- 3. Historial de procesamiento + métricas GPU
--    Las métricas quedan NULL cuando la solicitud falla antes de lanzar kernels.
-- -----------------------------------------------------------------------------
create table if not exists public.processing_requests (
    id                 uuid primary key default gen_random_uuid(),
    user_id            uuid not null references public.profiles (id) on delete cascade,
    request_id         text not null unique,
    filter_code        text not null references public.filters (code) on update cascade,
    params             jsonb not null default '{}'::jsonb,
    status             text not null default 'QUEUED'
                       check (status in ('QUEUED', 'PROCESSING', 'DONE', 'FAILED', 'REJECTED')),
    original_path      text,
    result_path        text,
    result_content_type text,
    input_format       text,
    width              integer check (width is null or width > 0),
    height             integer check (height is null or height > 0),
    block              jsonb check (block is null or jsonb_array_length(block) = 3),
    grid               jsonb check (grid is null or jsonb_array_length(grid) = 3),
    kernel_launches    integer check (kernel_launches is null or kernel_launches >= 0),
    total_threads      bigint check (total_threads is null or total_threads >= 0),
    gpu_time_ms        numeric(14, 4) check (gpu_time_ms is null or gpu_time_ms >= 0),
    h2d_ms             numeric(14, 4) check (h2d_ms is null or h2d_ms >= 0),
    d2h_ms             numeric(14, 4) check (d2h_ms is null or d2h_ms >= 0),
    launch_details     jsonb,
    timings_ms         jsonb,
    extra              jsonb,
    error              jsonb,
    created_at         timestamptz not null default now(),
    started_at         timestamptz,
    finished_at        timestamptz,
    updated_at         timestamptz not null default now(),
    constraint request_id_format check (request_id ~ '^[A-Za-z0-9_-]{1,64}$')
);

create index if not exists idx_processing_user_created
    on public.processing_requests (user_id, created_at desc);
create index if not exists idx_processing_status
    on public.processing_requests (status);

-- -----------------------------------------------------------------------------
-- 4. Publicaciones
-- -----------------------------------------------------------------------------
create table if not exists public.posts (
    id            uuid primary key default gen_random_uuid(),
    user_id       uuid not null references public.profiles (id) on delete cascade,
    processing_id uuid references public.processing_requests (id) on delete set null,
    caption       text check (caption is null or char_length(caption) <= 2000),
    image_path    text not null,
    visibility    text not null default 'public' check (visibility in ('public', 'private')),
    like_count    integer not null default 0 check (like_count >= 0),
    comment_count integer not null default 0 check (comment_count >= 0),
    created_at    timestamptz not null default now(),
    updated_at    timestamptz not null default now()
);

create index if not exists idx_posts_created on public.posts (created_at desc);
create index if not exists idx_posts_user on public.posts (user_id, created_at desc);

-- -----------------------------------------------------------------------------
-- 5. Comentarios
-- -----------------------------------------------------------------------------
create table if not exists public.comments (
    id         uuid primary key default gen_random_uuid(),
    post_id    uuid not null references public.posts (id) on delete cascade,
    user_id    uuid not null references public.profiles (id) on delete cascade,
    body       text not null check (char_length(body) between 1 and 2000),
    created_at timestamptz not null default now()
);

create index if not exists idx_comments_post on public.comments (post_id, created_at);

-- -----------------------------------------------------------------------------
-- 6. Likes (una fila por usuario y publicación)
-- -----------------------------------------------------------------------------
create table if not exists public.likes (
    post_id    uuid not null references public.posts (id) on delete cascade,
    user_id    uuid not null references public.profiles (id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (post_id, user_id)
);

create index if not exists idx_likes_post on public.likes (post_id);

-- =============================================================================
-- Funciones y triggers
-- =============================================================================

-- Perfil automático al registrarse (username único usando un sufijo del UUID).
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    base_username text;
begin
    base_username := coalesce(
        nullif(trim(new.raw_user_meta_data ->> 'username'), ''),
        split_part(coalesce(new.email, 'usuario'), '@', 1)
    );
    insert into public.profiles (id, username, display_name)
    values (
        new.id,
        base_username || '_' || left(replace(new.id::text, '-', ''), 6),
        coalesce(nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''), base_username)
    )
    on conflict (id) do nothing;
    return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.handle_new_user();

-- updated_at genérico.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
    new.updated_at := now();
    return new;
end;
$$;

drop trigger if exists trg_profiles_updated on public.profiles;
create trigger trg_profiles_updated
    before update on public.profiles
    for each row execute function public.set_updated_at();

drop trigger if exists trg_posts_updated on public.posts;
create trigger trg_posts_updated
    before update on public.posts
    for each row execute function public.set_updated_at();

drop trigger if exists trg_processing_updated on public.processing_requests;
create trigger trg_processing_updated
    before update on public.processing_requests
    for each row execute function public.set_updated_at();

-- Contadores denormalizados (security definer para poder actualizar posts bajo RLS).
create or replace function public.on_like_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if tg_op = 'INSERT' then
        update public.posts set like_count = like_count + 1 where id = new.post_id;
        return new;
    elsif tg_op = 'DELETE' then
        update public.posts set like_count = greatest(like_count - 1, 0) where id = old.post_id;
        return old;
    end if;
    return null;
end;
$$;

drop trigger if exists trg_like_change on public.likes;
create trigger trg_like_change
    after insert or delete on public.likes
    for each row execute function public.on_like_change();

create or replace function public.on_comment_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if tg_op = 'INSERT' then
        update public.posts set comment_count = comment_count + 1 where id = new.post_id;
        return new;
    elsif tg_op = 'DELETE' then
        update public.posts set comment_count = greatest(comment_count - 1, 0) where id = old.post_id;
        return old;
    end if;
    return null;
end;
$$;

drop trigger if exists trg_comment_change on public.comments;
create trigger trg_comment_change
    after insert or delete on public.comments
    for each row execute function public.on_comment_change();

-- =============================================================================
-- Row Level Security
-- =============================================================================
alter table public.profiles            enable row level security;
alter table public.filters             enable row level security;
alter table public.processing_requests enable row level security;
alter table public.posts               enable row level security;
alter table public.comments            enable row level security;
alter table public.likes               enable row level security;

-- ---------- profiles ----------
drop policy if exists "profiles_select_authenticated" on public.profiles;
create policy "profiles_select_authenticated"
    on public.profiles for select to authenticated using (true);

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own"
    on public.profiles for insert to authenticated with check (id = auth.uid());

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own"
    on public.profiles for update to authenticated
    using (id = auth.uid()) with check (id = auth.uid());

-- ---------- filters ----------
drop policy if exists "filters_select_authenticated" on public.filters;
create policy "filters_select_authenticated"
    on public.filters for select to authenticated using (true);

-- ---------- processing_requests ----------
drop policy if exists "requests_select_own" on public.processing_requests;
create policy "requests_select_own"
    on public.processing_requests for select to authenticated using (user_id = auth.uid());

drop policy if exists "requests_insert_own" on public.processing_requests;
create policy "requests_insert_own"
    on public.processing_requests for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "requests_update_own" on public.processing_requests;
create policy "requests_update_own"
    on public.processing_requests for update to authenticated
    using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "requests_delete_own" on public.processing_requests;
create policy "requests_delete_own"
    on public.processing_requests for delete to authenticated using (user_id = auth.uid());

-- ---------- posts ----------
drop policy if exists "posts_select_visible" on public.posts;
create policy "posts_select_visible"
    on public.posts for select to authenticated
    using (visibility = 'public' or user_id = auth.uid());

drop policy if exists "posts_insert_own" on public.posts;
create policy "posts_insert_own"
    on public.posts for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "posts_update_own" on public.posts;
create policy "posts_update_own"
    on public.posts for update to authenticated
    using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "posts_delete_own" on public.posts;
create policy "posts_delete_own"
    on public.posts for delete to authenticated using (user_id = auth.uid());

-- ---------- comments ----------
drop policy if exists "comments_select_visible" on public.comments;
create policy "comments_select_visible"
    on public.comments for select to authenticated
    using (exists (
        select 1 from public.posts p
        where p.id = comments.post_id
          and (p.visibility = 'public' or p.user_id = auth.uid())
    ));

drop policy if exists "comments_insert_visible" on public.comments;
create policy "comments_insert_visible"
    on public.comments for insert to authenticated
    with check (
        user_id = auth.uid()
        and exists (
            select 1 from public.posts p
            where p.id = post_id
              and (p.visibility = 'public' or p.user_id = auth.uid())
        )
    );

drop policy if exists "comments_update_own" on public.comments;
create policy "comments_update_own"
    on public.comments for update to authenticated
    using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "comments_delete_own" on public.comments;
create policy "comments_delete_own"
    on public.comments for delete to authenticated using (user_id = auth.uid());

-- ---------- likes ----------
drop policy if exists "likes_select_visible" on public.likes;
create policy "likes_select_visible"
    on public.likes for select to authenticated
    using (exists (
        select 1 from public.posts p
        where p.id = likes.post_id
          and (p.visibility = 'public' or p.user_id = auth.uid())
    ));

drop policy if exists "likes_insert_own" on public.likes;
create policy "likes_insert_own"
    on public.likes for insert to authenticated
    with check (
        user_id = auth.uid()
        and exists (
            select 1 from public.posts p
            where p.id = post_id
              and (p.visibility = 'public' or p.user_id = auth.uid())
        )
    );

drop policy if exists "likes_delete_own" on public.likes;
create policy "likes_delete_own"
    on public.likes for delete to authenticated using (user_id = auth.uid());
