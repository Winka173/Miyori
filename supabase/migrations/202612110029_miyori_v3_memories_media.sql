-- Shared Memories, comments and reactions, and the general media pipeline
-- (V3 §9, §12.2 and §12.5).
--
-- Memories and albums are ordinary shared records (record kind registry from
-- 0026). They are protected by TLS, RLS and server access control, NOT by
-- end-to-end encryption. Private memories have no write path: the client
-- refuses to stage them and the validators accept only the shared fields.
--
-- Media objects live in the private `miyori-media` bucket under
-- `<couple>/<asset>.<ext>` and `<couple>/<asset>.thumb.jpg`. A reservation row
-- in `media_assets` reserves the declared bytes against the couple quota under
-- the couple row lock, so two concurrent reservations cannot both pass the
-- limit. The uploader may write only the generated paths of their own live
-- reservation. An Edge Function (miyori-media) checks the bytes, structure,
-- duration and digest with the service role before `media_finalize` makes the
-- asset readable. Members read finalized media through short-lived signed URLs
-- issued by Storage after the read policy below has checked the membership.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('miyori-media', 'miyori-media', false, 50000000, array['image/jpeg','audio/mp4','video/mp4']);

-- Per-kind limits. Operators can tighten them; the bucket limit stays the
-- hard ceiling. Durations carry a one-second container tolerance.
create table miyori_cloud.media_limits (
  kind text primary key check (kind in ('image','audio','video')),
  mime text not null unique check (mime in ('image/jpeg','audio/mp4','video/mp4')),
  extension text not null unique check (extension in ('jpg','m4a','mp4')),
  max_bytes bigint not null check (max_bytes between 32 and 50000000),
  max_duration_ms integer check (max_duration_ms between 1000 and 181000),
  max_thumb_bytes integer not null check (max_thumb_bytes between 0 and 400000),
  check ((kind = 'image') = (max_duration_ms is null))
);
insert into miyori_cloud.media_limits values
  ('image', 'image/jpeg', 'jpg', 6000000, null, 400000),
  ('audio', 'audio/mp4', 'm4a', 6000000, 181000, 0),
  ('video', 'video/mp4', 'mp4', 50000000, 61000, 400000);
alter table miyori_cloud.media_limits enable row level security;
revoke all on miyori_cloud.media_limits from public, anon, authenticated;

create table miyori_cloud.media_assets (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid not null references miyori_cloud.couples(id) on delete cascade,
  account_id uuid references auth.users(id) on delete set null,
  request_id uuid not null,
  media_kind text not null references miyori_cloud.media_limits(kind),
  -- 'memory' assets are released by the cleanup job once no live shared
  -- memory references them. Later features add their own purpose.
  purpose text not null default 'memory' check (purpose in ('memory')),
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  thumb_sha256 text check (thumb_sha256 ~ '^[0-9a-f]{64}$'),
  declared_bytes bigint not null check (declared_bytes between 32 and 50000000),
  declared_thumb integer not null default 0 check (declared_thumb between 0 and 400000),
  -- Charged bytes: the declared size while reserved, the verified size once
  -- ready and zero once the objects are gone.
  size_bytes bigint not null check (size_bytes between 0 and 50000000),
  thumb_bytes integer not null default 0 check (thumb_bytes between 0 and 400000),
  duration_ms integer check (duration_ms between 1 and 181000),
  status text not null default 'reserved' check (status in ('reserved','ready','removed','purged')),
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null default clock_timestamp() + interval '2 hours',
  finalized_at timestamptz,
  purge_after timestamptz,
  -- One verification at a time and a bounded number of tries per upload.
  verify_lease timestamptz,
  verify_attempts smallint not null default 0 check (verify_attempts between 0 and 12),
  unique (couple_id, request_id),
  check ((thumb_sha256 is null) = (declared_thumb = 0))
);
create unique index miyori_media_live_digest
  on miyori_cloud.media_assets(couple_id, media_kind, sha256) where status in ('reserved','ready');
create index miyori_media_room_usage
  on miyori_cloud.media_assets(couple_id) include (size_bytes, thumb_bytes) where status <> 'purged';
create index miyori_media_cleanup
  on miyori_cloud.media_assets(purge_after, expires_at) where status in ('reserved','removed');
create index miyori_media_open
  on miyori_cloud.media_assets(couple_id, account_id, created_at) where status = 'reserved';
create index miyori_media_ready
  on miyori_cloud.media_assets(finalized_at) where status = 'ready';
alter table miyori_cloud.media_assets enable row level security;
revoke all on miyori_cloud.media_assets from public, anon, authenticated;

create function miyori_cloud.media_path(room uuid, asset uuid, extension text)
returns text language sql immutable strict set search_path = '' as $$
  select room::text || '/' || asset::text || '.' || extension;
$$;

create function miyori_cloud.media_thumb_path(room uuid, asset uuid)
returns text language sql immutable strict set search_path = '' as $$
  select room::text || '/' || asset::text || '.thumb.jpg';
$$;

