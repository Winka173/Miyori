-- Admin, operations and feature flags (V3 spec §16) and guest migration
-- reconciliation (§4, §15).
--
-- Admin access:
--   * miyori_cloud.admins lists admin accounts. Only the database owner can add
--     or remove rows (SQL editor or psql); no RPC can change it.
--   * Every admin RPC calls miyori_cloud.admin(), which requires an active
--     session, a row in admins and an aal2 JWT (a verified TOTP factor in this
--     session). 'viewer' admins read aggregates; 'operator' admins can also
--     retry or cancel jobs and toggle existing feature flags.
--   * Every admin RPC writes one row to the append-only admin_audit table in
--     the same transaction as its effect.
--   * Admin views are aggregate counts only. They never read record payloads,
--     captions, answers, letters, keys, tokens, emails or locations, and they
--     never return account or couple identifiers. There is no impersonation.

create table miyori_cloud.admins (
  account_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'viewer' check (role in ('viewer', 'operator')),
  granted_at timestamptz not null default now(),
  note text not null default '' check (char_length(note) <= 120)
);
alter table miyori_cloud.admins enable row level security;
revoke all on miyori_cloud.admins from public, anon, authenticated;

-- The actor column has no foreign key so audit rows outlive a deleted account.
-- details holds only counts, identifiers of jobs/flags and before/after states.
create table miyori_cloud.admin_audit (
  id bigint generated always as identity primary key,
  at timestamptz not null default clock_timestamp(),
  actor uuid not null,
  action text not null check (action ~ '^[a-z][a-z_]{0,39}$'),
  target text check (char_length(target) <= 80),
  details jsonb not null default '{}'::jsonb
    check (jsonb_typeof(details) = 'object' and octet_length(details::text) <= 2000)
);
create index miyori_admin_audit_at on miyori_cloud.admin_audit(at);
alter table miyori_cloud.admin_audit enable row level security;
revoke all on miyori_cloud.admin_audit from public, anon, authenticated;

-- Append-only: rows are never updated. Deletion is allowed only after the
-- documented retention period (400 days), for the owner's pruning job.
create function miyori_cloud.admin_audit_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' and old.at < clock_timestamp() - interval '400 days' then
    return old;
  end if;
  raise exception 'The admin audit log is append-only' using errcode = '42501';
end;
$$;
create trigger miyori_admin_audit_append_only before update or delete on miyori_cloud.admin_audit
  for each row execute function miyori_cloud.admin_audit_guard();

create function miyori_cloud.admin_audit_no_truncate() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'The admin audit log is append-only' using errcode = '42501';
end;
$$;
create trigger miyori_admin_audit_no_truncate before truncate on miyori_cloud.admin_audit
  for each statement execute function miyori_cloud.admin_audit_no_truncate();

-- Server-controlled feature flags. Defaults are off. Only the database owner
-- creates flags and decides whether a flag is visible to apps; operators can
-- only switch existing flags on or off. Flags never gate authorization, RLS,
-- quotas or encryption: every RPC enforces those regardless of flags.
create table miyori_cloud.feature_flags (
  key text primary key check (key ~ '^[a-z][a-z0-9_]{0,47}$'),
  enabled boolean not null default false,
  client_visible boolean not null default false,
  description text not null default '' check (char_length(description) <= 200),
  updated_at timestamptz not null default now()
);
alter table miyori_cloud.feature_flags enable row level security;
revoke all on miyori_cloud.feature_flags from public, anon, authenticated;
insert into miyori_cloud.feature_flags(key, enabled, client_visible, description) values
  ('guest_migration', true, true, 'Offer the guest to cloud migration wizard after pairing.'),
  ('cloud_restore', true, true, 'Offer Restore from our space on a newly signed-in device.'),
  ('maintenance_notice', false, true, 'Show a generic maintenance notice in Our cloud space.');

