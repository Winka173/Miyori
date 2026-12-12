-- C9: verify new approvals, give each member their own reservations and
-- allowance, and enforce IDs before the write can hit a unique index.

-- Existing approvals stay readable at their original IDs. They count toward
-- their author's lifetime limit and cannot reserve a new approval ID.
alter table miyori_cloud.records add column sky_created_at timestamptz;
drop index miyori_cloud.miyori_one_sky_moment;
create unique index miyori_one_sky_moment_author
  on miyori_cloud.records (couple_id, account_id, (payload->>'source'))
  where kind = 'sky_moment' and sky_created_at is not null;
create index miyori_sky_member_allowance
  on miyori_cloud.records (couple_id, account_id, kind, sky_created_at)
  where kind in ('sky_moment','sky_star');

create function miyori_cloud.sky_record_id(room uuid, actor uuid, kind text, payload jsonb)
returns uuid language sql immutable set search_path = '' as $$
  select miyori_cloud.uuid5('miyori:cloud:' || room::text || ':' || kind || ':' ||
    case kind
      when 'sky_moment' then actor::text || ':' || (payload->>'source')
      when 'sky_star' then payload->>'key'
      when 'galaxy' then ''
    end)
$$;

-- Plans and memories in this couple are visible to both active members.
-- Sealed capsules must be released and readable by the author of the claim.
-- A memory or goal growth mark uses the device's approval history for its
-- day, so only milestone and anniversary dates can be checked exactly here.
create function miyori_cloud.sky_moment_source(room uuid, actor uuid, moment jsonb)
returns boolean language plpgsql stable set search_path = '' as $$
declare
  source text := moment->>'source';
  source_kind text := moment->>'kind';
  moment_day date := (moment->>'day')::date;
  start_day date;
  anniversary_year integer;
begin
  if moment_day > (statement_timestamp() at time zone 'Pacific/Kiritimati')::date then
    return false;
  end if;
  if source_kind = 'anniversary' then
    select (r.payload->>'date')::date into start_day
    from miyori_cloud.records r
    where r.couple_id = room and r.id = room and r.kind = 'counter' and not r.deleted;
    anniversary_year := extract(year from moment_day);
    return source = 'anniversary/' || anniversary_year::text
      and anniversary_year > extract(year from start_day)
      and moment_day = (start_day + make_interval(years =>
        anniversary_year - extract(year from start_day)::integer))::date;
  end if;
  if source_kind = 'capsule' then
    return exists (
      select 1
      from miyori_cloud.sealed_records r
      cross join lateral miyori_cloud.sealed_gate(r.couple_id, r.id) gate
      where r.couple_id = room and r.id = source::uuid
        and r.kind = 'capsule' and not r.deleted and gate.released
        and (r.account_id = actor or exists (
          select 1 from miyori_cloud.sealed_envelopes e
          join miyori_cloud.e2ee_devices d on d.id = e.device_id
          where e.couple_id = r.couple_id and e.record_id = r.id and e.revision = r.revision
            and d.account_id = actor and d.status = 'active'
        ))
    );
  end if;
  return exists (
    select 1 from miyori_cloud.records r
    where r.couple_id = room and r.id = source::uuid and r.kind = source_kind and not r.deleted
      and case source_kind
        when 'memory' then true
        when 'milestone' then r.payload->>'date' = moment->>'day'
        when 'goal' then case
          when r.payload->>'status' = 'completed' then true
          when r.payload->>'status' in ('idea','planned','inProgress','paused','archived') then false
          else r.payload->'done' = 'true'::jsonb
        end
        else false
      end
  );
end;
$$;

-- This remains an AFTER trigger so an upsert that edits a star does not
-- consume an insert allowance. push_plan locks the couple around the check
-- and the write. Star edits keep the original author and creation timestamp.
create or replace function miyori_cloud.sky_history_kept() returns trigger
language plpgsql set search_path = '' as $$
declare
  total integer;
  recent integer;
  total_cap integer := case new.kind when 'sky_moment' then 750 else 250 end;
begin
  perform miyori_cloud.assert_paired(new.couple_id, miyori_cloud.account());
  if new.deleted
    or (tg_op = 'UPDATE' and (new.kind = 'sky_moment'
      or (new.kind = 'sky_star' and new.payload->>'key' is distinct from old.payload->>'key')))
    or new.id is distinct from miyori_cloud.sky_record_id(new.couple_id, new.account_id, new.kind, new.payload) then
    raise exception 'Shared sky history cannot be removed or rewritten' using errcode = '22023';
  end if;
  if tg_op = 'INSERT' and new.kind in ('sky_moment','sky_star') then
    if new.kind = 'sky_moment'
      and miyori_cloud.sky_moment_source(new.couple_id, new.account_id, new.payload) is not true then
      raise exception 'Shared sky source is unavailable' using errcode = '22023';
    end if;
    select count(*), count(*) filter (where r.sky_created_at > new.sky_created_at - interval '24 hours')
      into total, recent
      from miyori_cloud.records r
      where r.couple_id = new.couple_id and r.account_id = new.account_id and r.kind = new.kind;
    if total > total_cap or recent > 100 then
      raise exception 'Member sky allowance reached' using errcode = '54000';
    end if;
  end if;
  return new;
end;
$$;

-- Preserve normal revision conflicts, including two base-zero creates at
-- the same canonical ID. The second caller receives the existing record.
create or replace function public.miyori_v3_push_plan(room uuid, entity uuid, op uuid, base integer,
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
  if kind in ('sky_moment','sky_star','galaxy') then
    perform miyori_cloud.assert_paired(room, actor);
    if entity is distinct from miyori_cloud.sky_record_id(room, actor, kind, values_json) then
      raise exception 'Invalid shared sky record ID' using errcode = '22023';
    end if;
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
  insert into miyori_cloud.records(couple_id,id,kind,account_id,operation_id,revision,cursor,updated_at,deleted,payload,sky_created_at)
    values(room,entity,kind,coalesce(old.account_id,actor),op,base+1,next_cursor,clock_timestamp(),removed,
      case when removed then jsonb_build_object('title',old.payload->'title','date',old.payload->'date') -
        case when old.payload ? 'date' then array[]::text[] else array['date'] end else values_json end,
      case when kind in ('sky_moment','sky_star') then clock_timestamp() end)
    on conflict (couple_id, id) do update set
      operation_id = excluded.operation_id, revision = excluded.revision, cursor = excluded.cursor,
      updated_at = excluded.updated_at, deleted = excluded.deleted, payload = excluded.payload
    returning * into result;
  insert into miyori_cloud.operations(couple_id,operation_id,actor_id,entity_id,fingerprint,revision)
    values(room,op,actor,entity,digest,result.revision);
  return jsonb_build_object('status','applied','revision',result.revision,'record',to_jsonb(result));
end;
$$;

revoke all on function miyori_cloud.sky_record_id(uuid,uuid,text,jsonb),
  miyori_cloud.sky_moment_source(uuid,uuid,jsonb) from public, anon, authenticated;
