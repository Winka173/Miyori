-- Storage supplies contentLength for upload permission probes and size for
-- completed objects. Keep both tied to the reservation's exact object path.
create view miyori_cloud.media_object_paths as
  select a.id, a.status, miyori_cloud.media_path(a.couple_id, a.id, l.extension) as path,
    a.declared_bytes as bytes, l.mime
  from miyori_cloud.media_assets a join miyori_cloud.media_limits l on l.kind = a.media_kind
  union all
  select a.id, a.status, miyori_cloud.media_thumb_path(a.couple_id, a.id),
    a.declared_thumb, 'image/jpeg'
  from miyori_cloud.media_assets a where a.declared_thumb > 0;

create function miyori_cloud.media_object_id(object_name text) returns uuid
language sql immutable strict set search_path = '' as $$
  select case when substring(object_name from 38 for 36) ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
    then substring(object_name from 38 for 36)::uuid end;
$$;

create function miyori_cloud.media_upload_access(object_name text, object_metadata jsonb)
returns boolean language sql stable security definer set search_path = '' as $$
  select miyori_cloud.media_access(object_name, true) and exists (
    select 1 from miyori_cloud.media_object_paths p
    where p.id = miyori_cloud.media_object_id(object_name) and p.path = object_name
      and object_metadata->>'mimetype' = p.mime
      and coalesce(object_metadata->>'size', object_metadata->>'contentLength') = p.bytes::text
  );
$$;

-- The client policy covers authenticated raw uploads and TUS upload requests.
-- The signed-upload URL creation probe has its own Storage operation.
alter policy miyori_media_reserved_upload on storage.objects with check (
  bucket_id = 'miyori-media'
  and storage.allow_any_operation(array['object.upload', 'tus.upload.create', 'tus.upload.part', 'tus.upload.delete'])
  and miyori_cloud.media_upload_access(name, metadata)
);

-- Use the generated paths to recognize tracked objects, including retained
-- removals. Quarantine any unfinished reservation with mismatched stored
-- bytes (for example from a URL issued before the policy change).
create view miyori_cloud.media_cleanup_candidates as
  select o.name, p.id as asset_id
  from storage.objects o
  left join miyori_cloud.media_object_paths p on p.id = miyori_cloud.media_object_id(o.name)
    and p.path = o.name and p.status in ('reserved','ready','removed')
  where o.bucket_id = 'miyori-media' and (p.id is null or (p.status = 'reserved' and (
    o.metadata->>'size' is distinct from p.bytes::text or o.metadata->>'mimetype' is distinct from p.mime)));

revoke all on miyori_cloud.media_object_paths, miyori_cloud.media_cleanup_candidates
  from public, anon, authenticated;
revoke all on function miyori_cloud.media_object_id(text), miyori_cloud.media_upload_access(text,jsonb)
  from public, anon, authenticated;
grant execute on function miyori_cloud.media_upload_access(text,jsonb) to authenticated;

create or replace function public.miyori_v3_media_cleanup_batch()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare assets jsonb; strays jsonb; room uuid;
begin
  update miyori_cloud.media_assets a set status = 'removed', purge_after = clock_timestamp(), verify_lease = null
    where a.status = 'reserved' and a.id in (
      select distinct c.asset_id from miyori_cloud.media_cleanup_candidates c
      where c.asset_id is not null order by c.asset_id limit 32
    );
  update miyori_cloud.media_assets set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
    where status = 'reserved' and expires_at <= clock_timestamp();

  -- Use the same couple lock as push_plan when collecting unreferenced media.
  for room in
    select distinct a.couple_id from miyori_cloud.media_assets a
    where a.status = 'ready' and a.purpose = 'memory' and a.finalized_at < clock_timestamp() - interval '7 days'
      and not exists (select 1 from miyori_cloud.records r where r.couple_id = a.couple_id
        and r.kind = 'memory' and not r.deleted and r.payload->'assets' ? a.id::text)
    order by a.couple_id limit 20
  loop
    perform 1 from miyori_cloud.couples c where c.id = room for update skip locked;
    if not found then continue; end if;
    update miyori_cloud.media_assets a set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
      where a.couple_id = room and a.status = 'ready' and a.purpose = 'memory'
        and a.finalized_at < clock_timestamp() - interval '7 days'
        and not exists (select 1 from miyori_cloud.records r where r.couple_id = a.couple_id
          and r.kind = 'memory' and not r.deleted and r.payload->'assets' ? a.id::text);
  end loop;

  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'paths', p.paths)), '[]'::jsonb) into assets from (
    select a.id, jsonb_build_array(miyori_cloud.media_path(a.couple_id, a.id, l.extension))
        || case when a.declared_thumb > 0 then jsonb_build_array(miyori_cloud.media_thumb_path(a.couple_id, a.id))
           else '[]'::jsonb end as paths
    from miyori_cloud.media_assets a join miyori_cloud.media_limits l on l.kind = a.media_kind
    where a.status = 'removed' and a.purge_after <= clock_timestamp()
    order by a.purge_after, a.id limit 32
  ) p;
  select coalesce(jsonb_agg(x.name), '[]'::jsonb) into strays from (
    select c.name from miyori_cloud.media_cleanup_candidates c
    where c.asset_id is null order by c.name limit 64
  ) x;
  return jsonb_build_object('assets', assets, 'strays', strays);
end;
$$;

create or replace function public.miyori_v3_media_reject(room uuid, asset uuid, actor uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  update miyori_cloud.media_assets set status = 'removed', purge_after = clock_timestamp(), verify_lease = null
    where id = asset and couple_id = room and account_id = actor and status = 'reserved';
  return found;
end;
$$;