-- Grants, role changes and removals by the owner are audited too.
create function miyori_cloud.admins_audit() returns trigger
language plpgsql set search_path = '' as $$
begin
  insert into miyori_cloud.admin_audit(actor, action, target, details)
  values (coalesce(auth.uid(), '00000000-0000-0000-0000-000000000000'::uuid),
    case tg_op when 'INSERT' then 'grant_admin' when 'DELETE' then 'revoke_admin' else 'change_admin' end,
    'admin', jsonb_build_object('role', case when tg_op = 'DELETE' then old.role else new.role end));
  return null;
end;
$$;
create trigger miyori_admins_audited after insert or update or delete on miyori_cloud.admins
  for each row execute function miyori_cloud.admins_audit();

create function miyori_cloud.admin(needs text default 'viewer') returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := auth.uid(); granted text;
begin
  -- aal2 alone is not enough: the authenticator must have been verified in
  -- the last 12 hours, so a long-lived app session cannot act as an admin.
  if uid is null or coalesce(auth.jwt()->>'aal', '') <> 'aal2' or not public.miyori_v3_session_active()
    or not exists (
      select 1 from jsonb_array_elements(coalesce(auth.jwt()->'amr', '[]'::jsonb)) method
      where method->>'method' = 'totp'
        and (method->>'timestamp')::bigint >= extract(epoch from statement_timestamp() - interval '12 hours'))
  then
    raise exception 'Admin access denied' using errcode = '42501';
  end if;
  select role into granted from miyori_cloud.admins a where a.account_id = uid
    -- The owner grants admin only after checking the account's authenticator.
    -- A factor enrolled after the grant (for example by someone holding only
    -- the email login) voids admin access until the owner re-grants.
    and exists (select 1 from auth.mfa_factors f where f.user_id = uid and f.status = 'verified')
    and not exists (select 1 from auth.mfa_factors f where f.user_id = uid and f.status = 'verified'
      and f.created_at > a.granted_at);
  if granted is null or (needs = 'operator' and granted <> 'operator') then
    raise exception 'Admin access denied' using errcode = '42501';
  end if;
  return uid;
end;
$$;

create function miyori_cloud.admin_caller() returns uuid
language sql stable set search_path = '' as $$ select auth.uid() $$;

