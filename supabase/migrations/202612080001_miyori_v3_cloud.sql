-- Client writes go through RPCs. Direct table access is denied, including from
-- authenticated accounts. The schema is intentionally absent from API config.
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
create schema miyori_cloud;
revoke all on schema miyori_cloud from public, anon, authenticated;

create table miyori_cloud.couples (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  closed_at timestamptz,
  revision_cursor bigint not null default 0 check (revision_cursor >= 0)
);

create table miyori_cloud.members (
  couple_id uuid not null references miyori_cloud.couples on delete cascade,
  account_id uuid not null references auth.users on delete restrict,
  slot smallint not null check (slot in (1, 2)),
  joined_at timestamptz not null default now(),
  left_at timestamptz,
  primary key (couple_id, account_id),
  unique (couple_id, slot)
);
create unique index miyori_members_one_active_per_account
  on miyori_cloud.members(account_id) where left_at is null;

create table miyori_cloud.invites (
  token_hash bytea primary key check (octet_length(token_hash) = 32),
  couple_id uuid not null references miyori_cloud.couples on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  cancelled_at timestamptz,
  check (expires_at > created_at)
);
create unique index miyori_invites_one_open
  on miyori_cloud.invites(couple_id) where consumed_at is null and cancelled_at is null;

create table miyori_cloud.invite_attempts (
  account_id uuid primary key references auth.users on delete cascade,
  window_started timestamptz not null default now(),
  attempts smallint not null check (attempts between 1 and 12)
);

-- Sensitive kinds and media have no plaintext write path in this schema.
create table miyori_cloud.records (
  couple_id uuid not null references miyori_cloud.couples on delete cascade,
  id uuid not null,
  kind text not null check (kind in ('event', 'goal', 'milestone')),
  account_id uuid not null,
  operation_id uuid not null,
  revision integer not null check (revision > 0),
  cursor bigint not null check (cursor > 0),
  updated_at timestamptz not null default now(),
  deleted boolean not null default false,
  payload jsonb not null check (jsonb_typeof(payload) = 'object' and octet_length(payload::text) <= 32768),
  primary key (couple_id, id),
  foreign key (couple_id, account_id) references miyori_cloud.members (couple_id, account_id),
  unique (couple_id, cursor)
);

create table miyori_cloud.operations (
  couple_id uuid not null,
  operation_id uuid not null,
  actor_id uuid not null,
  entity_id uuid not null,
  fingerprint bytea not null check (octet_length(fingerprint) = 32),
  revision integer not null check (revision > 0),
  applied_at timestamptz not null default now(),
  primary key (couple_id, operation_id),
  foreign key (couple_id, actor_id) references miyori_cloud.members(couple_id, account_id),
  foreign key (couple_id, entity_id) references miyori_cloud.records(couple_id, id) on delete cascade
);

alter table miyori_cloud.couples enable row level security;
alter table miyori_cloud.members enable row level security;
alter table miyori_cloud.invites enable row level security;
alter table miyori_cloud.invite_attempts enable row level security;
alter table miyori_cloud.records enable row level security;
alter table miyori_cloud.operations enable row level security;
revoke all on all tables in schema miyori_cloud from public, anon, authenticated;

create function miyori_cloud.account() returns uuid
language plpgsql stable set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  return uid;
end;
$$;

-- Qualifying membership again after the couple lock prevents an unpair from
-- racing a pull, accepted invite, or write.
create function miyori_cloud.assert_member(room uuid, actor uuid) returns void
language plpgsql stable set search_path = '' as $$
begin
  if not exists (
    select 1 from miyori_cloud.members m join miyori_cloud.couples c on c.id = m.couple_id
    where m.couple_id = room and m.account_id = actor and m.left_at is null and c.closed_at is null
  ) then
    raise exception 'Couple access is unavailable' using errcode = '42501';
  end if;
end;
$$;

create function public.miyori_v3_membership() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'slot', m.slot,
    'paired', exists(select 1 from miyori_cloud.members p
      where p.couple_id = c.id and p.slot <> m.slot and p.left_at is null))
  from miyori_cloud.members m join miyori_cloud.couples c on c.id = m.couple_id
  where m.account_id = miyori_cloud.account() and m.left_at is null and c.closed_at is null;
