-- =============================================================================
-- UPSGlam · Supabase Realtime
-- Ejecutar después de schema.sql. Habilita cambios en vivo para el feed,
-- likes y comentarios (la app Flutter se suscribe con el JWT del usuario).
-- =============================================================================

do $$
begin
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'posts'
    ) then
        alter publication supabase_realtime add table public.posts;
    end if;

    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'comments'
    ) then
        alter publication supabase_realtime add table public.comments;
    end if;

    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'likes'
    ) then
        alter publication supabase_realtime add table public.likes;
    end if;
end
$$;

-- Replica identity completa para recibir el registro anterior en UPDATE/DELETE
-- (útil para reconciliar contadores y listas en el cliente).
alter table public.posts    replica identity full;
alter table public.comments replica identity full;