create function miyori_cloud.admin_log(actor uuid, act text, subject text default null,
  info jsonb default '{}'::jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into miyori_cloud.admin_audit(actor, action, target, details)
  values (actor, act, left(subject, 80), coalesce(info, '{}'::jsonb));
$$;

create function public.miyori_v3_admin_whoami() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.admin(); granted text;
begin
  select role into granted from miyori_cloud.admins where account_id = actor;
  perform miyori_cloud.admin_log(actor, 'sign_in');
  return jsonb_build_object('role', granted, 'aal', 'aal2');
end;
$$;

-- Aggregate operational overview. Only counts, byte totals and lags.
create function public.miyori_v3_admin_overview() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.admin();
  accounts jsonb; couples jsonb; activity jsonb; premium jsonb; storage jsonb;
  records jsonb; jobs jsonb; push jsonb; provider jsonb := null; deletions jsonb; sync jsonb;
  billing jsonb := null; media jsonb := null; scheduler jsonb := null; optional jsonb := '{}'::jsonb;
  near_ratio numeric := 0.8;
begin
  -- The overview scans every couple; one request per admin every 15 seconds.
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 310031));
  if exists (select 1 from miyori_cloud.admin_audit a where a.actor = miyori_cloud.admin_caller()
      and a.action = 'view_overview' and a.at > clock_timestamp() - interval '15 seconds') then
    raise exception 'Wait a moment before refreshing' using errcode = '54000';
  end if;
  perform miyori_cloud.admin_log(actor, 'view_overview');

  select jsonb_build_object('total', count(*)) into accounts from auth.users;

  select jsonb_build_object(
    'paired', count(*) filter (where c.closed_at is null and m.active = 2),
    'waiting_for_partner', count(*) filter (where c.closed_at is null and m.active = 1),
    'closed', count(*) filter (where c.closed_at is not null))
  into couples
  from miyori_cloud.couples c
  left join lateral (
    select count(*) as active from miyori_cloud.members
    where couple_id = c.id and left_at is null
  ) m on true;

  select jsonb_build_object(
    'active_7d', count(distinct user_id) filter (where coalesce(updated_at, created_at) > now() - interval '7 days'),
    'active_30d', count(distinct user_id) filter (where coalesce(updated_at, created_at) > now() - interval '30 days'),
    'sessions_open', count(*) filter (where not_after is null or not_after > now()))
  into activity from auth.sessions;

  -- Verified premium: the billing migration replaces couple_storage_plan so it
  -- answers from verified entitlements only. Before billing it answers 'free'.
  with plans as (
    select miyori_cloud.couple_storage_plan(c.id) as plan
    from miyori_cloud.couples c where c.closed_at is null
  )
  select jsonb_build_object(
    'monthly', count(*) filter (where plan = 'monthly'),
    'lifetime', count(*) filter (where plan = 'lifetime'),
    'free', count(*) filter (where plan = 'free'))
  into premium from plans;

  -- Verified store purchases (billing migration 0027), when present: counts by
  -- plan, state and environment, plus failed store notifications.
  if to_regclass('miyori_cloud.store_purchases') is not null then
    begin
      execute $q$
        select jsonb_build_object(
          'granting_accounts', (select count(distinct account_id) from miyori_cloud.store_purchases p
            where p.environment = 'production' and miyori_cloud.purchase_grants(p)),
          'granting_sandbox', (select count(distinct account_id) from miyori_cloud.store_purchases p
            where p.environment = 'sandbox' and miyori_cloud.purchase_grants(p)),
          'by_plan_state', coalesce((select jsonb_object_agg(plan || ':' || state, n) from (
            select plan, state, count(*) as n from miyori_cloud.store_purchases
            where environment = 'production' group by plan, state) s), '{}'::jsonb),
          'store_notifications_failed_7d', (select count(*) from miyori_cloud.store_notifications
            where status = 'failed' and received_at > now() - interval '7 days'),
          'store_notifications_stuck', (select count(*) from miyori_cloud.store_notifications
            where status = 'processing' and started_at < now() - interval '15 minutes'))
      $q$ into billing;
    exception when others then
      billing := jsonb_build_object('error', 'unavailable');
    end;
    premium := premium || jsonb_build_object('store', billing);
  end if;

  with usage as (
    select miyori_cloud.couple_storage_used(c.id) as used,
      miyori_cloud.couple_storage_limit(c.id) as cap
    from miyori_cloud.couples c where c.closed_at is null
  )
  select jsonb_build_object(
    'bytes_used', coalesce(sum(used), 0),
    'couples_near_limit', count(*) filter (where cap > 0 and used >= cap * near_ratio and used < cap),
    'couples_at_limit', count(*) filter (where cap is not null and used >= cap),
    'photos_ready', (select count(*) from miyori_cloud.photos where status = 'ready'),
    'photo_bytes_ready', (select coalesce(sum(size_bytes), 0) from miyori_cloud.photos where status = 'ready'),
    'photo_bytes_pending_purge',
      (select coalesce(sum(size_bytes), 0) from miyori_cloud.photos where status = 'removed'))
  into storage from usage;

  -- Media assets (migration 0029) and sealed E2EE files (0028), when present.
  -- Sizes and counts only; sealed files are ciphertext the server cannot read.
  if to_regclass('miyori_cloud.media_assets') is not null then
    begin
      execute $q$
        select jsonb_build_object(
          'ready', count(*) filter (where status = 'ready'),
          'bytes_ready', coalesce(sum(size_bytes + thumb_bytes) filter (where status = 'ready'), 0),
          'by_kind', coalesce((select jsonb_object_agg(media_kind, n) from (
            select media_kind, count(*) as n from miyori_cloud.media_assets
            where status = 'ready' group by media_kind) k), '{}'::jsonb),
          'expired_reservations', count(*) filter (where status = 'reserved' and expires_at < now()))
        from miyori_cloud.media_assets
      $q$ into media;
    exception when others then
      media := jsonb_build_object('error', 'unavailable');
    end;
    storage := storage || jsonb_build_object('media', media);
  end if;
  if to_regclass('miyori_cloud.sealed_files') is not null then
    begin
      execute $q$
        select jsonb_build_object(
          'ready', count(*) filter (where status = 'ready'),
          'bytes_ready', coalesce(sum(size_bytes) filter (where status = 'ready'), 0),
          'expired_reservations', count(*) filter (where status = 'reserved' and expires_at < now()))
        from miyori_cloud.sealed_files
      $q$ into optional;
    exception when others then
      optional := jsonb_build_object('error', 'unavailable');
    end;
    storage := storage || jsonb_build_object('sealed_files', optional);
  end if;

  select jsonb_build_object(
    'total', (select count(*) from miyori_cloud.records),
    'live', (select count(*) from miyori_cloud.records where not deleted),
    'by_kind', coalesce((select jsonb_object_agg(kind, n) from (
      select coalesce(kind, '?') as kind, count(*) as n from miyori_cloud.records where not deleted
      group by 1) k), '{}'::jsonb),
    'couples_near_record_allowance', (select count(*) from (
      select couple_id from miyori_cloud.records group by couple_id having count(*) >= 9000) r))
  into records;

  select jsonb_build_object(
    'by_status', coalesce((select jsonb_object_agg(status, n) from (
      select coalesce(status, '?') as status, count(*) as n from miyori_cloud.scheduled_jobs
      group by 1) s), '{}'::jsonb),
    'overdue', (select count(*) from miyori_cloud.scheduled_jobs
      where status = 'pending' and due_at < now() - interval '5 minutes'),
    'max_lag_seconds', (select coalesce(floor(extract(epoch from max(now() - due_at))), 0)
      from miyori_cloud.scheduled_jobs where status = 'pending' and due_at < now()),
    'stuck_running', (select count(*) from miyori_cloud.scheduled_jobs
      where status = 'running' and lease_until < now()))
  into jobs;

  -- Scheduler aggregates from the notifications/jobs migration (0030).
  if to_regprocedure('miyori_cloud.job_health()') is not null then
    begin
      execute 'select to_jsonb(miyori_cloud.job_health())' into scheduler;
    exception when others then
      scheduler := jsonb_build_object('error', 'unavailable');
    end;
    jobs := jobs || jsonb_build_object('scheduler', scheduler);
  end if;

  select jsonb_build_object(
    'by_state', coalesce((select jsonb_object_agg(state, n) from (
      select coalesce(state, '?') as state, count(*) as n from miyori_cloud.notification_outbox
      group by 1) s), '{}'::jsonb),
    'queued_overdue', (select count(*) from miyori_cloud.notification_outbox
      where state = 'queued' and next_attempt < now() - interval '15 minutes'),
    'failed_7d', (select count(*) from miyori_cloud.notification_outbox
      where state = 'failed' and finished_at > now() - interval '7 days'),
    'accepted_7d', (select count(*) from miyori_cloud.notification_outbox
      where state = 'provider_accepted' and finished_at > now() - interval '7 days'),
    'registered_devices', (select count(*) from miyori_cloud.notification_devices))
  into push;

  -- The notifications migration may add its own aggregate health function.
  if to_regprocedure('miyori_cloud.notification_health()') is not null then
    begin
      execute 'select to_jsonb(miyori_cloud.notification_health())' into provider;
    exception when others then
      provider := jsonb_build_object('error', 'unavailable');
    end;
  end if;

  -- Server-visible sync failures. Client outbox failures stay on devices; the
  -- app sends no telemetry, so these are the failures the server can observe.
  select jsonb_build_object(
    'failed_jobs', (select count(*) from miyori_cloud.scheduled_jobs where status = 'failed'),
    'expired_upload_reservations', (select count(*) from miyori_cloud.photos
      where status = 'reserved' and expires_at < now()),
    'push_failed_7d', push->'failed_7d',
    'push_dead_letter', coalesce((push->'by_state'->>'dead_letter')::bigint, 0),
    'expired_media_reservations', coalesce((storage->'media'->>'expired_reservations')::bigint, 0),
    'store_notifications_failed_7d', coalesce((billing->>'store_notifications_failed_7d')::bigint, 0))
  into sync;

  select jsonb_build_object(
    'pending', count(*) filter (where completed_at is null),
    'overdue_24h', count(*) filter (where completed_at is null and requested_at < now() - interval '24 hours'),
    'completed_30d', count(*) filter (where completed_at > now() - interval '30 days'))
  into deletions from miyori_cloud.account_deletions;

  return jsonb_build_object(
    'generated_at', now(),
    'accounts', accounts, 'couples', couples, 'activity', activity,
    'premium', premium, 'storage', storage, 'records', records,
    'jobs', jobs, 'push', push || case when provider is null then '{}'::jsonb
      else jsonb_build_object('provider', provider) end,
    'sync', sync, 'deletions', deletions);