$$;

create function public.miyori_v3_create_couple() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); room uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 917721));
  if public.miyori_v3_membership() is not null then
    return public.miyori_v3_membership();
  end if;
  insert into miyori_cloud.couples default values returning id into room;
  insert into miyori_cloud.members(couple_id, account_id, slot) values(room, actor, 1);
  return public.miyori_v3_membership();
end;
$$;

create function public.miyori_v3_create_invite(room uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
  secret text := encode(extensions.gen_random_bytes(16), 'hex');
  expiry timestamptz := statement_timestamp() + interval '30 minutes';
begin
  perform miyori_cloud.assert_member(room, actor);
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_member(room, actor);
  if (select count(*) from miyori_cloud.members where couple_id = room and left_at is null) <> 1 then
    raise exception 'The couple already has two members' using errcode = '23505';
  end if;
  if exists (select 1 from miyori_cloud.invites where couple_id = room and created_at > statement_timestamp() - interval '3 seconds') then
    raise exception 'Wait before creating another invite' using errcode = '54000';
  end if;
  update miyori_cloud.invites set cancelled_at = statement_timestamp()
    where couple_id = room and consumed_at is null and cancelled_at is null;
  insert into miyori_cloud.invites(token_hash, couple_id, expires_at)
    values (extensions.digest(secret, 'sha256'), room, expiry);
  return jsonb_build_object('code', secret, 'expiresAt', expiry);
end;
$$;

create function public.miyori_v3_cancel_invite(room uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform miyori_cloud.assert_member(room, actor);
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_member(room, actor);
  update miyori_cloud.invites set cancelled_at = statement_timestamp()
    where couple_id = room and consumed_at is null and cancelled_at is null;
end;
$$;

create function public.miyori_v3_join_couple(code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); room uuid; attempts_count integer;
  fingerprint bytea;
begin
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 917721));
  if public.miyori_v3_membership() is not null then
    return jsonb_build_object('status', 'already_member');
  end if;
  insert into miyori_cloud.invite_attempts as a(account_id, attempts)
    values(actor, 1)
    on conflict (account_id) do update set
      attempts = case when a.window_started <= statement_timestamp() - interval '15 minutes'
        then 1 else least(a.attempts + 1, 12) end,
      window_started = case when a.window_started <= statement_timestamp() - interval '15 minutes'
        then statement_timestamp() else a.window_started end
    returning attempts into attempts_count;
  if attempts_count >= 12 then return jsonb_build_object('status', 'rate_limited'); end if;
  if code is null or length(code) <> 32 or code !~ '^[0-9a-fA-F]{32}$' then
    return jsonb_build_object('status', 'invalid');
  end if;
  fingerprint := extensions.digest(lower(code), 'sha256');
  select i.couple_id into room from miyori_cloud.invites i where i.token_hash = fingerprint;
  if room is null then return jsonb_build_object('status', 'invalid'); end if;
  perform 1 from miyori_cloud.couples where id = room and closed_at is null for update;
  if not found or (select count(*) from miyori_cloud.members where couple_id = room and left_at is null) <> 1 then
    return jsonb_build_object('status', 'invalid');
  end if;
  update miyori_cloud.invites set consumed_at = statement_timestamp()
    where token_hash = fingerprint and consumed_at is null and cancelled_at is null and expires_at > statement_timestamp();
  if not found then return jsonb_build_object('status', 'invalid'); end if;
  insert into miyori_cloud.members(couple_id, account_id, slot) values(room, actor, 2);
  return jsonb_build_object('status', 'paired', 'membership', public.miyori_v3_membership());
end;
$$;

create function public.miyori_v3_leave_couple(room uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 917721));
  perform miyori_cloud.assert_member(room, actor);
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_member(room, actor);
  update miyori_cloud.couples set closed_at = statement_timestamp() where id = room;
  update miyori_cloud.members set left_at = statement_timestamp() where couple_id = room and left_at is null;
  update miyori_cloud.invites set cancelled_at = statement_timestamp()
    where couple_id = room and consumed_at is null and cancelled_at is null;
