insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('miyori-shared-photos', 'miyori-shared-photos', false, 6000000, array['image/jpeg']);

-- Limits can be adjusted by operators. Purchase verification will consume the
-- other tiers when it is available. No client can assign a tier.
create table miyori_cloud.storage_limits (
  plan text primary key check (plan in ('free', 'monthly', 'lifetime')),
  byte_limit bigint not null check (byte_limit >= 0)
);
insert into miyori_cloud.storage_limits values
  ('free', 100000000), ('monthly', 5000000000), ('lifetime', 1000000000);
alter table miyori_cloud.storage_limits enable row level security;
revoke all on miyori_cloud.storage_limits from public, anon, authenticated;

create table miyori_cloud.photos (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid not null references miyori_cloud.couples(id),
  account_id uuid references auth.users(id) on delete set null,
  request_id uuid not null,
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  caption text not null check (char_length(caption) <= 160),
  status text not null default 'reserved' check (status in ('reserved','ready','removed','purged')),
  size_bytes bigint not null default 6000000 check (size_bytes between 0 and 6000000),
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null default clock_timestamp() + interval '45 minutes',
  published_at timestamptz,
  purge_after timestamptz,
  unique (couple_id, request_id)
);
create unique index miyori_photo_live_digest
  on miyori_cloud.photos(couple_id, sha256) where status in ('reserved','ready');
create index miyori_photo_gallery
  on miyori_cloud.photos(couple_id, published_at desc, id desc) where status = 'ready';
create index miyori_photo_room_usage
  on miyori_cloud.photos(couple_id) include (size_bytes) where status != 'purged';
create index miyori_photo_cleanup
  on miyori_cloud.photos(purge_after, expires_at) where status in ('reserved','removed');
alter table miyori_cloud.photos enable row level security;
revoke all on miyori_cloud.photos from public, anon, authenticated;

create function miyori_cloud.photo_path(room uuid, photo uuid)
returns text language sql immutable strict set search_path = '' as $$
  select room::text || '/' || photo::text || '.jpg';
$$;

create function miyori_cloud.assert_photo_couple(room uuid, actor uuid)
returns void language plpgsql stable set search_path = '' as $$
begin
  perform miyori_cloud.assert_member(room, actor);
  if (select count(*) from miyori_cloud.members
      where couple_id = room and left_at is null) <> 2 then
    raise exception 'Pair with your partner first' using errcode = '42501';
  end if;
end;
$$;

-- Available only for Storage policies. The path is compared after validating its
-- shape, so malformed object names produce a denial without a cast error.
create function miyori_cloud.photo_access(object_name text, uploading boolean)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := auth.uid();
begin
  if actor is null or public.miyori_v3_session_needs_factor() or object_name is null
     or object_name !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.jpg$' then
    return false;
  end if;
  return exists (
    select 1 from miyori_cloud.photos p
    join miyori_cloud.couples c on c.id = p.couple_id and c.closed_at is null
    join miyori_cloud.members m on m.couple_id = c.id and m.account_id = actor and m.left_at is null
    where p.id = substring(object_name from 38 for 36)::uuid
      and miyori_cloud.photo_path(c.id,p.id) = object_name
      and case when uploading then p.account_id = actor and p.status = 'reserved' and p.expires_at > statement_timestamp()
               else p.status = 'ready' end
  );
end;
$$;

create policy miyori_photo_reserved_upload on storage.objects for insert to authenticated
with check (bucket_id = 'miyori-shared-photos'
  and storage.allow_any_operation(array['object.upload'])
  and miyori_cloud.photo_access(name, true));
create policy miyori_photo_verified_read on storage.objects for select to authenticated
using (
  bucket_id = 'miyori-shared-photos'
  and storage.allow_any_operation(array['object.get_authenticated', 'object.get_authenticated_info'])
  and miyori_cloud.photo_access(name, false)
);

create function public.miyori_v3_photo_prepare(room uuid, operation uuid, digest text, description text)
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
    if result.account_id is distinct from actor or result.sha256 <> digest or result.caption <> description then
      raise exception 'Photo operation already used' using errcode = '23505';
    end if;
    if result.status = 'reserved' and result.expires_at <= clock_timestamp() then
      return jsonb_build_object('status','expired');
    end if;
    return jsonb_build_object('status',result.status,'id',result.id,'path',miyori_cloud.photo_path(room,result.id));
  end if;

  select * into result from miyori_cloud.photos where couple_id = room and sha256 = digest
    and status in ('reserved','ready');
  if found then
    if result.status = 'reserved' then
      return jsonb_build_object('status','busy');
    end if;
    return jsonb_build_object('status','ready','id',result.id);
  end if;

  select byte_limit into strict capacity from miyori_cloud.storage_limits where plan = 'free';
  select coalesce(sum(size_bytes), 0) into used from miyori_cloud.photos
    where couple_id = room and status != 'purged';
  if used + 6000000 > capacity then
    return jsonb_build_object('status','quota');
  end if;

  insert into miyori_cloud.photos(couple_id,account_id,request_id,sha256,caption)
    values(room,actor,operation,digest,description) returning * into result;
  return jsonb_build_object('status','reserved','id',result.id,'path',miyori_cloud.photo_path(room,result.id));
end;
$$;