-- Storage policy helper. Malformed names are denied before any cast.
create function miyori_cloud.media_access(object_name text, uploading boolean)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := auth.uid();
begin
  if actor is null or uploading is null or public.miyori_v3_session_needs_factor()
     or not public.miyori_v3_session_active() or object_name is null
     or object_name !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.(jpg|m4a|mp4|thumb\.jpg)$' then
    return false;
  end if;
  return exists (
    select 1 from miyori_cloud.media_assets a
    join miyori_cloud.media_limits l on l.kind = a.media_kind
    join miyori_cloud.couples c on c.id = a.couple_id and c.closed_at is null
    join miyori_cloud.members m on m.couple_id = c.id and m.account_id = actor and m.left_at is null
    where a.id = substring(object_name from 38 for 36)::uuid
      and (object_name = miyori_cloud.media_path(c.id, a.id, l.extension)
        or (a.declared_thumb > 0 and object_name = miyori_cloud.media_thumb_path(c.id, a.id)))
      and case when uploading
        then a.account_id = actor and a.status = 'reserved' and a.expires_at > statement_timestamp()
        else a.status = 'ready' end
  );
end;
$$;

-- No update or delete policy: objects are immutable for clients. Removal goes
-- through media_remove and the service-role cleanup job.
create policy miyori_media_reserved_upload on storage.objects for insert to authenticated
with check (bucket_id = 'miyori-media' and miyori_cloud.media_access(name, true));
create policy miyori_media_member_read on storage.objects for select to authenticated
using (bucket_id = 'miyori-media' and miyori_cloud.media_access(name, false));

-- Bytes a couple stores: shared photos, Photobooth images and media assets
-- including thumbnails, plus sealed (E2EE) files when the E2EE migration has
-- added sealed_storage_used. Reservations count at their declared size.
do $$
begin
  execute format($f$
    create or replace function miyori_cloud.couple_storage_used(room uuid) returns bigint
    language sql stable set search_path = '' as $b$
      select ((select coalesce(sum(p.size_bytes), 0) from miyori_cloud.photos p
          where p.couple_id = room and p.status <> 'purged')
        + (select coalesce(sum(a.size_bytes + a.thumb_bytes), 0) from miyori_cloud.media_assets a
          where a.couple_id = room and a.status <> 'purged')%s)::bigint
    $b$ $f$,
    case when to_regprocedure('miyori_cloud.sealed_storage_used(uuid)') is not null
      then ' + miyori_cloud.sealed_storage_used(room)' else '' end);
end;
$$;

create function miyori_cloud.media_signal(room uuid) returns void
language sql set search_path = '' as $$
  select realtime.send('{}'::jsonb, 'media', 'miyori-v3:' || m.account_id::text, true)
  from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
$$;

create function miyori_cloud.media_ticket(a miyori_cloud.media_assets) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('status', a.status, 'id', a.id,
    'path', miyori_cloud.media_path(a.couple_id, a.id, l.extension),
    'thumb_path', case when a.declared_thumb > 0 then miyori_cloud.media_thumb_path(a.couple_id, a.id) end,
    'expires_at', a.expires_at)
  from miyori_cloud.media_limits l where l.kind = a.media_kind;
$$;

create function public.miyori_v3_media_reserve(room uuid, operation uuid, media_kind text,
  bytes bigint, digest text, thumb integer default 0, thumb_digest text default null,
  duration integer default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); a miyori_cloud.media_assets; l miyori_cloud.media_limits;
  used bigint; capacity bigint;
begin
  -- The couple row lock serializes every reservation, finalization and
  -- photo reservation of this couple, so concurrent uploads see each other.
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  select * into l from miyori_cloud.media_limits k where k.kind = media_kind;
  if not found or operation is null or digest is null or digest !~ '^[0-9a-f]{64}$'
     or bytes is null or bytes not between 32 and l.max_bytes
     or thumb is null or thumb not between 0 and l.max_thumb_bytes
     or (thumb = 0) <> (thumb_digest is null)
     or (thumb_digest is not null and thumb_digest !~ '^[0-9a-f]{64}$')
     or (l.max_duration_ms is null) <> (duration is null)
     or (duration is not null and duration not between 1 and l.max_duration_ms) then
    raise exception 'Invalid media reservation' using errcode = '22023';
  end if;

  select * into a from miyori_cloud.media_assets x where x.couple_id = room and x.request_id = operation;
  if found then
    if a.account_id is distinct from actor
       or (a.media_kind, a.sha256, a.declared_bytes, a.declared_thumb, a.thumb_sha256, a.duration_ms)
          is distinct from (media_kind, digest, bytes, thumb, thumb_digest, duration) then
      raise exception 'Media operation already used' using errcode = '23505';
    end if;
    if a.status = 'reserved' and a.expires_at <= clock_timestamp() then
      return jsonb_build_object('status', 'expired');
    end if;
    return miyori_cloud.media_ticket(a);
  end if;

  -- Release this couple's lapsed reservations before checking digest and
  -- quota. A late upload still in flight is deleted by the cleanup job.
  update miyori_cloud.media_assets set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
    where couple_id = room and status = 'reserved' and expires_at <= clock_timestamp();

  -- Deduplicate only inside this couple. Nothing reveals other couples' files.
  select * into a from miyori_cloud.media_assets x where x.couple_id = room
    and x.media_kind = miyori_v3_media_reserve.media_kind and x.sha256 = digest and x.status in ('reserved','ready');
  if found then
    if a.status = 'reserved' then return jsonb_build_object('status', 'busy'); end if;
    return jsonb_build_object('status', 'ready', 'id', a.id);
  end if;

  if (select count(*) from miyori_cloud.media_assets x where x.couple_id = room and x.account_id = actor
      and x.status = 'reserved') >= 6
    or (select count(*) from miyori_cloud.media_assets x where x.couple_id = room and x.account_id = actor
      and x.created_at > clock_timestamp() - interval '1 hour') >= 120 then
    return jsonb_build_object('status', 'rate');
  end if;

  capacity := miyori_cloud.couple_storage_limit(room);
  used := miyori_cloud.couple_storage_used(room);
  if capacity is null or used + bytes + thumb > capacity then
    return jsonb_build_object('status', 'quota', 'used', used, 'limit', coalesce(capacity, 0));
  end if;

  insert into miyori_cloud.media_assets(couple_id, account_id, request_id, media_kind, sha256, thumb_sha256,
      declared_bytes, declared_thumb, size_bytes, thumb_bytes, duration_ms)
    values (room, actor, operation, media_kind, digest, thumb_digest, bytes, thumb, bytes, thumb, duration)
    returning * into a;
  return miyori_cloud.media_ticket(a);