end;
$$;

-- Job list for operators only (due times of single jobs can hint when a sealed
-- item opens): no couple, account, payload or time zone.
create function public.miyori_v3_admin_jobs(status_filter text default 'failed', page_limit integer default 50)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.admin('operator'); result jsonb;
begin
  if status_filter is null or status_filter not in ('pending','running','failed','stuck','overdue')
    or page_limit is null or page_limit not between 1 and 200 then
    raise exception 'Invalid job filter' using errcode = '22023';
  end if;
  perform miyori_cloud.admin_log(actor, 'view_jobs', status_filter);
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', j.id, 'kind', j.kind, 'status', j.status, 'attempts', j.attempts,
      -- No exact due times: they could reveal release dates or anniversaries.
      -- Lag is rounded to 15 minutes and is zero for jobs not yet due.
      'lag_minutes', greatest(0, floor(extract(epoch from now() - j.due_at) / 900)) * 15,
      'error', left(j.last_error, 120)) order by j.due_at), '[]'::jsonb)
  into result from (
    select * from miyori_cloud.scheduled_jobs s
    where case status_filter
      when 'stuck' then s.status = 'running' and s.lease_until < now()
      when 'overdue' then s.status = 'pending' and s.due_at < now() - interval '5 minutes'
      else s.status = status_filter end
    order by s.due_at limit page_limit
  ) j;
  return result;