create function public.miyori_v3_photo_verification_claim(room uuid, photo uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); result miyori_cloud.photos;
begin
  perform miyori_cloud.assert_photo_couple(room,actor);
  select * into result from miyori_cloud.photos where id = photo and couple_id = room and account_id = actor;
  if not found or result.status not in ('reserved','ready') then
    raise exception 'Photo is unavailable' using errcode = '42501';
  end if;
  if result.status = 'reserved' and result.expires_at <= clock_timestamp() then
    return jsonb_build_object('status','expired');
  end if;
  return jsonb_build_object('status',result.status,'path',miyori_cloud.photo_path(room,photo),'sha256',result.sha256);
end;
$$;

create function public.miyori_v3_photo_publish(room uuid, photo uuid, actor uuid, verified_size integer)
returns boolean language plpgsql security definer set search_path = '' as $$
declare result miyori_cloud.photos;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_photo_couple(room,actor);
  select * into result from miyori_cloud.photos where id = photo and couple_id = room and account_id = actor for update;
  if not found then return false; end if;
  if result.status = 'ready' then return true; end if;
  if result.status <> 'reserved' or result.expires_at <= clock_timestamp()
     or verified_size is null or verified_size not between 32 and 6000000
     or not exists (
       select 1 from storage.objects
       where bucket_id = 'miyori-shared-photos' and name = miyori_cloud.photo_path(room,photo)
         and metadata->>'mimetype' = 'image/jpeg'
         and metadata->>'size' = verified_size::text
     ) then
    return false;
  end if;
  update miyori_cloud.photos set status = 'ready', size_bytes = verified_size, published_at = clock_timestamp()
    where id = photo;
  perform realtime.send('{}'::jsonb,'photos','miyori-v3:' || m.account_id::text,true)
    from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
  return true;
end;
$$;

create function public.miyori_v3_photo_list(room uuid, before_time timestamptz default null, before_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); capacity bigint; used bigint; result jsonb;
begin
  perform miyori_cloud.assert_photo_couple(room,actor);
  if (before_time is null) <> (before_id is null) then
    raise exception 'Incomplete photo page cursor' using errcode = '22023';
  end if;
  select byte_limit into strict capacity from miyori_cloud.storage_limits where plan = 'free';
  select coalesce(sum(size_bytes), 0) into used from miyori_cloud.photos
    where couple_id = room and status != 'purged';
  select coalesce(jsonb_agg(to_jsonb(x) order by x.published_at desc, x.id desc), '[]'::jsonb) into result
    from (
      select id, caption, published_at, size_bytes, (account_id = actor) as mine
      from miyori_cloud.photos
      where couple_id = room and status = 'ready'
        and (before_time is null or (published_at,id) < (before_time,before_id))
      order by published_at desc, id desc limit 25
    ) x;
  return jsonb_build_object('photos',result,'used',used,'limit',capacity);
end;
$$;

create function public.miyori_v3_photo_remove(room uuid, photo uuid default null, operation uuid default null)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_photo_couple(room,actor);
  if (photo is null) = (operation is null) then
    raise exception 'Specify exactly one photo identifier' using errcode = '22023';
  end if;
  -- Cancelling an outbox operation never removes an already published photo.
  update miyori_cloud.photos set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
    where couple_id = room and account_id = actor
      and ((photo is not null and id = photo and status = 'ready')
        or (operation is not null and request_id = operation and status = 'reserved'));
  if not found then return false; end if;
  perform realtime.send('{}'::jsonb,'photos','miyori-v3:' || m.account_id::text,true)
    from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
  return true;
end;
$$;

create function public.miyori_v3_photo_cleanup_batch()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  -- Quarantine expired reservations for five minutes before deleting. This
  -- gives an upload already closing on the Storage server time to settle.
  update miyori_cloud.photos set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
    where status = 'reserved' and expires_at <= clock_timestamp();
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'path', miyori_cloud.photo_path(couple_id,id))), '[]'::jsonb)
    into result from (
      select id,couple_id from miyori_cloud.photos where status = 'removed' and purge_after <= clock_timestamp()
      order by purge_after,id limit 32
    ) pending;
  return result;
end;
$$;

create function public.miyori_v3_photo_cleanup_ack(photo uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  update miyori_cloud.photos p set status = 'purged', size_bytes = 0
    where p.id = photo and p.status = 'removed'
      and not exists (select 1 from storage.objects o where o.bucket_id = 'miyori-shared-photos'
        and o.name = miyori_cloud.photo_path(p.couple_id,p.id));
  return found;
end;
$$;

revoke all on function miyori_cloud.photo_path(uuid,uuid), miyori_cloud.assert_photo_couple(uuid,uuid),
  miyori_cloud.photo_access(text,boolean) from public, anon, authenticated;
grant execute on function miyori_cloud.photo_access(text,boolean) to authenticated;
revoke all on function public.miyori_v3_photo_prepare(uuid,uuid,text,text),
  public.miyori_v3_photo_verification_claim(uuid,uuid), public.miyori_v3_photo_publish(uuid,uuid,uuid,integer),
  public.miyori_v3_photo_list(uuid,timestamptz,uuid), public.miyori_v3_photo_remove(uuid,uuid,uuid),
  public.miyori_v3_photo_cleanup_batch(), public.miyori_v3_photo_cleanup_ack(uuid) from public, anon, authenticated;
grant execute on function public.miyori_v3_photo_prepare(uuid,uuid,text,text),
  public.miyori_v3_photo_verification_claim(uuid,uuid), public.miyori_v3_photo_list(uuid,timestamptz,uuid),
  public.miyori_v3_photo_remove(uuid,uuid,uuid) to authenticated;
grant execute on function public.miyori_v3_photo_publish(uuid,uuid,uuid,integer),
  public.miyori_v3_photo_cleanup_batch(), public.miyori_v3_photo_cleanup_ack(uuid) to service_role;