end;
$$;

-- The Edge Function asks with the uploader's token which object it must check.
create function public.miyori_v3_media_verification_claim(room uuid, asset uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); a miyori_cloud.media_assets; l miyori_cloud.media_limits;
begin
  perform miyori_cloud.assert_paired(room, actor);
  select * into a from miyori_cloud.media_assets x where x.id = asset and x.couple_id = room and x.account_id = actor;
  if not found or a.status not in ('reserved','ready') then
    raise exception 'Media is unavailable' using errcode = '42501';
  end if;
  if a.status = 'reserved' and a.expires_at <= clock_timestamp() then
    return jsonb_build_object('status', 'expired');
  end if;
  if a.status = 'reserved' then
    if a.verify_lease > clock_timestamp() then
      return jsonb_build_object('status', 'busy');
    end if;
    if a.verify_attempts >= 12 then
      update miyori_cloud.media_assets set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
        where id = a.id;
      return jsonb_build_object('status', 'expired');
    end if;
    update miyori_cloud.media_assets set verify_lease = clock_timestamp() + interval '90 seconds',
        verify_attempts = verify_attempts + 1
      where id = a.id;
  end if;
  select * into strict l from miyori_cloud.media_limits k where k.kind = a.media_kind;
  return miyori_cloud.media_ticket(a) || jsonb_build_object('kind', a.media_kind, 'mime', l.mime,
    'bytes', a.declared_bytes, 'thumb', a.declared_thumb, 'sha256', a.sha256, 'thumb_sha256', a.thumb_sha256,
    'max_duration_ms', l.max_duration_ms);
end;
$$;

create function public.miyori_v3_media_finalize(room uuid, asset uuid, actor uuid,
  verified_size bigint, verified_thumb integer, verified_duration integer)
returns boolean language plpgsql security definer set search_path = '' as $$
declare a miyori_cloud.media_assets; l miyori_cloud.media_limits;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  select * into a from miyori_cloud.media_assets x
    where x.id = asset and x.couple_id = room and x.account_id = actor for update;
  if not found then return false; end if;
  if a.status = 'ready' then return true; end if;
  select * into strict l from miyori_cloud.media_limits k where k.kind = a.media_kind;
  if a.status <> 'reserved' or a.expires_at <= clock_timestamp()
     or verified_size is distinct from a.declared_bytes
     or verified_thumb is distinct from a.declared_thumb
     or (l.max_duration_ms is null) <> (verified_duration is null)
     or (verified_duration is not null and verified_duration not between 1 and l.max_duration_ms)
     or not exists (
       select 1 from storage.objects o where o.bucket_id = 'miyori-media'
         and o.name = miyori_cloud.media_path(room, asset, l.extension)
         and o.metadata->>'mimetype' = l.mime and o.metadata->>'size' = verified_size::text)
     or (a.declared_thumb > 0 and not exists (
       select 1 from storage.objects o where o.bucket_id = 'miyori-media'
         and o.name = miyori_cloud.media_thumb_path(room, asset)
         and o.metadata->>'mimetype' = 'image/jpeg' and o.metadata->>'size' = verified_thumb::text)) then
    return false;
  end if;
  update miyori_cloud.media_assets set status = 'ready', size_bytes = verified_size,
      thumb_bytes = verified_thumb, duration_ms = verified_duration, finalized_at = clock_timestamp(),
      verify_lease = null
    where id = asset;
  perform miyori_cloud.media_signal(room);
  return true;
end;
$$;

