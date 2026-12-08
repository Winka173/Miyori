create table miyori_cloud.account_deletions (
  receipt_hash bytea primary key,
  account_id uuid unique,
  requested_at timestamptz not null default clock_timestamp(),
  next_attempt_at timestamptz not null default clock_timestamp() + interval '5 minutes',
  completed_at timestamptz
);
alter table miyori_cloud.account_deletions enable row level security;
revoke all on miyori_cloud.account_deletions from public,anon,authenticated;
create index miyori_account_deletion_work on miyori_cloud.account_deletions(next_attempt_at)
  where account_id is not null;
create index miyori_members_account_rooms on miyori_cloud.members(account_id,couple_id);

create or replace function public.miyori_v3_session_active() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from auth.sessions s
    where s.id = nullif(auth.jwt()->>'session_id','')::uuid
      and s.user_id = auth.uid()
      and (s.not_after is null or s.not_after > statement_timestamp())
  ) and not exists (
    select 1 from miyori_cloud.account_deletions d where d.account_id = auth.uid()
  );
$$;

create function public.miyori_v3_request_account_deletion(receipt uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid();
  proof bytea := extensions.digest(receipt::text,'sha256');
  room uuid;
begin
  if actor is null or receipt is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  -- Same lock as create/join/leave, with all room locks taken in stable order.
  perform pg_advisory_xact_lock(hashtextextended(actor::text,917721));
  if exists(select 1 from miyori_cloud.account_deletions
    where receipt_hash = proof and account_id = actor) then
    return 'queued';
  end if;
  perform miyori_cloud.account();
  if not exists(
    select 1 from auth.sessions s
    where s.id = (auth.jwt()->>'session_id')::uuid and s.user_id = actor
      and s.created_at >= statement_timestamp() - interval '10 minutes'
  ) or not exists(
    select 1 from jsonb_array_elements(coalesce(auth.jwt()->'amr','[]'::jsonb)) method
    where method->>'method' = 'otp'
      and (method->>'timestamp')::bigint >= extract(epoch from statement_timestamp() - interval '10 minutes')
  ) then
    raise exception 'Verify a new email code first' using errcode = '42501';
  end if;
  insert into miyori_cloud.account_deletions(receipt_hash,account_id) values(proof,actor);
  for room in
    select c.id from miyori_cloud.couples c join miyori_cloud.members m on m.couple_id = c.id
    where m.account_id = actor order by c.id for update of c
  loop
    update miyori_cloud.couples set closed_at = clock_timestamp() where id = room and closed_at is null;
    update miyori_cloud.members set left_at = clock_timestamp() where couple_id = room and left_at is null;
    update miyori_cloud.invites set cancelled_at = clock_timestamp()
      where couple_id = room and consumed_at is null and cancelled_at is null;
  end loop;
  delete from miyori_cloud.notification_devices where account_id = actor;
  delete from auth.sessions where user_id = actor;
  return 'queued';
end;
$$;

-- Anonymous status is available only to the holder of the random receipt. The
-- response carries no account, couple or content identifiers.
create function public.miyori_v3_account_deletion_status(receipt uuid) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select case when completed_at is null then 'queued' else 'completed' end
    from miyori_cloud.account_deletions where receipt_hash = extensions.digest(receipt::text,'sha256')
  ),'unknown');
$$;

create function public.miyori_v3_account_deletion_claim() returns uuid
language plpgsql security definer set search_path = '' as $$
declare actor uuid;
begin
  delete from miyori_cloud.account_deletions where completed_at < clock_timestamp() - interval '30 days';
  select d.account_id into actor from miyori_cloud.account_deletions d
    where d.account_id is not null and d.next_attempt_at <= clock_timestamp()
    order by d.next_attempt_at limit 1 for update skip locked;
  if actor is not null then
    update miyori_cloud.account_deletions set next_attempt_at = clock_timestamp() + interval '5 minutes'
      where account_id = actor;
  end if;
  return actor;
end;
$$;

create function miyori_cloud.account_deletion_objects(actor uuid) returns table(path text)
language sql stable set search_path = '' as $$
  select o.name from storage.objects o
  where o.bucket_id = 'miyori-shared-photos' and (
    o.owner_id = actor::text or exists (
      select 1 from miyori_cloud.members m
      where m.account_id = actor and m.couple_id::text = split_part(o.name,'/',1)
    )
  );
$$;

create function public.miyori_v3_account_deletion_objects(actor uuid) returns table(path text)
language sql stable security definer set search_path = '' as $$
  select o.path from miyori_cloud.account_deletion_objects(actor) o
  where exists(select 1 from miyori_cloud.account_deletions d
    where d.account_id = actor and d.requested_at <= statement_timestamp() - interval '5 minutes')
  order by o.path limit 100;
$$;

create function public.miyori_v3_account_deletion_clear(actor uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare room uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended(actor::text,917721));
  if not exists(select 1 from miyori_cloud.account_deletions
    where account_id = actor and requested_at <= clock_timestamp() - interval '5 minutes') then
    return false;
  end if;
  if exists(select 1 from miyori_cloud.account_deletion_objects(actor)) then
    return false;
  end if;
  for room in
    select c.id from miyori_cloud.couples c join miyori_cloud.members m on m.couple_id = c.id
    where m.account_id = actor order by c.id for update of c
  loop
    delete from miyori_cloud.operations where couple_id = room;
    delete from miyori_cloud.records where couple_id = room;
    update miyori_cloud.booth_sessions set print_id = null where couple_id = room and print_id is not null;
    delete from miyori_cloud.photos where couple_id = room;
    delete from miyori_cloud.booth_sessions where couple_id = room;
    delete from miyori_cloud.couples where id = room;
  end loop;
  return true;
end;
$$;

create function public.miyori_v3_account_deletion_finish(actor uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if exists(select 1 from auth.users where id = actor) then return false; end if;
  update miyori_cloud.account_deletions set account_id = null, completed_at = clock_timestamp()
    where account_id = actor;
  return found;
end;
$$;

revoke all on function miyori_cloud.account_deletion_objects(uuid) from public,anon,authenticated;
revoke all on function public.miyori_v3_request_account_deletion(uuid),
  public.miyori_v3_account_deletion_status(uuid) from public,anon,authenticated;
grant execute on function public.miyori_v3_request_account_deletion(uuid) to authenticated;
grant execute on function public.miyori_v3_account_deletion_status(uuid) to anon,authenticated;
revoke all on function public.miyori_v3_account_deletion_claim(),
  public.miyori_v3_account_deletion_objects(uuid), public.miyori_v3_account_deletion_clear(uuid),
  public.miyori_v3_account_deletion_finish(uuid) from public,anon,authenticated;
grant execute on function public.miyori_v3_account_deletion_claim(),
  public.miyori_v3_account_deletion_objects(uuid), public.miyori_v3_account_deletion_clear(uuid),
  public.miyori_v3_account_deletion_finish(uuid) to service_role;
