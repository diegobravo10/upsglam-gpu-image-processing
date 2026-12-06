-- =============================================================================
-- UPSGlam · Funciones sociales tipo Instagram
--   seguidores, publicaciones guardadas, historias (24 h), vistas de historias
--   y mensajes directos (chats). Ejecutar DESPUÉS de schema.sql. Idempotente.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Seguidores (follower sigue a following)
-- -----------------------------------------------------------------------------
create table if not exists public.follows (
    follower_id  uuid not null references public.profiles (id) on delete cascade,
    following_id uuid not null references public.profiles (id) on delete cascade,
    created_at   timestamptz not null default now(),
    primary key (follower_id, following_id),
    constraint follows_not_self check (follower_id <> following_id)
);
create index if not exists idx_follows_following on public.follows (following_id);

-- -----------------------------------------------------------------------------
-- 2. Publicaciones guardadas
-- -----------------------------------------------------------------------------
create table if not exists public.saves (
    user_id    uuid not null references public.profiles (id) on delete cascade,
    post_id    uuid not null references public.posts (id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (user_id, post_id)
);

-- -----------------------------------------------------------------------------
-- 3. Historias (expiran a las 24 h) y sus vistas
-- -----------------------------------------------------------------------------
create table if not exists public.stories (
    id            uuid primary key default gen_random_uuid(),
    user_id       uuid not null references public.profiles (id) on delete cascade,
    processing_id uuid references public.processing_requests (id) on delete set null,
    image_path    text not null,
    created_at    timestamptz not null default now(),
    expires_at    timestamptz not null default (now() + interval '24 hours')
);
create index if not exists idx_stories_user_active on public.stories (user_id, expires_at desc);

create table if not exists public.story_views (
    story_id  uuid not null references public.stories (id) on delete cascade,
    viewer_id uuid not null references public.profiles (id) on delete cascade,
    viewed_at timestamptz not null default now(),
    primary key (story_id, viewer_id)
);

-- -----------------------------------------------------------------------------
-- 4. Mensajes directos
-- -----------------------------------------------------------------------------
create table if not exists public.conversations (
    id              uuid primary key default gen_random_uuid(),
    created_at      timestamptz not null default now(),
    last_message_at timestamptz not null default now()
);

create table if not exists public.conversation_members (
    conversation_id uuid not null references public.conversations (id) on delete cascade,
    user_id         uuid not null references public.profiles (id) on delete cascade,
    last_read_at    timestamptz not null default now(),
    primary key (conversation_id, user_id)
);
create index if not exists idx_members_user on public.conversation_members (user_id);

create table if not exists public.messages (
    id              uuid primary key default gen_random_uuid(),
    conversation_id uuid not null references public.conversations (id) on delete cascade,
    sender_id       uuid not null references public.profiles (id) on delete cascade,
    body            text check (body is null or char_length(body) <= 2000),
    post_id         uuid references public.posts (id) on delete set null,
    created_at      timestamptz not null default now(),
    -- un mensaje lleva texto, una publicación compartida, o ambos
    constraint message_not_empty check (
        (body is not null and char_length(btrim(body)) > 0) or post_id is not null)
);
create index if not exists idx_messages_conversation on public.messages (conversation_id, created_at desc);

-- Si se elimina una publicación compartida por chat, post_id pasa a NULL (ON DELETE SET NULL).
-- Un mensaje que solo compartía esa publicación quedaría vacío y violaría message_not_empty,
-- y el DELETE de la publicación fallaría. Se conserva el mensaje con un texto en su lugar.
create or replace function public.on_message_post_removed()
returns trigger language plpgsql as $$
begin
    if new.post_id is null and old.post_id is not null
       and (new.body is null or char_length(btrim(new.body)) = 0) then
        new.body := 'Publicación no disponible';
    end if;
    return new;
end;
$$;
drop trigger if exists trg_message_post_removed on public.messages;
create trigger trg_message_post_removed before update of post_id on public.messages
    for each row execute function public.on_message_post_removed();

-- Mantiene la conversación ordenada por el último mensaje.
create or replace function public.on_message_insert()
returns trigger language plpgsql as $$
begin
    update public.conversations set last_message_at = new.created_at where id = new.conversation_id;
    return new;
end;
$$;
drop trigger if exists trg_message_insert on public.messages;
create trigger trg_message_insert after insert on public.messages
    for each row execute function public.on_message_insert();

-- ¿El usuario autenticado pertenece a la conversación? SECURITY DEFINER evita la
-- recursión infinita de RLS al consultar conversation_members desde sus propias políticas.
create or replace function public.is_conversation_member(conv uuid)
returns boolean language sql stable security definer set search_path = public as $$
    select exists (
        select 1 from public.conversation_members m
        where m.conversation_id = conv and m.user_id = auth.uid()
    );
$$;

-- =============================================================================
-- RLS (la app lee con el JWT del usuario: Realtime y consultas directas)
-- =============================================================================
alter table public.follows              enable row level security;
alter table public.saves                enable row level security;
alter table public.stories              enable row level security;
alter table public.story_views          enable row level security;
alter table public.conversations        enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages             enable row level security;

-- ---------- follows: todos ven quién sigue a quién; solo yo sigo/dejo de seguir
drop policy if exists "follows_select" on public.follows;
create policy "follows_select" on public.follows for select to authenticated using (true);
drop policy if exists "follows_insert_own" on public.follows;
create policy "follows_insert_own" on public.follows for insert to authenticated
    with check (follower_id = auth.uid());
drop policy if exists "follows_delete_own" on public.follows;
create policy "follows_delete_own" on public.follows for delete to authenticated
    using (follower_id = auth.uid());

-- ---------- saves: privados
drop policy if exists "saves_own" on public.saves;
create policy "saves_own" on public.saves for all to authenticated
    using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- stories: visibles mientras no expiren; solo el dueño crea/borra
drop policy if exists "stories_select_active" on public.stories;
create policy "stories_select_active" on public.stories for select to authenticated
    using (expires_at > now() or user_id = auth.uid());
drop policy if exists "stories_insert_own" on public.stories;
create policy "stories_insert_own" on public.stories for insert to authenticated
    with check (user_id = auth.uid());
drop policy if exists "stories_delete_own" on public.stories;
create policy "stories_delete_own" on public.stories for delete to authenticated
    using (user_id = auth.uid());

-- ---------- story_views: las ve quien vio y el dueño de la historia
drop policy if exists "story_views_select" on public.story_views;
create policy "story_views_select" on public.story_views for select to authenticated
    using (viewer_id = auth.uid() or exists (
        select 1 from public.stories s where s.id = story_id and s.user_id = auth.uid()));
drop policy if exists "story_views_insert_own" on public.story_views;
create policy "story_views_insert_own" on public.story_views for insert to authenticated
    with check (viewer_id = auth.uid());

-- ---------- chats: solo los miembros
drop policy if exists "conversations_member" on public.conversations;
create policy "conversations_member" on public.conversations for select to authenticated
    using (public.is_conversation_member(id));
drop policy if exists "members_select" on public.conversation_members;
create policy "members_select" on public.conversation_members for select to authenticated
    using (public.is_conversation_member(conversation_id));
drop policy if exists "members_update_own" on public.conversation_members;
create policy "members_update_own" on public.conversation_members for update to authenticated
    using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "messages_select_member" on public.messages;
create policy "messages_select_member" on public.messages for select to authenticated
    using (public.is_conversation_member(conversation_id));
drop policy if exists "messages_insert_member" on public.messages;
create policy "messages_insert_member" on public.messages for insert to authenticated
    with check (sender_id = auth.uid() and public.is_conversation_member(conversation_id));

-- =============================================================================
-- Realtime: mensajes en vivo, nuevos seguidores e historias
-- =============================================================================
do $$
declare t text;
begin
    foreach t in array array['messages', 'follows', 'stories'] loop
        if not exists (select 1 from pg_publication_tables
                       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
            execute format('alter publication supabase_realtime add table public.%I', t);
        end if;
    end loop;
end
$$;