-- The verifier rejected the stored bytes: release the reservation now so the
-- cleanup job deletes the objects within minutes instead of at expiry.
create function public.miyori_v3_media_reject(room uuid, asset uuid, actor uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  update miyori_cloud.media_assets set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes',
      verify_lease = null
    where id = asset and couple_id = room and account_id = actor and status = 'reserved';
  return found;
end;
$$;

-- Metadata of finalized assets the caller may read. Unknown, foreign or
-- unfinished identifiers are left out without saying why.
create function public.miyori_v3_media_info(room uuid, assets uuid[])
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); result jsonb;
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room, actor);
  if assets is null or cardinality(assets) > 40 then
    raise exception 'Invalid media request' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'kind', a.media_kind, 'bytes', a.size_bytes,
      'thumb', a.thumb_bytes > 0, 'duration_ms', a.duration_ms, 'mine', a.account_id = actor,
      'path', miyori_cloud.media_path(a.couple_id, a.id, l.extension),
      'thumb_path', case when a.thumb_bytes > 0 then miyori_cloud.media_thumb_path(a.couple_id, a.id) end)
      order by a.id), '[]'::jsonb)
    into result from miyori_cloud.media_assets a join miyori_cloud.media_limits l on l.kind = a.media_kind
    where a.couple_id = room and a.status = 'ready' and a.id = any(assets);
  return result;
end;
$$;

