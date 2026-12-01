-- =============================================================================
-- UPSGlam · Supabase Storage (buckets + políticas)
-- Ejecutar después de schema.sql.
--
-- Convención de rutas:  {user_id}/{request_id}.{ext}
--   - originals : imagen original subida por el usuario (privado)
--   - processed : imagen resultante del filtro GPU (lectura si el post es público)
--
-- El backend sube con la SERVICE ROLE KEY (omite RLS), pero SIEMPRE debe usar
-- la carpeta {user_id}/... para que las políticas de lectura sean coherentes.
-- =============================================================================

-- ---------------------------------------------------------------- buckets
insert into storage.buckets (id, name, public)
values ('originals', 'originals', false)
on conflict (id) do nothing;

insert into storage.buckets (id, name, public)
values ('processed', 'processed', false)
on conflict (id) do nothing;

-- ---------------------------------------------------------------- originals
drop policy if exists "originals_read_own" on storage.objects;
create policy "originals_read_own"
    on storage.objects for select to authenticated
    using (
        bucket_id = 'originals'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

drop policy if exists "originals_insert_own" on storage.objects;
create policy "originals_insert_own"
    on storage.objects for insert to authenticated
    with check (
        bucket_id = 'originals'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

drop policy if exists "originals_update_own" on storage.objects;
create policy "originals_update_own"
    on storage.objects for update to authenticated
    using (
        bucket_id = 'originals'
        and (storage.foldername(name))[1] = auth.uid()::text
    )
    with check (
        bucket_id = 'originals'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

drop policy if exists "originals_delete_own" on storage.objects;
create policy "originals_delete_own"
    on storage.objects for delete to authenticated
    using (
        bucket_id = 'originals'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

-- ---------------------------------------------------------------- processed
-- Lectura: dueño del archivo o cualquier imagen usada en un post público.
drop policy if exists "processed_read_own_or_public_post" on storage.objects;
create policy "processed_read_own_or_public_post"
    on storage.objects for select to authenticated
    using (
        bucket_id = 'processed'
        and (
            (storage.foldername(name))[1] = auth.uid()::text
            or exists (
                select 1 from public.posts p
                where p.image_path = storage.objects.name
                  and p.visibility = 'public'
            )
        )
    );

drop policy if exists "processed_insert_own" on storage.objects;
create policy "processed_insert_own"
    on storage.objects for insert to authenticated
    with check (
        bucket_id = 'processed'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

drop policy if exists "processed_update_own" on storage.objects;
create policy "processed_update_own"
    on storage.objects for update to authenticated
    using (
        bucket_id = 'processed'
        and (storage.foldername(name))[1] = auth.uid()::text
    )
    with check (
        bucket_id = 'processed'
        and (storage.foldername(name))[1] = auth.uid()::text
    );

drop policy if exists "processed_delete_own" on storage.objects;
create policy "processed_delete_own"
    on storage.objects for delete to authenticated
    using (
        bucket_id = 'processed'
        and (storage.foldername(name))[1] = auth.uid()::text
    );