end;
$$;

-- Retry: only a failed job, back to pending and due now. Content release jobs
-- are excluded: a release time may have moved since the job failed, and the
-- sealed-records path re-enqueues them with the current release time.
create function public.miyori_v3_admin_retry_job(job uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.admin('operator'); changed boolean;
begin
  update miyori_cloud.scheduled_jobs set status = 'pending', attempts = 0, due_at = now(),
      lease_until = null, lease_id = null, finished_at = null, last_error = null, updated_at = now()
    where id = job and status = 'failed' and kind <> 'content_release';
  changed := found;
  perform miyori_cloud.admin_log(actor, 'retry_job', job::text, jsonb_build_object('changed', changed));
  return changed;
end;
$$;

-- Cancel: a pending job, or a running job whose lease has expired.
create function public.miyori_v3_admin_cancel_job(job uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.admin('operator'); changed boolean;
begin
  update miyori_cloud.scheduled_jobs set status = 'cancelled', lease_until = null, lease_id = null,
      finished_at = now(), updated_at = now()
    where id = job and (status = 'pending' or (status = 'running' and lease_until < now()));
  changed := found;
  perform miyori_cloud.admin_log(actor, 'cancel_job', job::text, jsonb_build_object('changed', changed));
  return changed;
end;
$$;

create function public.miyori_v3_admin_flags() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.admin();
begin
  perform miyori_cloud.admin_log(actor, 'view_flags');
  return coalesce((select jsonb_agg(jsonb_build_object('key', key, 'enabled', enabled,
      'client_visible', client_visible, 'description', description, 'updated_at', updated_at) order by key)
    from miyori_cloud.feature_flags), '[]'::jsonb);
end;
$$;

create function public.miyori_v3_admin_set_flag(flag text, value boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.admin('operator'); before boolean;
begin
  if flag is null or value is null or char_length(flag) > 48 then
    raise exception 'Invalid flag' using errcode = '22023';
  end if;
  select enabled into before from miyori_cloud.feature_flags where key = flag for update;
  if not found then
    raise exception 'Unknown flag' using errcode = '22023';
  end if;
  update miyori_cloud.feature_flags set enabled = value, updated_at = now() where key = flag;
  perform miyori_cloud.admin_log(actor, 'set_flag', flag,
    jsonb_build_object('before', before, 'after', value));
  return value;
end;
$$;

create function public.miyori_v3_admin_audit(page_limit integer default 50, before_id bigint default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := miyori_cloud.admin(); result jsonb;
begin
  if page_limit is null or page_limit not between 1 and 200 or before_id < 1 then
    raise exception 'Invalid page' using errcode = '22023';
  end if;
  perform miyori_cloud.admin_log(me, 'view_audit');
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'at', a.at, 'self', a.actor = me,
      'action', a.action, 'target', a.target, 'details', a.details) order by a.id desc), '[]'::jsonb)
  into result from (
    select * from miyori_cloud.admin_audit
    where before_id is null or id < before_id order by id desc limit page_limit
  ) a;
  return result;
end;
$$;

-- Non-secret flags for signed-in apps: only flags the owner marked visible.
create function public.miyori_v3_feature_flags() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform miyori_cloud.account();
  return coalesce((select jsonb_object_agg(key, enabled) from miyori_cloud.feature_flags
    where client_visible), '{}'::jsonb);
end;
$$;

-- Guest migration reconciliation: how many shared records the couple has,
-- the allowance from push_plan, and how many of the given record ids exist
-- live in this couple. Returns only counts.
create function public.miyori_v3_migration_status(room uuid, ids uuid[] default '{}') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform miyori_cloud.assert_member(room, actor);
  if ids is null or cardinality(ids) > 500 then
    raise exception 'Too many record ids' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'records', (select count(*) from miyori_cloud.records where couple_id = room),
    'recordLimit', 10000,
    'confirmed', (select count(*) from miyori_cloud.records
      where couple_id = room and not deleted and id = any(ids)));