create function public.miyori_v3_media_quota(room uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_member(room, actor);
  return jsonb_build_object('plan', miyori_cloud.couple_storage_plan(room),
    'used', miyori_cloud.couple_storage_used(room),
    'limit', coalesce(miyori_cloud.couple_storage_limit(room), 0),
    'plans', (select jsonb_object_agg(s.plan, s.byte_limit) from miyori_cloud.storage_limits s));
end;
$$;

-- Cancels the caller's own unfinished reservation or removes the caller's own
-- finalized asset. Bytes stay charged until the object is really gone.
create function public.miyori_v3_media_remove(room uuid, asset uuid default null, operation uuid default null)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_member(room, actor);
  if (asset is null) = (operation is null) then
    raise exception 'Specify exactly one media identifier' using errcode = '22023';
  end if;
  update miyori_cloud.media_assets set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
    where couple_id = room and account_id = actor
      and ((asset is not null and id = asset and status = 'ready')
        or (operation is not null and request_id = operation and status = 'reserved'));
  if not found then return false; end if;
  perform miyori_cloud.media_signal(room);
  return true;
end;
$$;

create function public.miyori_v3_media_cleanup_batch()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare assets jsonb; strays jsonb; room uuid;
begin
  update miyori_cloud.media_assets set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
    where status = 'reserved' and expires_at <= clock_timestamp();
  -- Orphans: a memory asset that no live shared memory has referenced for a
  -- week after upload (abandoned publish, deleted memory). The couple lock
  -- (taken by push_plan too) keeps a concurrent memory save from racing it.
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
  -- Strays: objects without a live reservation or asset, for example a late
  -- upload through a signed upload URL after the reservation was purged.
  select coalesce(jsonb_agg(x.name), '[]'::jsonb) into strays from (
    select o.name from storage.objects o
    where o.bucket_id = 'miyori-media' and not exists (
      select 1 from miyori_cloud.media_assets a
      where a.couple_id::text = split_part(o.name, '/', 1)
        and a.id::text = split_part(split_part(o.name, '/', 2), '.', 1)
        and a.status in ('reserved','ready','removed'))
    order by o.name limit 64
  ) x;
  return jsonb_build_object('assets', assets, 'strays', strays);
end;
$$;

create function public.miyori_v3_media_cleanup_ack(asset uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  update miyori_cloud.media_assets a set status = 'purged', size_bytes = 0, thumb_bytes = 0
    where a.id = asset and a.status = 'removed'
      and not exists (select 1 from storage.objects o where o.bucket_id = 'miyori-media'
        and split_part(o.name, '/', 1) = a.couple_id::text
        and split_part(split_part(o.name, '/', 2), '.', 1) = a.id::text);
  return found;
end;
$$;

-- Unpair revokes reads at once (media_access needs an open couple). Retained
-- finalized media is deleted after 30 days, unfinished uploads after the
-- grace period, and everything after the grace period when a member is
-- deleting their account.
create function miyori_cloud.media_on_unpair() returns trigger
language plpgsql set search_path = '' as $$
declare deleting boolean := exists (
  select 1 from miyori_cloud.account_deletions d join miyori_cloud.members m on m.account_id = d.account_id
  where m.couple_id = new.id);
begin
  update miyori_cloud.media_assets set status = 'removed',
    purge_after = clock_timestamp() + case when deleting or status = 'reserved'
      then interval '5 minutes' else interval '30 days' end
    where couple_id = new.id and status in ('reserved','ready');
  return new;
end;
$$;
create trigger miyori_media_close after update of closed_at on miyori_cloud.couples
  for each row when (old.closed_at is null and new.closed_at is not null)
  execute function miyori_cloud.media_on_unpair();

create function miyori_cloud.media_on_account_deletion() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.account_id is null then return new; end if;
  -- Same lock order as finalize and the deletion request: couples by id.
  perform 1 from miyori_cloud.couples c
    where exists (select 1 from miyori_cloud.members m where m.couple_id = c.id and m.account_id = new.account_id)
    order by c.id for update;
  update miyori_cloud.media_assets a set status = 'removed',
    purge_after = least(coalesce(a.purge_after, 'infinity'), clock_timestamp() + interval '5 minutes')
    where a.status in ('reserved','ready','removed') and (a.account_id = new.account_id
      or exists (select 1 from miyori_cloud.members m where m.couple_id = a.couple_id and m.account_id = new.account_id));
  return new;
end;
$$;
create trigger miyori_media_account_deletion after insert on miyori_cloud.account_deletions
  for each row execute function miyori_cloud.media_on_account_deletion();

-- Account deletion waits until the media objects of the account's rooms are
-- gone. The deletion worker removes photo objects itself; miyori-media
-- objects are removed by the media cleanup job (scheduled above to five
-- minutes), after which this list no longer holds them.
create or replace function miyori_cloud.account_deletion_objects(actor uuid) returns table(path text)
language sql stable set search_path = '' as $$
  select o.name from storage.objects o
  where o.bucket_id in ('miyori-shared-photos', 'miyori-media') and (
    o.owner_id = actor::text or exists (
      select 1 from miyori_cloud.members m
      where m.account_id = actor and m.couple_id::text = split_part(o.name,'/',1)
    )
  );
$$;

-- Shared photos and Photobooth now use the plan-aware storage functions, so
-- photos and media share one couple allowance.
create or replace function public.miyori_v3_photo_prepare(room uuid, operation uuid, digest text, description text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); result miyori_cloud.photos; used bigint; capacity bigint;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_photo_couple(room, actor);
  if operation is null or digest is null or digest !~ '^[0-9a-f]{64}$'
     or description is null or char_length(description) > 160 then
    raise exception 'Invalid photo reservation' using errcode = '22023';
  end if;

  select * into result from miyori_cloud.photos where couple_id = room and request_id = operation;
  if found then
    if result.booth_id is not null or result.account_id is distinct from actor or result.sha256 <> digest or result.caption <> description then
      raise exception 'Photo operation already used' using errcode = '23505';
    end if;
    if result.status = 'reserved' and result.expires_at <= clock_timestamp() then
      return jsonb_build_object('status','expired');
    end if;
    return jsonb_build_object('status',result.status,'id',result.id,'path',miyori_cloud.photo_path(room,result.id));
  end if;

  select * into result from miyori_cloud.photos where couple_id = room and sha256 = digest
    and booth_id is null and status in ('reserved','ready');
  if found then
    if result.status = 'reserved' then
      return jsonb_build_object('status','busy');
    end if;
    return jsonb_build_object('status','ready','id',result.id);
  end if;

  capacity := miyori_cloud.couple_storage_limit(room);
  used := miyori_cloud.couple_storage_used(room);
  if capacity is null or used + 6000000 > capacity then
    return jsonb_build_object('status','quota');
  end if;

  insert into miyori_cloud.photos(couple_id,account_id,request_id,sha256,caption)
    values(room,actor,operation,digest,description) returning * into result;
  return jsonb_build_object('status','reserved','id',result.id,'path',miyori_cloud.photo_path(room,result.id));
end;
$$;

create or replace function public.miyori_v3_photo_list(room uuid, before_time timestamptz default null, before_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); capacity bigint; used bigint; result jsonb;
begin
  perform miyori_cloud.assert_photo_couple(room,actor);
  if (before_time is null) <> (before_id is null) then
    raise exception 'Incomplete photo page cursor' using errcode = '22023';
  end if;
  capacity := coalesce(miyori_cloud.couple_storage_limit(room), 0);
  used := miyori_cloud.couple_storage_used(room);
  select coalesce(jsonb_agg(to_jsonb(x) order by x.published_at desc, x.id desc), '[]'::jsonb) into result
    from (
      select id, caption, published_at, size_bytes, (account_id = actor) as mine
      from miyori_cloud.photos
      where couple_id = room and status = 'ready' and booth_id is null
        and (before_time is null or (published_at,id) < (before_time,before_id))
      order by published_at desc, id desc limit 25
    ) x;
  return jsonb_build_object('photos',result,'used',used,'limit',capacity);
end;
$$;

create or replace function public.miyori_v3_booth_reserve(
  room uuid, session uuid, operation uuid, version smallint, expected integer, slot smallint,
  digest text, bytes integer
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); b miyori_cloud.booth_sessions; p miyori_cloud.photos; used bigint; limit_bytes bigint;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  select * into b from miyori_cloud.booth_sessions s where s.id = session and s.couple_id = room;
  if not found then raise exception 'Photobooth session is unavailable' using errcode = '42501'; end if;
  if version is distinct from b.template_version then return jsonb_build_object('status','version'); end if;
  if operation is null or digest is null or digest !~ '^[0-9a-f]{64}$' or bytes is null
    or bytes not between 32 and 6000000 or slot is null or slot not between -1 and b.frame_count / 2 - 1
  then raise exception 'Invalid Photobooth photo' using errcode = '22023'; end if;
  select * into p from miyori_cloud.photos q where q.couple_id = room and q.request_id = operation;
  if found then
    if (p.booth_id,p.account_id,p.booth_slot,p.booth_base,p.sha256,p.expected_bytes)
      is distinct from (session,actor,slot,expected,digest,bytes)
    then raise exception 'Photobooth upload already used' using errcode = '23505'; end if;
    if p.status <> 'reserved' or p.expires_at > clock_timestamp() then
      return jsonb_build_object('status',p.status,'id',p.id,'path',miyori_cloud.photo_path(room,p.id));
    end if;
    return jsonb_build_object('status','expired');
  end if;
  if b.expires_at <= clock_timestamp() or b.state not in ('shooting','review') then
    return jsonb_build_object('status','unavailable');
  end if;
  if (slot = -1 and (b.state <> 'review' or b.host_id <> actor))
    or (slot >= 0 and b.host_id <> actor and not b.host_ready) then
    return jsonb_build_object('status','unavailable');
  end if;
  if expected is distinct from b.revision then return jsonb_build_object('status','conflict'); end if;
  if (select count(*) from miyori_cloud.photos q where q.booth_id = session and q.account_id = actor
       and (q.status = 'reserved' and q.expires_at > clock_timestamp()
         or q.created_at > statement_timestamp() - interval '1 minute')) >= 16 then
    return jsonb_build_object('status','busy');
  end if;
  limit_bytes := miyori_cloud.couple_storage_limit(room);
  used := miyori_cloud.couple_storage_used(room);
  if limit_bytes is null or used + 6000000 > limit_bytes then return jsonb_build_object('status','quota'); end if;
  insert into miyori_cloud.photos(couple_id,account_id,request_id,sha256,caption,booth_id,booth_slot,booth_base,expected_bytes)
    values(room,actor,operation,digest,'',session,slot,expected,bytes) returning * into p;
  return jsonb_build_object('status','reserved','id',p.id,'path',miyori_cloud.photo_path(room,p.id));
end;
$$;

-- Shared record kinds. Validators accept only the shared fields; local file
-- names, private links and seal state have no place in the payload.
create function miyori_cloud.media_uuid_list(value jsonb, maximum integer) returns boolean
language sql immutable set search_path = '' as $$
  select jsonb_typeof(value) = 'array' and jsonb_array_length(value) <= maximum
    and not exists (select 1 from jsonb_array_elements(value) i
      where jsonb_typeof(i) <> 'string' or (i #>> '{}') !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
    and (select count(distinct i #>> '{}') from jsonb_array_elements(value) i) = jsonb_array_length(value);
$$;

create function miyori_cloud.valid_memory(payload jsonb) returns boolean
language plpgsql stable set search_path = '' as $$
declare key text; value jsonb;
begin
  if payload - array['title','date','body','location','category','customCategory','tags',
      'assets','boothSession','boothPrint'] <> '{}'::jsonb
     or jsonb_typeof(payload->'title') is distinct from 'string'
     or length(btrim(payload->>'title')) not between 1 and 170
     or jsonb_typeof(payload->'date') is distinct from 'string'
     or (payload->>'date') !~ '^\d{4}-\d{2}-\d{2}$'
     or (payload ? 'boothSession') <> (payload ? 'boothPrint') then
    return false;
  end if;
  perform (payload->>'date')::date;
  for key, value in select * from jsonb_each(payload) loop
    case key
      when 'assets' then
        if not miyori_cloud.media_uuid_list(value, 12) then return false; end if;
      when 'boothSession', 'boothPrint' then
        if jsonb_typeof(value) <> 'string'
          or (value #>> '{}') !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then return false; end if;
      else
        if jsonb_typeof(value) <> 'string' or length(value #>> '{}') > (case key
          when 'body' then 12000 when 'location' then 300 when 'tags' then 500
          when 'category' then 60 when 'customCategory' then 60 else 170 end) then return false; end if;
    end case;
  end loop;
  return true;
exception when datetime_field_overflow or invalid_datetime_format then
  return false;
end;
$$;

create function miyori_cloud.valid_album(payload jsonb) returns boolean
language sql stable set search_path = '' as $$
  select coalesce(payload - array['title','body','members','coverMemory'] = '{}'::jsonb
    and jsonb_typeof(payload->'title') = 'string'
    and length(btrim(payload->>'title')) between 1 and 170
    and (not payload ? 'body' or (jsonb_typeof(payload->'body') = 'string' and length(payload->>'body') <= 2000))
    and (not payload ? 'members' or miyori_cloud.media_uuid_list(payload->'members', 500))
    and (not payload ? 'coverMemory' or jsonb_typeof(payload->'coverMemory') = 'null'
      or (jsonb_typeof(payload->'coverMemory') = 'string'
        and (payload->>'coverMemory') ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$')), false);
$$;

insert into miyori_cloud.record_kinds(kind, validator) values
  ('memory', 'miyori_cloud.valid_memory(jsonb)'),
  ('album', 'miyori_cloud.valid_album(jsonb)');

-- Comments and reactions on shared memories. Either member reads; only the
-- author edits or deletes a comment. The memory record must be live.
create table miyori_cloud.memory_comments (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid not null references miyori_cloud.couples(id) on delete cascade,
  memory_id uuid not null,
  account_id uuid not null,
  request_id uuid not null,
  body text not null check (
    char_length(body) between 1 and 500 and body = btrim(body)
    and body !~ '[\x01-\x09\x0b-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069]'
  ),
  created_at timestamptz not null default clock_timestamp(),
  edited_at timestamptz,
  unique (couple_id, request_id),
  foreign key (couple_id, memory_id) references miyori_cloud.records(couple_id, id) on delete cascade,
  foreign key (couple_id, account_id) references miyori_cloud.members(couple_id, account_id)
);
create index miyori_memory_comment_order on miyori_cloud.memory_comments(couple_id, memory_id, created_at, id);
create index miyori_memory_comment_author on miyori_cloud.memory_comments(couple_id, account_id, created_at);
alter table miyori_cloud.memory_comments enable row level security;
revoke all on miyori_cloud.memory_comments from public, anon, authenticated;

create table miyori_cloud.memory_reactions (
  couple_id uuid not null references miyori_cloud.couples(id) on delete cascade,
  memory_id uuid not null,
  account_id uuid not null,
  reaction text not null check (reaction in ('heart','hug','laugh','wow','tears','sparkle')),
  created_at timestamptz not null default clock_timestamp(),
  primary key (couple_id, memory_id, account_id),
  foreign key (couple_id, memory_id) references miyori_cloud.records(couple_id, id) on delete cascade,
  foreign key (couple_id, account_id) references miyori_cloud.members(couple_id, account_id)
);
alter table miyori_cloud.memory_reactions enable row level security;
revoke all on miyori_cloud.memory_reactions from public, anon, authenticated;

-- Add the notice kinds to whatever list the current constraint holds, so this
-- migration keeps kinds added by migrations written in parallel.
do $$
declare kinds text[];
begin
  select array_agg(distinct m[1] order by m[1]) into kinds
    from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([a-z_]+)''', 'g') m
    where c.conrelid = 'miyori_cloud.notifications'::regclass and c.conname = 'miyori_notice_kind';
  kinds := array(select distinct unnest(coalesce(kinds, array[]::text[])
    || array['memory_comment','memory_reaction']) order by 1);
  alter table miyori_cloud.notifications drop constraint if exists miyori_notice_kind;
  execute format('alter table miyori_cloud.notifications add constraint miyori_notice_kind check (kind = any (%L::text[]))', kinds);
end;
$$;

create function miyori_cloud.memory_signal(room uuid) returns void
language sql set search_path = '' as $$
  select realtime.send('{}'::jsonb, 'memories', 'miyori-v3:' || m.account_id::text, true)
  from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
$$;

create function miyori_cloud.assert_shared_memory(room uuid, memory uuid) returns void
language plpgsql stable set search_path = '' as $$
begin
  if memory is null or not exists (select 1 from miyori_cloud.records r
      where r.couple_id = room and r.id = memory and r.kind = 'memory' and not r.deleted) then
    raise exception 'This memory is unavailable' using errcode = 'P0002';
  end if;
end;
$$;

create function miyori_cloud.valid_comment(message text) returns boolean
language sql immutable set search_path = '' as $$
  select message is not null and char_length(message) between 1 and 500 and message = btrim(message)
    and message !~ '[\x01-\x09\x0b-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069]';
$$;

create function public.miyori_v3_memory_feedback(room uuid, memory uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); comments jsonb; reactions jsonb;
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room, actor);
  perform miyori_cloud.assert_shared_memory(room, memory);
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'body', c.body, 'mine', c.account_id = actor,
      'created_at', c.created_at, 'edited_at', c.edited_at) order by c.created_at, c.id), '[]'::jsonb)
    into comments from miyori_cloud.memory_comments c where c.couple_id = room and c.memory_id = memory;
  select coalesce(jsonb_agg(jsonb_build_object('reaction', r.reaction, 'mine', r.account_id = actor)
      order by r.account_id = actor desc), '[]'::jsonb)
    into reactions from miyori_cloud.memory_reactions r where r.couple_id = room and r.memory_id = memory;
  return jsonb_build_object('comments', comments, 'reactions', reactions);
end;
$$;

create function public.miyori_v3_memory_comment(room uuid, memory uuid, operation uuid, message text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); c miyori_cloud.memory_comments;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  if operation is null or not miyori_cloud.valid_comment(message) then
    raise exception 'Invalid comment' using errcode = '22023';
  end if;
  select * into c from miyori_cloud.memory_comments x where x.couple_id = room and x.request_id = operation;
  if found then
    if c.account_id <> actor or c.memory_id <> memory then
      raise exception 'Comment operation already used' using errcode = '23505';
    end if;
    return jsonb_build_object('status', 'duplicate', 'id', c.id);
  end if;
  perform miyori_cloud.assert_shared_memory(room, memory);
  if (select count(*) from miyori_cloud.memory_comments x where x.couple_id = room and x.memory_id = memory) >= 200 then
    return jsonb_build_object('status', 'full');
  end if;
  if (select count(*) from miyori_cloud.memory_comments x where x.couple_id = room and x.account_id = actor
      and x.created_at > clock_timestamp() - interval '1 minute') >= 12
    or (select count(*) from miyori_cloud.memory_comments x where x.couple_id = room and x.account_id = actor
      and x.created_at > clock_timestamp() - interval '1 day') >= 300 then
    return jsonb_build_object('status', 'rate');
  end if;
  insert into miyori_cloud.memory_comments(couple_id, memory_id, account_id, request_id, body)
    values (room, memory, actor, operation, message) returning * into c;
  perform miyori_cloud.notify_partner(room, actor, 'memory_comment', memory, operation);
  perform miyori_cloud.memory_signal(room);
  return jsonb_build_object('status', 'applied', 'id', c.id);
end;
$$;

create function public.miyori_v3_memory_comment_edit(room uuid, comment uuid, message text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); c miyori_cloud.memory_comments;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  if not miyori_cloud.valid_comment(message) then
    raise exception 'Invalid comment' using errcode = '22023';
  end if;
  select * into c from miyori_cloud.memory_comments x
    where x.id = comment and x.couple_id = room and x.account_id = actor for update;
  if not found then return false; end if;
  perform miyori_cloud.assert_shared_memory(room, c.memory_id);
  if c.body = message then return true; end if;
  update miyori_cloud.memory_comments set body = message, edited_at = clock_timestamp() where id = comment;
  perform miyori_cloud.memory_signal(room);
  return true;
end;
$$;

create function public.miyori_v3_memory_comment_delete(room uuid, comment uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  delete from miyori_cloud.memory_comments where id = comment and couple_id = room and account_id = actor;
  if not found then return false; end if;
  perform miyori_cloud.memory_signal(room);
  return true;
end;
$$;

-- One reaction per member and memory. Passing null clears it. The notice key
-- is derived from memory, member and reaction, so toggling cannot flood the
-- partner's inbox.
create function public.miyori_v3_memory_react(room uuid, memory uuid, reaction text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); previous text;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  if reaction is not null and reaction not in ('heart','hug','laugh','wow','tears','sparkle') then
    raise exception 'Unknown reaction' using errcode = '22023';
  end if;
  perform miyori_cloud.assert_shared_memory(room, memory);
  select r.reaction into previous from miyori_cloud.memory_reactions r
    where r.couple_id = room and r.memory_id = memory and r.account_id = actor;
  if previous is not distinct from reaction then return 'applied'; end if;
  if reaction is null then
    delete from miyori_cloud.memory_reactions r where r.couple_id = room and r.memory_id = memory and r.account_id = actor;
  else
    insert into miyori_cloud.memory_reactions(couple_id, memory_id, account_id, reaction)
      values (room, memory, actor, reaction)
      on conflict (couple_id, memory_id, account_id) do update set reaction = excluded.reaction,
        created_at = clock_timestamp();
    perform miyori_cloud.notify_partner(room, actor, 'memory_reaction', memory,
      md5('miyori:reaction:' || memory::text || ':' || actor::text || ':' || reaction)::uuid);
  end if;
  perform miyori_cloud.memory_signal(room);
  return case when reaction is null then 'cleared' else 'applied' end;
end;
$$;

revoke all on function miyori_cloud.media_path(uuid,uuid,text), miyori_cloud.media_thumb_path(uuid,uuid),
  miyori_cloud.media_access(text,boolean), miyori_cloud.media_signal(uuid),
  miyori_cloud.media_ticket(miyori_cloud.media_assets), miyori_cloud.media_on_unpair(),
  miyori_cloud.media_on_account_deletion(), miyori_cloud.media_uuid_list(jsonb,integer),
  miyori_cloud.valid_memory(jsonb), miyori_cloud.valid_album(jsonb), miyori_cloud.memory_signal(uuid),
  miyori_cloud.assert_shared_memory(uuid,uuid), miyori_cloud.valid_comment(text)
  from public, anon, authenticated;
grant execute on function miyori_cloud.media_access(text,boolean) to authenticated;
revoke all on function public.miyori_v3_media_reserve(uuid,uuid,text,bigint,text,integer,text,integer),
  public.miyori_v3_media_verification_claim(uuid,uuid),
  public.miyori_v3_media_finalize(uuid,uuid,uuid,bigint,integer,integer),
  public.miyori_v3_media_info(uuid,uuid[]), public.miyori_v3_media_quota(uuid),
  public.miyori_v3_media_remove(uuid,uuid,uuid), public.miyori_v3_media_cleanup_batch(),
  public.miyori_v3_media_cleanup_ack(uuid), public.miyori_v3_media_reject(uuid,uuid,uuid),
  public.miyori_v3_memory_feedback(uuid,uuid), public.miyori_v3_memory_comment(uuid,uuid,uuid,text),
  public.miyori_v3_memory_comment_edit(uuid,uuid,text), public.miyori_v3_memory_comment_delete(uuid,uuid),
  public.miyori_v3_memory_react(uuid,uuid,text)
  from public, anon, authenticated;
grant execute on function public.miyori_v3_media_reserve(uuid,uuid,text,bigint,text,integer,text,integer),
  public.miyori_v3_media_verification_claim(uuid,uuid),
  public.miyori_v3_media_info(uuid,uuid[]), public.miyori_v3_media_quota(uuid),
  public.miyori_v3_media_remove(uuid,uuid,uuid),
  public.miyori_v3_memory_feedback(uuid,uuid), public.miyori_v3_memory_comment(uuid,uuid,uuid,text),
  public.miyori_v3_memory_comment_edit(uuid,uuid,text), public.miyori_v3_memory_comment_delete(uuid,uuid),
  public.miyori_v3_memory_react(uuid,uuid,text)
  to authenticated;
grant execute on function public.miyori_v3_media_finalize(uuid,uuid,uuid,bigint,integer,integer),
  public.miyori_v3_media_cleanup_batch(), public.miyori_v3_media_cleanup_ack(uuid),
  public.miyori_v3_media_reject(uuid,uuid,uuid) to service_role;
