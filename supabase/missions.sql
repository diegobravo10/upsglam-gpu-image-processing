-- =============================================================================
-- UPSGlam · Misiones Universitarias (gamificación con XP y niveles)
-- Ejecutar DESPUÉS de schema.sql y social.sql. Idempotente.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Catálogo de misiones
-- -----------------------------------------------------------------------------
create table if not exists public.missions (
    id              uuid primary key default gen_random_uuid(),
    code            text not null unique,
    title           text not null,
    description     text not null,
    xp              integer not null check (xp > 0),
    kind            text not null check (kind in ('daily', 'weekly', 'special')),
    icon            text not null default 'flag',
    required_filter text references public.filters (code) on update cascade,
    place           text,
    starts_at       timestamptz not null default now(),
    ends_at         timestamptz,
    active          boolean not null default true,
    sort_order      integer not null default 0,
    created_at      timestamptz not null default now()
);

-- -----------------------------------------------------------------------------
-- 2. Misiones de cada usuario (una fila por misión y período de vigencia)
--    period_key: 'YYYY-MM-DD' (diaria), 'IYYY-WIW' (semanal) o 'special' (especial).
--    La restricción UNIQUE impide completar dos veces la misma misión en un período.
-- -----------------------------------------------------------------------------
create table if not exists public.user_missions (
    id           uuid primary key default gen_random_uuid(),
    user_id      uuid not null references public.profiles (id) on delete cascade,
    mission_id   uuid not null references public.missions (id) on delete cascade,
    period_key   text not null,
    status       text not null default 'IN_PROGRESS' check (status in ('IN_PROGRESS', 'COMPLETED')),
    post_id      uuid references public.posts (id) on delete set null,
    xp_awarded   integer not null default 0 check (xp_awarded >= 0),
    started_at   timestamptz not null default now(),
    completed_at timestamptz,
    unique (user_id, mission_id, period_key)
);
create index if not exists idx_user_missions_user on public.user_missions (user_id, status);

-- XP acumulado en el perfil y misión asociada a la publicación (reutiliza tablas existentes).
alter table public.profiles add column if not exists xp integer not null default 0;
do $$ begin
    if not exists (select 1 from pg_constraint where conname = 'profiles_xp_nonnegative') then
        alter table public.profiles add constraint profiles_xp_nonnegative check (xp >= 0);
    end if;
end $$;
alter table public.missions add column if not exists place text;
alter table public.posts add column if not exists mission_id uuid references public.missions (id) on delete set null;

-- -----------------------------------------------------------------------------
-- 3. Período vigente según el tipo de misión (hora de Ecuador)
-- -----------------------------------------------------------------------------
create or replace function public.mission_period_key(kind text)
returns text language sql stable as $$
    select case kind
        when 'daily'  then to_char(now() at time zone 'America/Guayaquil', 'YYYY-MM-DD')
        when 'weekly' then to_char(now() at time zone 'America/Guayaquil', 'IYYY-"W"IW')
        else 'special'
    end;
$$;

-- -----------------------------------------------------------------------------
-- 4. Completar misión de forma atómica: marca COMPLETED y suma XP en una sola
--    transacción. Bloquea la fila del período (FOR UPDATE) para que dos solicitudes
--    simultáneas no otorguen puntos dos veces. Devuelve el XP ganado (0 si ya estaba).
-- -----------------------------------------------------------------------------
create or replace function public.complete_mission(p_user uuid, p_mission uuid, p_post uuid)
returns table (xp_gained integer, total_xp integer)
language plpgsql as $$
declare
    m       public.missions%rowtype;
    v_key   text;
    v_row   public.user_missions%rowtype;
    v_total integer;
begin
    select * into m from public.missions where id = p_mission and active;
    if not found then
        raise exception 'MISSION_NOT_FOUND';
    end if;
    v_key := public.mission_period_key(m.kind);

    insert into public.user_missions (user_id, mission_id, period_key)
    values (p_user, p_mission, v_key)
    on conflict (user_id, mission_id, period_key) do nothing;

    select * into v_row from public.user_missions
    where user_id = p_user and mission_id = p_mission and period_key = v_key
    for update;

    if v_row.status = 'COMPLETED' then
        select xp into v_total from public.profiles where id = p_user;
        return query select 0, v_total;
        return;
    end if;

    update public.user_missions
    set status = 'COMPLETED', post_id = p_post, xp_awarded = m.xp, completed_at = now()
    where id = v_row.id;

    update public.profiles set xp = xp + m.xp where id = p_user
    returning xp into v_total;

    return query select m.xp, v_total;
end;
$$;

-- -----------------------------------------------------------------------------
-- 5. RLS: catálogo visible para autenticados; progreso solo del dueño.
--    (El backend escribe con su propia conexión; la app solo lee.)
-- -----------------------------------------------------------------------------
alter table public.missions      enable row level security;
alter table public.user_missions enable row level security;

drop policy if exists "missions_select" on public.missions;
create policy "missions_select" on public.missions for select to authenticated using (active);

drop policy if exists "user_missions_own" on public.user_missions;
create policy "user_missions_own" on public.user_missions for select to authenticated
    using (user_id = auth.uid());

-- -----------------------------------------------------------------------------
-- 6. Misiones iniciales (upsert por code)
-- -----------------------------------------------------------------------------
insert into public.missions (code, title, description, xp, kind, icon, required_filter, place, ends_at, sort_order)
values
    ('explorador_ups', 'Explorador UPS',
     'Toma una fotografía en tu lugar favorito del campus con el filtro Firma Don Bosco.',
     50, 'weekly', 'explore', 'firma_don_bosco', 'Tu lugar favorito del campus', null, 1),
    ('modo_estudiante', 'Modo estudiante',
     'Comparte una fotografía estudiando en la biblioteca con el filtro Cómic.',
     25, 'daily', 'menu_book', 'comic', 'Biblioteca', null, 2),
    ('amistad_salesiana', 'Amistad salesiana',
     'Publica una selfie con tus compañeros en la cafetería con el filtro Neón.',
     50, 'weekly', 'groups', 'neon', 'Cafetería', null, 3),
    ('don_bosco_challenge', 'Don Bosco Challenge',
     'Tómate una foto frente a la capilla y aplica el filtro Montaje Don Bosco.',
     100, 'special', 'face', 'montaje_don_bosco', 'Capilla', '2027-01-31 23:59:59-05', 4),
    ('entre_carreras', 'Entre carreras',
     'Comparte una fotografía con un estudiante de otra carrera en el patio central con el filtro Glitch.',
     100, 'weekly', 'diversity', 'glitch', 'Patio central', null, 5),
    ('talento_ups', 'Talento UPS',
     'Demuestra una habilidad o talento en el coliseo o auditorio con el filtro Nitidez.',
     75, 'special', 'star', 'nitidez', 'Coliseo o auditorio', '2027-03-31 23:59:59-05', 6),
    ('vida_universitaria', 'Vida universitaria',
     'Comparte una fotografía de una actividad o evento universitario con el filtro Firma Don Bosco.',
     75, 'weekly', 'celebration', 'firma_don_bosco', 'Evento universitario', null, 7)
on conflict (code) do update set
    title = excluded.title, description = excluded.description, xp = excluded.xp, kind = excluded.kind,
    icon = excluded.icon, required_filter = excluded.required_filter, place = excluded.place,
    ends_at = excluded.ends_at, sort_order = excluded.sort_order;