end;
$$;

revoke all on function miyori_cloud.admin(text), miyori_cloud.admin_log(uuid,text,text,jsonb),
  miyori_cloud.admins_audit(),
  miyori_cloud.admin_caller(),
  miyori_cloud.admin_audit_guard(), miyori_cloud.admin_audit_no_truncate()
  from public, anon, authenticated;
revoke all on function public.miyori_v3_admin_whoami(), public.miyori_v3_admin_overview(),
  public.miyori_v3_admin_jobs(text,integer), public.miyori_v3_admin_retry_job(uuid),
  public.miyori_v3_admin_cancel_job(uuid), public.miyori_v3_admin_flags(),
  public.miyori_v3_admin_set_flag(text,boolean), public.miyori_v3_admin_audit(integer,bigint),
  public.miyori_v3_feature_flags(), public.miyori_v3_migration_status(uuid,uuid[])
  from public, anon, authenticated;
grant execute on function public.miyori_v3_admin_whoami(), public.miyori_v3_admin_overview(),
  public.miyori_v3_admin_jobs(text,integer), public.miyori_v3_admin_retry_job(uuid),
  public.miyori_v3_admin_cancel_job(uuid), public.miyori_v3_admin_flags(),
  public.miyori_v3_admin_set_flag(text,boolean), public.miyori_v3_admin_audit(integer,bigint),
  public.miyori_v3_feature_flags(), public.miyori_v3_migration_status(uuid,uuid[])
  to authenticated;