end;
$$;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare key text; value jsonb; keys text[]; day text; patch jsonb; field text; scalar jsonb;
begin
  if payload is null or jsonb_typeof(payload) <> 'object' or octet_length(payload::text) > 32768 then return false; end if;
  keys := array['title','body','date','category','location','reminder'];
  keys := keys || case kind
    when 'event' then array['notes','time','timeMode','timezone','endDate','endTime','endDays','repeat',
      'color','participants','reminderTime','exceptions']
    when 'goal' then array['budget','customCategory','priority','checklist','checked','done','status',
      'completed','completionNote','statusBy']
    when 'milestone' then array['celebrated']
    else array[]::text[] end;
  if kind not in ('event','goal','milestone') or jsonb_typeof(payload->'title') is distinct from 'string'
    or length(trim(payload->>'title')) not between 1 and 170 then return false; end if;
  if kind in ('event','milestone') and not (payload ? 'date') then return false; end if;
  for key, value in select * from jsonb_each(payload) loop
    if not (key = any(keys)) then return false; end if;
    case
      when key in ('date','endDate','reminder','completed') then
        if jsonb_typeof(value) <> 'string' then return false; end if;
        if value #>> '{}' <> '' then
          if (value #>> '{}') !~ '^\d{4}-\d{2}-\d{2}$' then return false; end if;
          perform (value #>> '{}')::date;
        elsif key = 'date' and kind <> 'goal' then return false;
        end if;
      when key in ('done','celebrated') then if jsonb_typeof(value) <> 'boolean' then return false; end if;
      when key = 'endDays' then
        if jsonb_typeof(value) not in ('number','string') or (value #>> '{}') !~ '^\d{1,6}$'
          or (value #>> '{}')::integer > 109865 then return false; end if;
      when key = 'checked' then
        if jsonb_typeof(value) <> 'array' or jsonb_array_length(value) > 200
          or exists(select 1 from jsonb_array_elements(value) i where jsonb_typeof(i) not in ('number','string')) then return false; end if;
      when key = 'exceptions' then
        if jsonb_typeof(value) <> 'object' or (select count(*) from jsonb_object_keys(value)) > 120 then return false; end if;
        for day, patch in select * from jsonb_each(value) loop
          if day !~ '^\d{4}-\d{2}-\d{2}$' or jsonb_typeof(patch) <> 'object' then return false; end if;
          perform day::date;
          for field, scalar in select * from jsonb_each(patch) loop
            if field = 'cancelled' then
              if jsonb_typeof(scalar) <> 'boolean' then return false; end if;
            elsif field = 'endDays' then
              if jsonb_typeof(scalar) not in ('number','string') or (scalar #>> '{}') !~ '^\d{1,6}$'
                or (scalar #>> '{}')::integer > 109865 then return false; end if;
            elsif field = 'date' then
              if jsonb_typeof(scalar) <> 'string' or (scalar #>> '{}') !~ '^\d{4}-\d{2}-\d{2}$' then return false; end if;
              perform (scalar #>> '{}')::date;
            elsif field not in ('title','time','endTime','timezone','location','body','notes')
              or jsonb_typeof(scalar) <> 'string' or length(scalar #>> '{}') > 12000 then return false;
            end if;
          end loop;
        end loop;
      else
        if jsonb_typeof(value) <> 'string' or length(value #>> '{}') > 12000 then return false; end if;
    end case;
  end loop;
  return true;
exception when datetime_field_overflow or invalid_datetime_format or invalid_parameter_value then
  return false;
end;
$$;

create function public.miyori_v3_push_plan(room uuid, entity uuid, op uuid, base integer,
  kind text, values_json jsonb, removed boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); old miyori_cloud.records;
  prior miyori_cloud.operations; result miyori_cloud.records; digest bytea; next_cursor bigint;
begin
  perform miyori_cloud.assert_member(room, actor);
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_member(room, actor);
  if entity is null or op is null or base is null or base < 0 or removed is null or kind is null
    or not miyori_cloud.valid_plan(values_json, kind) then
    raise exception 'Invalid plan payload' using errcode = '22023';
  end if;
  digest := extensions.digest(jsonb_build_array(entity, base, kind, values_json, removed)::text, 'sha256');
  select * into prior from miyori_cloud.operations where couple_id = room and operation_id = op;
  if found then
    if prior.actor_id <> actor or prior.fingerprint <> digest then
      raise exception 'Operation ID already used' using errcode = '23505';
    end if;
    return jsonb_build_object('status', 'duplicate', 'revision', prior.revision);
  end if;
  select * into old from miyori_cloud.records where couple_id = room and id = entity;
  if coalesce(old.revision, 0) <> base or old.kind <> kind or old.deleted = true then
    return jsonb_build_object('status', 'conflict', 'record', to_jsonb(old));
  end if;
  if old.revision is null and removed then raise exception 'Nothing to delete' using errcode = '22023'; end if;
  if old.revision is null and (select count(*) from miyori_cloud.records where couple_id = room) >= 10000 then
    raise exception 'Couple plan allowance reached' using errcode = '54000';
  end if;
  update miyori_cloud.couples set revision_cursor = revision_cursor + 1 where id = room
    returning revision_cursor into next_cursor;
  insert into miyori_cloud.records(couple_id,id,kind,account_id,operation_id,revision,cursor,updated_at,deleted,payload)
    values(room,entity,kind,coalesce(old.account_id,actor),op,base+1,next_cursor,clock_timestamp(),removed,
      case when removed then jsonb_build_object('title',old.payload->'title','date',old.payload->'date') -
        case when old.payload ? 'date' then array[]::text[] else array['date'] end else values_json end)
    on conflict (couple_id, id) do update set
      operation_id = excluded.operation_id, revision = excluded.revision, cursor = excluded.cursor,
      updated_at = excluded.updated_at, deleted = excluded.deleted, payload = excluded.payload
    returning * into result;
  insert into miyori_cloud.operations(couple_id,operation_id,actor_id,entity_id,fingerprint,revision)
    values(room,op,actor,entity,digest,result.revision);
  return jsonb_build_object('status','applied','revision',result.revision,'record',to_jsonb(result));
end;
$$;

create function public.miyori_v3_pull_plans(room uuid, after_cursor bigint, page_limit integer default 50)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); head bigint; rows jsonb; last_cursor bigint;
begin
  if after_cursor is null or after_cursor < 0 or page_limit is null or page_limit not between 1 and 100 then
    raise exception 'Invalid page cursor' using errcode = '22023';
  end if;
  perform miyori_cloud.assert_member(room, actor);
  select revision_cursor into head from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_member(room, actor);
  if after_cursor > head then raise exception 'Cursor exceeds server state' using errcode = '22023'; end if;
  select coalesce(jsonb_agg(to_jsonb(r) order by r.cursor), '[]'::jsonb), coalesce(max(r.cursor), after_cursor)
    into rows, last_cursor from (
      select * from miyori_cloud.records where couple_id = room and cursor > after_cursor
      order by cursor limit page_limit
    ) r;
  return jsonb_build_object('records',rows,'cursor',last_cursor,'hasMore',last_cursor < head);
end;
$$;

revoke all on all functions in schema miyori_cloud from public, anon, authenticated;
revoke all on function public.miyori_v3_membership(), public.miyori_v3_create_couple(),
  public.miyori_v3_create_invite(uuid), public.miyori_v3_cancel_invite(uuid),
  public.miyori_v3_join_couple(text), public.miyori_v3_leave_couple(uuid),
  public.miyori_v3_push_plan(uuid,uuid,uuid,integer,text,jsonb,boolean),
  public.miyori_v3_pull_plans(uuid,bigint,integer) from public, anon, authenticated;

grant execute on function public.miyori_v3_membership(), public.miyori_v3_create_couple(),
  public.miyori_v3_create_invite(uuid), public.miyori_v3_cancel_invite(uuid),
  public.miyori_v3_join_couple(text), public.miyori_v3_leave_couple(uuid),
  public.miyori_v3_push_plan(uuid,uuid,uuid,integer,text,jsonb,boolean),
  public.miyori_v3_pull_plans(uuid,bigint,integer) to authenticated;
