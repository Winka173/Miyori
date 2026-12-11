-- Record kind registry.
--
-- Earlier migrations rebuilt records_kind_check and renamed valid_plan for every
-- new shared kind. That chain only works when migrations are written one after
-- another. From here on a new kind registers itself instead:
--
--   create function miyori_cloud.valid_<kind>(payload jsonb) returns boolean ...;
--   insert into miyori_cloud.record_kinds(kind, validator)
--     values ('<kind>', 'miyori_cloud.valid_<kind>(jsonb)');
--
-- The validator must be a stable function of the payload alone that returns
-- true only for an acceptable object. Kinds registered with a null validator
-- keep using the legacy chain (valid_plan_legacy), which covers every kind
-- added before this migration. Unknown kinds are rejected by the foreign key
-- and by valid_plan.

create table miyori_cloud.record_kinds (
  kind text primary key check (kind ~ '^[a-z][a-z0-9_]{0,39}$'),
  validator regprocedure
);
alter table miyori_cloud.record_kinds enable row level security;
revoke all on miyori_cloud.record_kinds from public, anon, authenticated;

insert into miyori_cloud.record_kinds(kind)
select unnest(array['event','goal','milestone','counter','wishlist','notes','playlist','expense',
  'first_moment','coupon','partner_care','passport','virtual_gift','date_idea','date_jar']);

alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_registered
  foreign key (kind) references miyori_cloud.record_kinds(kind);

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_plan_legacy;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare checker regprocedure; ok boolean;
begin
  select k.validator into checker from miyori_cloud.record_kinds k where k.kind = valid_plan.kind;
  if not found then
    return false;
  end if;
  if checker is null then
    return miyori_cloud.valid_plan_legacy(payload, kind);
  end if;
  if jsonb_typeof(payload) is distinct from 'object' then
    return false;
  end if;
  execute format('select %s($1)', checker::regproc) into ok using payload;
  return coalesce(ok, false);
end;
$$;

revoke all on function miyori_cloud.valid_plan(jsonb,text), miyori_cloud.valid_plan_legacy(jsonb,text)
  from public, anon, authenticated;

-- Shared interfaces for later migrations.
--
-- couple_storage_plan(room): the storage plan a couple is entitled to. This
-- version always answers 'free'; the billing migration replaces it (same
-- signature) once verified entitlements exist. Storage code must call
-- couple_storage_limit(room) instead of reading storage_limits directly.
create function miyori_cloud.couple_storage_plan(room uuid) returns text
language sql stable set search_path = '' as $$ select 'free'::text $$;

create function miyori_cloud.couple_storage_limit(room uuid) returns bigint
language sql stable set search_path = '' as $$
  select byte_limit from miyori_cloud.storage_limits
  where plan = miyori_cloud.couple_storage_plan(room)
$$;

-- Bytes a couple stores. Media migrations extend this with
-- `create or replace` by adding their own table to the sum.
create function miyori_cloud.couple_storage_used(room uuid) returns bigint
language sql stable set search_path = '' as $$
  select coalesce(sum(size_bytes), 0)::bigint from miyori_cloud.photos
  where couple_id = room and status != 'purged'
$$;

-- Generic server job queue. Features enqueue work with schedule_job; the
-- notification/scheduler migration owns claiming, dispatch, retry and the
-- Cron script. `dedupe` makes enqueueing idempotent per couple; a re-enqueue
-- with the same key moves due_at and replaces payload while the job is
-- still pending. Payloads must not hold user content, only identifiers.
create table miyori_cloud.scheduled_jobs (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid references miyori_cloud.couples(id) on delete cascade,
  account_id uuid references auth.users(id) on delete cascade,
  kind text not null check (kind ~ '^[a-z][a-z0-9_]{0,39}$'),
  dedupe text not null check (char_length(dedupe) between 1 and 200),
  due_at timestamptz not null,
  time_zone text,
  payload jsonb not null default '{}'::jsonb check (jsonb_typeof(payload) = 'object'),
  status text not null default 'pending'
    check (status in ('pending','running','done','cancelled','failed')),
  attempts int not null default 0,
  lease_until timestamptz,
  last_error text check (char_length(last_error) <= 300),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique nulls not distinct (couple_id, kind, dedupe)
);
create index scheduled_jobs_due on miyori_cloud.scheduled_jobs(due_at) where status = 'pending';
alter table miyori_cloud.scheduled_jobs enable row level security;
revoke all on miyori_cloud.scheduled_jobs from public, anon, authenticated;

create function miyori_cloud.schedule_job(room uuid, account uuid, job_kind text, key text,
  due timestamptz, zone text default null, details jsonb default '{}'::jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare result uuid;
begin
  insert into miyori_cloud.scheduled_jobs(couple_id, account_id, kind, dedupe, due_at, time_zone, payload)
    values (room, account, job_kind, key, due, zone, coalesce(details, '{}'::jsonb))
  on conflict (couple_id, kind, dedupe) do update
    set due_at = excluded.due_at, time_zone = excluded.time_zone, payload = excluded.payload,
      account_id = excluded.account_id, updated_at = now()
    where miyori_cloud.scheduled_jobs.status = 'pending'
  returning id into result;
  return result;
end;
$$;

create function miyori_cloud.cancel_job(room uuid, job_kind text, key text) returns void
language sql security definer set search_path = '' as $$
  update miyori_cloud.scheduled_jobs set status = 'cancelled', updated_at = now()
  where couple_id = room and kind = job_kind and dedupe = key and status = 'pending'
$$;

revoke all on function miyori_cloud.couple_storage_plan(uuid), miyori_cloud.couple_storage_limit(uuid),
  miyori_cloud.couple_storage_used(uuid),
  miyori_cloud.schedule_job(uuid,uuid,text,text,timestamptz,text,jsonb),
  miyori_cloud.cancel_job(uuid,text,text) from public, anon, authenticated;
