-- Notification engine (V3 §10) and server jobs (V3 §11).
--
-- 1. Categories: every notice kind maps to one category. Shared record notices
--    (plan_added/changed/removed) take their category from record_kinds. The
--    recipient mutes categories server-side; security cannot be muted.
-- 2. Preferences: muted categories, lock-screen preview (generic by default,
--    optional safe preview that only names the category) and quiet hours in
--    the recipient's IANA zone. The dispatcher re-reads them at claim and
--    again right before sending.
-- 3. Read state and badges: account-level notices (security), room notices,
--    an unread summary with event keys for client deduplication, and bulk
--    read RPCs that hint the account's other devices.
-- 4. Delivery tracking: queued, provider_accepted, failed, dead_letter and
--    cancelled stay separate from read_at. Retries back off and stop after
--    five attempts. Invalid tokens are removed. notification_health() gives
--    the admin migration aggregates only.
-- 5. Scheduler: job_handlers registry, leased claims with skip locked,
--    idempotent handlers, retry with backoff, bounded attempts, membership
--    and cancellation checks at execution, catch-up for missed runs and
--    job_health() for admin metrics. One Cron entry calls run_jobs().
-- 6. Job kinds: content_release (generic "ready to open" notice, no content)
--    and anniversary (shared relationship date; Feb 29 falls on Feb 28 in
--    other years; 09:00 in the recipient's zone; re-enqueued on zone change).
--    Birthdays are not stored on the server, so there is no birthday job.
--    Scheduled Love Pings keep their own release job (schedule_love_pings.sql).
-- Push payloads and job payloads hold identifiers and fixed labels only.

-- 1. Categories ----------------------------------------------------------------

create table miyori_cloud.notice_categories (
  category text primary key check (category ~ '^[a-z][a-z_]{0,23}$'),
  optional boolean not null default true
);
insert into miyori_cloud.notice_categories(category, optional) values
  ('love', true), ('shared', true), ('questions', true), ('gifts', true), ('photobooth', true),
  ('plans', true), ('anniversaries', true), ('reminders', true), ('security', false);

-- needs_record null accepts notices with or without a record.
create table miyori_cloud.notice_kinds (
  kind text primary key check (kind ~ '^[a-z][a-z0-9_]{0,39}$'),
  category text not null references miyori_cloud.notice_categories(category),
  needs_record boolean
);
insert into miyori_cloud.notice_kinds(kind, category, needs_record) values
  ('partner_joined', 'security', false),
  ('plan_added', 'plans', true),
  ('plan_changed', 'plans', true),
  ('plan_removed', 'plans', true),
  ('question_answered', 'questions', false),
  ('love_ping', 'love', true),
  ('booth_invited', 'photobooth', true),
  ('booth_review', 'photobooth', true),
  ('booth_progress', 'photobooth', true),
  ('booth_completed', 'photobooth', true),
  ('memory_comment', 'shared', true),
  ('memory_reaction', 'shared', true),
  ('content_released', 'gifts', true),
  ('anniversary', 'anniversaries', false),
  ('security_sign_in', 'security', false),
  ('security_couple_closed', 'security', false);

alter table miyori_cloud.notice_categories enable row level security;
alter table miyori_cloud.notice_kinds enable row level security;
revoke all on miyori_cloud.notice_categories, miyori_cloud.notice_kinds from public, anon, authenticated;

-- Shared record kinds choose their notice category. Kinds registered later
-- default to 'plans' and may update their row.
alter table miyori_cloud.record_kinds
  add column notice_category text not null default 'plans'
    references miyori_cloud.notice_categories(category);
update miyori_cloud.record_kinds set notice_category = 'shared' where kind in ('first_moment', 'passport');
update miyori_cloud.record_kinds set notice_category = 'gifts' where kind in ('coupon', 'virtual_gift');

-- Keep the miyori_notice_kind check (migrations written in parallel extend it
-- by reading its list) and add the new kinds to it. Kinds found there but not
-- registered are registered under 'shared' and use the fallback rules.
do $$
declare kinds text[];
begin
  select array_agg(distinct m[1] order by m[1]) into kinds
    from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([a-z0-9_]+)''', 'g') m
    where c.conrelid = 'miyori_cloud.notifications'::regclass and c.conname = 'miyori_notice_kind';
  insert into miyori_cloud.notice_kinds(kind, category, needs_record)
    select k, 'shared', null from unnest(coalesce(kinds, array[]::text[])) k
    where k ~ '^[a-z][a-z0-9_]{0,39}$'
    on conflict (kind) do nothing;
  kinds := array(select distinct unnest(coalesce(kinds, array[]::text[])
    || array(select kind from miyori_cloud.notice_kinds)) order by 1);
  alter table miyori_cloud.notifications drop constraint if exists miyori_notice_kind;
  execute format('alter table miyori_cloud.notifications add constraint miyori_notice_kind check (kind = any (%L::text[]))', kinds);
end;
$$;

alter table miyori_cloud.notifications
  drop constraint if exists miyori_notice_record,
  add column category text references miyori_cloud.notice_categories(category),
  add column record_kind text check (record_kind is null or record_kind ~ '^[a-z][a-z0-9_]{0,39}$'),
  alter column couple_id drop not null;

update miyori_cloud.notifications n set
  record_kind = case when n.kind like 'plan\_%' then
    (select r.kind from miyori_cloud.records r where r.couple_id = n.couple_id and r.id = n.record_id) end,
  category = coalesce(
    case when n.kind like 'plan\_%' then (select k.notice_category from miyori_cloud.records r
      join miyori_cloud.record_kinds k on k.kind = r.kind
      where r.couple_id = n.couple_id and r.id = n.record_id) end,
    (select k.category from miyori_cloud.notice_kinds k where k.kind = n.kind), 'plans');

alter table miyori_cloud.notifications
  alter column category set not null,
  -- Notices without a couple are account security notices.
  add constraint miyori_notice_scope check (couple_id is not null or category = 'security');

create unique index miyori_notice_account_event on miyori_cloud.notifications(account_id, kind, event_key)
  where couple_id is null;
create index miyori_notice_unread on miyori_cloud.notifications(account_id, created_at desc)
  where read_at is null;
create index miyori_notice_account_order on miyori_cloud.notifications(account_id, created_at desc, id desc)
  where couple_id is null;

-- Fills category and record_kind, checks the record rule and coalesces
-- repeated edits: a plan_changed notice is skipped while an unread notice for
-- the same record is less than ten minutes old.
create function miyori_cloud.notice_fill() returns trigger
language plpgsql set search_path = '' as $$
declare cat text; needs boolean; rk text; rcat text;
begin
  select k.category, k.needs_record into cat, needs from miyori_cloud.notice_kinds k where k.kind = new.kind;
  -- Kinds added by later migrations without a registry row count as shared.
  cat := coalesce(cat, 'shared');
  if needs is not null and needs <> (new.record_id is not null) then
    raise exception 'Invalid notice' using errcode = '22023';
  end if;
  if new.kind in ('plan_added', 'plan_changed', 'plan_removed') then
    select r.kind, k.notice_category into rk, rcat from miyori_cloud.records r
      join miyori_cloud.record_kinds k on k.kind = r.kind
      where r.couple_id = new.couple_id and r.id = new.record_id;
    new.record_kind := rk;
    cat := coalesce(rcat, cat);
    if new.kind = 'plan_changed' and exists (
      select 1 from miyori_cloud.notifications n
      where n.account_id = new.account_id and n.couple_id = new.couple_id and n.record_id = new.record_id
        and n.kind in ('plan_added', 'plan_changed') and n.read_at is null
        and n.created_at > statement_timestamp() - interval '10 minutes'
    ) then
      return null;
    end if;
  end if;
  new.category := cat;
  return new;
end;
$$;

create trigger miyori_notice_fill before insert on miyori_cloud.notifications
  for each row execute function miyori_cloud.notice_fill();

-- 2. Preferences ----------------------------------------------------------------

alter table miyori_cloud.notification_preferences
  add column muted text[] not null default '{}'
    check (cardinality(muted) <= 16 and not ('security' = any(muted))),
  add column preview text not null default 'generic' check (preview in ('generic', 'safe')),
  add column updated_at timestamptz not null default statement_timestamp();

create function public.miyori_v3_notification_settings() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'saved', p.account_id is not null,
    'push', coalesce(p.partner_updates, false),
    'muted', to_jsonb(coalesce(p.muted, '{}'::text[])),
    'preview', coalesce(p.preview, 'generic'),
    'quiet_start', p.quiet_start,
    'quiet_end', p.quiet_end,
    'quiet_zone', coalesce(p.quiet_zone, 'UTC'),
    'categories', (select jsonb_agg(jsonb_build_object('category', c.category, 'optional', c.optional)
      order by c.category) from miyori_cloud.notice_categories c))
  from (select miyori_cloud.account() as actor) a
  left join miyori_cloud.notification_preferences p on p.account_id = a.actor;
$$;

create function public.miyori_v3_set_notification_settings(muted_categories text[], preview_mode text,
  start_at time default null, end_at time default null, zone text default 'UTC') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); clean text[];
begin
  if muted_categories is null or cardinality(muted_categories) > 16
    or preview_mode is null or preview_mode not in ('generic', 'safe')
    or zone is null or length(zone) > 128
    or not exists(select 1 from pg_timezone_names where name = zone)
    or (start_at is null) <> (end_at is null) or start_at = end_at
    or exists(select 1 from unnest(muted_categories) m
      where m is null or not exists(select 1 from miyori_cloud.notice_categories c
        where c.category = m and c.optional)) then
    raise exception 'Invalid notification preference' using errcode = '22023';
  end if;
  select coalesce(array_agg(distinct m order by m), '{}') into clean from unnest(muted_categories) m;
  insert into miyori_cloud.notification_preferences(account_id, partner_updates, quiet_start, quiet_end,
    quiet_zone, muted, preview, updated_at)
    values (actor, false, start_at, end_at, zone, clean, preview_mode, statement_timestamp())
  on conflict (account_id) do update set quiet_start = excluded.quiet_start, quiet_end = excluded.quiet_end,
    quiet_zone = excluded.quiet_zone, muted = excluded.muted, preview = excluded.preview,
    updated_at = excluded.updated_at;
  -- Other devices of this account reload settings and badges.
  perform realtime.send('{}'::jsonb, 'inbox', 'miyori-v3:' || actor::text, true);
  return public.miyori_v3_notification_settings();
end;
$$;

-- 3. Notices, read state and badges -----------------------------------------------

create function miyori_cloud.enqueue_push(notice uuid, recipient uuid) returns void
language sql security definer set search_path = '' as $$
  insert into miyori_cloud.notification_outbox(notification_id, device_id)
  select notice, d.id from miyori_cloud.notification_devices d
  join miyori_cloud.notification_preferences p on p.account_id = d.account_id and p.partner_updates
  where d.account_id = recipient and d.updated_at > statement_timestamp() - interval '60 days'
  on conflict do nothing;
$$;

-- Creates one notice (idempotent by kind and event) with an outbox row per
-- registered device and a content-free inbox hint. Returns null when the
-- notice already existed or was coalesced.
create function miyori_cloud.add_notice(room uuid, recipient uuid, notice_kind text, entity uuid,
  event uuid, subject text default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare created uuid;
begin
  insert into miyori_cloud.notifications(account_id, couple_id, kind, record_id, event_key, record_kind)
    values (recipient, room, notice_kind, entity, event, subject)
  on conflict do nothing
  returning id into created;
  if created is not null then
    perform miyori_cloud.enqueue_push(created, recipient);
    perform realtime.send('{}'::jsonb, 'inbox', 'miyori-v3:' || recipient::text, true);
  end if;
  return created;
end;
$$;

create function miyori_cloud.notice_visible(n miyori_cloud.notifications, actor uuid) returns boolean
language sql stable set search_path = '' as $$
  select n.account_id = actor and (n.couple_id is null or exists (
    select 1 from miyori_cloud.members m join miyori_cloud.couples c on c.id = m.couple_id
    where m.couple_id = n.couple_id and m.account_id = actor and m.left_at is null and c.closed_at is null));
$$;

create function miyori_cloud.unread_notices(actor uuid) returns integer
language sql stable set search_path = '' as $$
  select count(*)::integer from (
    select 1 from miyori_cloud.notifications n
    where n.account_id = actor and n.read_at is null and miyori_cloud.notice_visible(n, actor)
    limit 999) u;
$$;

-- The room inbox keeps its signature and gains identifiers the client needs
-- for titles and deduplication.
create or replace function public.miyori_v3_inbox(room uuid, before_time timestamptz default null,
  before_id uuid default null, page_limit integer default 30) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); result jsonb;
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_member(room, actor);
  if (before_time is null) <> (before_id is null) or page_limit is null or page_limit not between 1 and 100 then
    raise exception 'Invalid notification page' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(n) order by n.created_at desc, n.id desc), '[]'::jsonb) into result
    from (select id, kind, record_id, created_at, read_at, event_key, category, record_kind
      from miyori_cloud.notifications
      where account_id = actor and couple_id = room
      and (before_time is null or (created_at,id) < (before_time,before_id))
      order by created_at desc,id desc limit page_limit) n;
  return result;
end;
$$;

-- Account security notices plus, when room is given, that room's notices.
create function public.miyori_v3_notices(room uuid default null, before_time timestamptz default null,
  before_id uuid default null, page_limit integer default 30) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); result jsonb;
begin
  if room is not null then
    perform 1 from miyori_cloud.couples where id = room for share;
    perform miyori_cloud.assert_member(room, actor);
  end if;
  if (before_time is null) <> (before_id is null) or page_limit is null or page_limit not between 1 and 100 then
    raise exception 'Invalid notification page' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(n) order by n.created_at desc, n.id desc), '[]'::jsonb) into result
    from (select id, kind, record_id, created_at, read_at, event_key, category, record_kind
      from miyori_cloud.notifications
      where account_id = actor and (couple_id is null or (room is not null and couple_id = room))
      and (before_time is null or (created_at,id) < (before_time,before_id))
      order by created_at desc,id desc limit page_limit) n;
  return result;
end;
$$;

-- Unread count synced across devices, plus up to 200 unread event keys so a
-- device can skip local items that describe the same operation.
create function public.miyori_v3_notice_summary(room uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); unread integer; events jsonb;
begin
  if room is not null then perform miyori_cloud.assert_member(room, actor); end if;
  select count(*)::integer into unread from (select 1 from miyori_cloud.notifications
    where account_id = actor and read_at is null and (couple_id is null or couple_id = room) limit 999) u;
  select coalesce(jsonb_agg(e.event_key), '[]'::jsonb) into events from (
    select event_key from miyori_cloud.notifications
    where account_id = actor and read_at is null and (couple_id is null or couple_id = room)
    order by created_at desc limit 200) e;
  return jsonb_build_object('unread', unread, 'events', events);
end;
$$;

-- Marks the listed notices, or every visible notice created up to up_to, as
-- read. Returns how many changed and hints the account's other devices.
create function public.miyori_v3_read_notices(room uuid default null, notices uuid[] default null,
  up_to timestamptz default null) returns integer
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); changed integer;
begin
  if room is not null then
    perform 1 from miyori_cloud.couples where id = room for share;
    perform miyori_cloud.assert_member(room, actor);
  end if;
  if (notices is null) = (up_to is null) or cardinality(notices) > 200 then
    raise exception 'Invalid read request' using errcode = '22023';
  end if;
  -- At most 500 notices per call; clients repeat while the summary is unread.
  update miyori_cloud.notifications set read_at = statement_timestamp()
    where id in (select n.id from miyori_cloud.notifications n
      where n.account_id = actor and n.read_at is null
        and (n.couple_id is null or (room is not null and n.couple_id = room))
        and (notices is null or n.id = any(notices))
        and (up_to is null or n.created_at <= up_to)
      limit 500);
  get diagnostics changed = row_count;
  if changed > 0 then
    perform realtime.send('{}'::jsonb, 'inbox', 'miyori-v3:' || actor::text, true);
  end if;
  return changed;
end;
$$;

-- 4. Delivery tracking ---------------------------------------------------------------

alter table miyori_cloud.notification_outbox
  drop constraint notification_outbox_state_check,
  add constraint miyori_outbox_state check (state in ('queued','provider_accepted','cancelled','failed','dead_letter')),
  add column accepted_at timestamptz,
  add column last_outcome text check (last_outcome in
    ('provider_accepted','retry','failed','invalid_token','cancelled','attempts_exhausted'));
create index miyori_outbox_accepted on miyori_cloud.notification_outbox(device_id, accepted_at)
  where accepted_at is not null;
create index miyori_outbox_finished on miyori_cloud.notification_outbox(finished_at)
  where finished_at is not null;

-- When a push to this device may be sent: null cancels it (membership, session,
-- device age, preference or category), otherwise the next allowed instant
-- (quiet hours in the recipient's zone, at most six accepted pushes per device
-- in ten minutes). Security notices ignore mutes, quiet hours and the rate limit.
create function miyori_cloud.push_gate(recipient uuid, room uuid, notice_category text,
  created timestamptz, device uuid, t timestamptz) returns timestamptz
language plpgsql stable set search_path = '' as $$
declare d miyori_cloud.notification_devices; p miyori_cloud.notification_preferences; allowed timestamptz;
begin
  select * into d from miyori_cloud.notification_devices where id = device;
  if not found or d.account_id <> recipient or d.updated_at < t - interval '60 days'
    or created < t - interval '24 hours'
    or not exists(select 1 from auth.sessions s where s.id = d.session_id and s.user_id = d.account_id
      and (s.not_after is null or s.not_after > t)) then
    return null;
  end if;
  if room is not null and not exists(select 1 from miyori_cloud.members m
      join miyori_cloud.couples c on c.id = m.couple_id
      where m.couple_id = room and m.account_id = recipient and m.left_at is null and c.closed_at is null) then
    return null;
  end if;
  select * into p from miyori_cloud.notification_preferences where account_id = recipient;
  if not found or not p.partner_updates then return null; end if;
  if notice_category = 'security' then return t; end if;
  if notice_category = any(p.muted) then return null; end if;
  allowed := miyori_cloud.push_allowed_at(p.quiet_zone, p.quiet_start, p.quiet_end, t);
  if allowed = t and (select count(*) from miyori_cloud.notification_outbox o
      where o.device_id = device and o.accepted_at > t - interval '10 minutes') >= 6 then
    allowed := t + interval '5 minutes';
  end if;
  return allowed;
end;
$$;

create or replace function public.miyori_v3_claim_push(quantity integer default 16) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t timestamptz := statement_timestamp(); items jsonb;
begin
  if quantity is null or quantity not between 1 and 32 then raise exception 'Invalid batch' using errcode = '22023'; end if;
  with selected as (
    select o.notification_id, o.device_id, o.attempts, d.token, d.locale, n.kind, n.category, n.record_kind,
      n.account_id, miyori_cloud.push_gate(n.account_id, n.couple_id, n.category, n.created_at, o.device_id, t) as allowed_at
    from miyori_cloud.notification_outbox o
    join miyori_cloud.notifications n on n.id = o.notification_id
    join miyori_cloud.notification_devices d on d.id = o.device_id
    where o.state = 'queued' and o.next_attempt <= t and (o.leased_until is null or o.leased_until <= t)
    -- Security notices are claimed ahead of ordinary ones.
    order by (n.category = 'security') desc, o.next_attempt, o.notification_id, o.device_id
    limit quantity for update of o skip locked
  ), updated as (
    update miyori_cloud.notification_outbox o
    set state = case when s.allowed_at is null then 'cancelled' when s.attempts >= 5 then 'dead_letter' else 'queued' end,
        next_attempt = coalesce(s.allowed_at, t),
        lease_id = case when s.allowed_at = t and s.attempts < 5 then gen_random_uuid() end,
        leased_until = case when s.allowed_at = t and s.attempts < 5 then t + interval '2 minutes' end,
        attempts = case when s.allowed_at = t and s.attempts < 5 then s.attempts + 1 else s.attempts end,
        finished_at = case when s.allowed_at is null or s.attempts >= 5 then t end,
        last_outcome = case when s.allowed_at is null then 'cancelled'
          when s.attempts >= 5 then 'attempts_exhausted' else o.last_outcome end
    from selected s where o.notification_id = s.notification_id and o.device_id = s.device_id
    returning o.notification_id, o.device_id, o.lease_id, s.token, s.locale, s.kind, s.category, s.record_kind,
      s.account_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'notification_id', u.notification_id, 'device_id', u.device_id, 'lease_id', u.lease_id,
      'token', u.token, 'locale', u.locale, 'kind', u.kind, 'category', u.category,
      'record_kind', u.record_kind,
      'preview', coalesce(p.preview, 'generic'),
      'badge', miyori_cloud.unread_notices(u.account_id))), '[]'::jsonb) into items
    from updated u left join miyori_cloud.notification_preferences p on p.account_id = u.account_id
    where u.lease_id is not null;
  return items;
end;
$$;

create or replace function public.miyori_v3_authorize_push(notification uuid, device uuid, lease uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from miyori_cloud.notification_outbox o
    join miyori_cloud.notifications n on n.id = o.notification_id
    where o.notification_id = notification and o.device_id = device and o.lease_id = lease
      and o.state = 'queued' and o.leased_until > statement_timestamp()
      and miyori_cloud.push_gate(n.account_id, n.couple_id, n.category, n.created_at, o.device_id,
        statement_timestamp()) = statement_timestamp()
  );
$$;

-- Final check right before sending. Returns the fields the dispatcher renders,
-- read again now so a preview or mute changed after the claim applies, or
-- null when the push must not be sent.
create function public.miyori_v3_authorize_push_payload(notification uuid, device uuid, lease uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('kind', n.kind, 'category', n.category, 'record_kind', n.record_kind,
      'preview', coalesce(p.preview, 'generic'), 'badge', miyori_cloud.unread_notices(n.account_id))
    from miyori_cloud.notification_outbox o
    join miyori_cloud.notifications n on n.id = o.notification_id
    left join miyori_cloud.notification_preferences p on p.account_id = n.account_id
    where o.notification_id = notification and o.device_id = device and o.lease_id = lease
      and o.state = 'queued' and o.leased_until > statement_timestamp()
      and miyori_cloud.push_gate(n.account_id, n.couple_id, n.category, n.created_at, o.device_id,
        statement_timestamp()) = statement_timestamp();
$$;

create or replace function public.miyori_v3_finish_push(notification uuid, device uuid, lease uuid, outcome text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare matched uuid;
begin
  if outcome is null or outcome not in ('provider_accepted','retry','failed','invalid_token','cancelled') then
    raise exception 'Invalid outcome' using errcode = '22023';
  end if;
  update miyori_cloud.notification_outbox o
  set state = case when outcome in ('provider_accepted','cancelled') then outcome
                   when outcome = 'retry' and attempts < 5 then 'queued'
                   when outcome = 'retry' then 'dead_letter' else 'failed' end,
      next_attempt = statement_timestamp() + make_interval(secs => (30 * (1 << attempts)) + floor(random() * 30)::int),
      lease_id = null, leased_until = null,
      accepted_at = case when outcome = 'provider_accepted' then statement_timestamp() end,
      last_outcome = case when outcome = 'retry' and attempts >= 5 then 'attempts_exhausted' else outcome end,
      finished_at = case when outcome <> 'retry' or attempts >= 5 then statement_timestamp() end
  where o.notification_id = notification and o.device_id = device and o.lease_id = lease and o.state = 'queued'
  returning o.device_id into matched;
  if matched is not null and outcome = 'invalid_token' then
    delete from miyori_cloud.notification_devices where id = matched;
  end if;
  return matched is not null;
end;
$$;

-- Aggregates only: no account, device, token or notice identifiers.
create function miyori_cloud.notification_health() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'queued', count(*) filter (where state = 'queued'),
    'queued_due', count(*) filter (where state = 'queued' and next_attempt <= now()),
    'oldest_due_seconds', coalesce(floor(extract(epoch from now() - min(next_attempt)
      filter (where state = 'queued' and next_attempt <= now()))), 0),
    'accepted_24h', count(*) filter (where state = 'provider_accepted' and finished_at > now() - interval '24 hours'),
    'failed_24h', count(*) filter (where state = 'failed' and finished_at > now() - interval '24 hours'),
    'cancelled_24h', count(*) filter (where state = 'cancelled' and finished_at > now() - interval '24 hours'),
    'dead_letter', count(*) filter (where state = 'dead_letter'),
    'dead_letter_24h', count(*) filter (where state = 'dead_letter' and finished_at > now() - interval '24 hours'),
    'retrying', count(*) filter (where state = 'queued' and attempts > 0),
    'unread_notices', (select count(*) from miyori_cloud.notifications where read_at is null),
    'registered_devices', (select count(*) from miyori_cloud.notification_devices))
  from miyori_cloud.notification_outbox;
$$;

-- Hourly housekeeping: finished outbox rows and stale devices.
create function miyori_cloud.notification_maintenance() returns void
language sql security definer set search_path = '' as $$
  delete from miyori_cloud.notification_outbox where finished_at < now() - interval '30 days';
  delete from miyori_cloud.notification_devices where updated_at < now() - interval '120 days';
  delete from miyori_cloud.scheduled_jobs
    where status in ('done', 'cancelled', 'failed') and updated_at < now() - interval '30 days';
$$;

-- 5. Scheduler ------------------------------------------------------------------------

-- A handler takes the job row and returns {"status":"done"}, {"status":"cancelled"}
-- or {"status":"reschedule","due_at":...,"payload":{...}}. Raising an error
-- retries the job with backoff. Handlers must be idempotent.
create table miyori_cloud.job_handlers (
  kind text primary key check (kind ~ '^[a-z][a-z0-9_]{0,39}$'),
  handler regprocedure not null,
  max_attempts smallint not null default 5 check (max_attempts between 1 and 10),
  needs_member boolean not null default true
);
alter table miyori_cloud.job_handlers enable row level security;
revoke all on miyori_cloud.job_handlers from public, anon, authenticated;

alter table miyori_cloud.scheduled_jobs
  add column lease_id uuid,
  add column finished_at timestamptz;
create index scheduled_jobs_leased on miyori_cloud.scheduled_jobs(lease_until) where status = 'running';
create index scheduled_jobs_finished on miyori_cloud.scheduled_jobs(updated_at)
  where status in ('done', 'cancelled', 'failed');

-- Re-enqueueing revives a finished, cancelled or failed job under the same
-- key (for example a re-sealed letter); a running job keeps its lease and is
-- updated by its next reschedule. Payloads are bounded to 2 KB of identifiers.
create or replace function miyori_cloud.schedule_job(room uuid, account uuid, job_kind text, key text,
  due timestamptz, zone text default null, details jsonb default '{}'::jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare result uuid;
begin
  if due is null or octet_length(coalesce(details, '{}'::jsonb)::text) > 2048
    or (zone is not null and (length(zone) > 128
      or not exists(select 1 from pg_timezone_names where name = zone))) then
    raise exception 'Invalid job' using errcode = '22023';
  end if;
  insert into miyori_cloud.scheduled_jobs(couple_id, account_id, kind, dedupe, due_at, time_zone, payload)
    values (room, account, job_kind, key, due, zone, coalesce(details, '{}'::jsonb))
  on conflict (couple_id, kind, dedupe) do update
    set due_at = excluded.due_at, time_zone = excluded.time_zone, payload = excluded.payload,
      account_id = excluded.account_id, status = 'pending', attempts = 0, last_error = null,
      finished_at = null, lease_id = null, lease_until = null, updated_at = now()
    where miyori_cloud.scheduled_jobs.status <> 'running'
  returning id into result;
  return result;
end;
$$;

-- Cancellation also stops a leased job: the lease holder sees the change.
create or replace function miyori_cloud.cancel_job(room uuid, job_kind text, key text) returns void
language sql security definer set search_path = '' as $$
  update miyori_cloud.scheduled_jobs set status = 'cancelled', lease_id = null, lease_until = null,
    finished_at = now(), updated_at = now()
  where couple_id is not distinct from room and kind = job_kind and dedupe = key and status in ('pending', 'running')
$$;

-- Leases due jobs (and jobs whose lease expired) with registered handlers.
-- Concurrent claimers skip rows another transaction holds; a live lease keeps
-- a claimed job away from later claimers until it expires.
create function miyori_cloud.claim_jobs(quantity integer default 50, lease interval default interval '2 minutes')
returns table (id uuid, lease_id uuid, kind text)
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
declare t timestamptz := clock_timestamp();
begin
  if quantity is null or quantity not between 1 and 500
    or lease is null or lease not between interval '10 seconds' and interval '30 minutes' then
    raise exception 'Invalid job claim' using errcode = '22023';
  end if;
  return query
  with due as (
    select j.id from miyori_cloud.scheduled_jobs j
    where j.kind in (select h.kind from miyori_cloud.job_handlers h)
      and ((j.status = 'pending' and j.due_at <= t) or (j.status = 'running' and j.lease_until <= t))
    order by j.due_at, j.id
    limit quantity
    for update of j skip locked
  )
  update miyori_cloud.scheduled_jobs j set status = 'running', lease_id = gen_random_uuid(),
    lease_until = t + lease, attempts = j.attempts + 1, updated_at = t
  from due where j.id = due.id
  returning j.id, j.lease_id, j.kind;
end;
$$;

-- Runs one leased job. Returns done, cancelled, rescheduled, retry, failed or
-- skipped (the lease is no longer current, for example after cancellation).
create function miyori_cloud.execute_job(job uuid, lease uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare j miyori_cloud.scheduled_jobs; h miyori_cloud.job_handlers; result jsonb; outcome text; code text;
  t timestamptz := clock_timestamp(); room uuid;
begin
  -- Lock order matches unpairing and sealed writes: couple first, then job.
  select s.couple_id into room from miyori_cloud.scheduled_jobs s where s.id = job;
  if room is not null then
    perform 1 from miyori_cloud.couples where id = room for share;
  end if;
  select * into j from miyori_cloud.scheduled_jobs where id = job for update;
  if not found or j.status <> 'running' or lease is null or j.lease_id is distinct from lease
    or j.lease_until is null or j.lease_until <= clock_timestamp() then
    return 'skipped';
  end if;
  select * into h from miyori_cloud.job_handlers where kind = j.kind;
  if not found then
    update miyori_cloud.scheduled_jobs set status = 'pending', lease_id = null, lease_until = null,
      updated_at = t where id = j.id;
    return 'skipped';
  end if;
  if j.attempts > h.max_attempts then
    update miyori_cloud.scheduled_jobs set status = 'failed', lease_id = null, lease_until = null,
      last_error = 'attempts_exhausted', finished_at = t, updated_at = t where id = j.id;
    return 'failed';
  end if;
  -- Membership and couple state at execution time.
  if h.needs_member and (
      (j.couple_id is not null and not exists(select 1 from miyori_cloud.couples c
        where c.id = j.couple_id and c.closed_at is null))
      or (j.couple_id is not null and j.account_id is not null and not exists(select 1 from miyori_cloud.members m
        where m.couple_id = j.couple_id and m.account_id = j.account_id and m.left_at is null))) then
    update miyori_cloud.scheduled_jobs set status = 'cancelled', lease_id = null, lease_until = null,
      last_error = 'membership_ended', finished_at = t, updated_at = t where id = j.id;
    return 'cancelled';
  end if;
  begin
    execute format('select %s($1)', h.handler::regproc) into result using j;
    outcome := coalesce(result->>'status', 'done');
    if outcome = 'reschedule' then
      update miyori_cloud.scheduled_jobs set status = 'pending', due_at = (result->>'due_at')::timestamptz,
        payload = coalesce(result->'payload', payload), time_zone = coalesce(result->>'time_zone', time_zone),
        attempts = 0, lease_id = null, lease_until = null, last_error = null, updated_at = t
        where id = j.id;
      outcome := 'rescheduled';
    elsif outcome = 'cancelled' then
      update miyori_cloud.scheduled_jobs set status = 'cancelled', lease_id = null, lease_until = null,
        last_error = left(result->>'reason', 60), finished_at = t, updated_at = t where id = j.id;
    else
      update miyori_cloud.scheduled_jobs set status = 'done', lease_id = null, lease_until = null,
        last_error = null, finished_at = t, updated_at = t where id = j.id;
      outcome := 'done';
    end if;
  exception when others then
    -- Record only the SQLSTATE, never a message that could carry data.
    get stacked diagnostics code = returned_sqlstate;
    update miyori_cloud.scheduled_jobs set
      status = case when j.attempts >= h.max_attempts then 'failed' else 'pending' end,
      due_at = case when j.attempts >= h.max_attempts then j.due_at
        else t + make_interval(secs => least(3600, 30 * (1 << least(j.attempts, 7)))) end,
      lease_id = null, lease_until = null, last_error = 'sqlstate ' || code,
      finished_at = case when j.attempts >= h.max_attempts then t end, updated_at = t
      where id = j.id;
    outcome := case when j.attempts >= h.max_attempts then 'failed' else 'retry' end;
  end;
  return outcome;
end;
$$;

-- Single-transaction runner for manual runs and tests: claims and runs due
-- jobs in batches for up to about 40 seconds and returns outcome counts.
-- Cron uses the run_jobs procedure below, which commits per job.
create function miyori_cloud.run_due_jobs(quantity integer default 100) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare item record; outcome text; counts jsonb := '{}'::jsonb; started timestamptz := clock_timestamp();
  claimed integer;
begin
  if extract(minute from started) = 7 then perform miyori_cloud.notification_maintenance(); end if;
  loop
    claimed := 0;
    for item in select * from miyori_cloud.claim_jobs(quantity) loop
      claimed := claimed + 1;
      outcome := miyori_cloud.execute_job(item.id, item.lease_id);
      counts := jsonb_set(counts, array[outcome], to_jsonb(coalesce((counts->>outcome)::int, 0) + 1));
    end loop;
    exit when claimed < quantity or clock_timestamp() - started > interval '40 seconds';
  end loop;
  return counts;
end;
$$;

-- Cron entry point. Commits after each claim and each job, so leases are
-- visible to other workers, a failure loses at most one job's progress, and
-- no job lock is held while another job waits for a couple lock.
-- No SECURITY DEFINER or SET clause: Postgres forbids COMMIT in such procedures.
-- Every name is schema-qualified and only the owner (cron) may call it.
create procedure miyori_cloud.run_jobs(quantity integer default 50)
language plpgsql as $$
declare item record; ids uuid[]; leases uuid[]; started timestamptz := clock_timestamp();
begin
  if extract(minute from started) = 7 then perform miyori_cloud.notification_maintenance(); commit; end if;
  loop
    select coalesce(array_agg(c.id), '{}'), coalesce(array_agg(c.lease_id), '{}') into ids, leases
      from miyori_cloud.claim_jobs(quantity) c;
    commit;
    for i in 1..coalesce(array_length(ids, 1), 0) loop
      perform miyori_cloud.execute_job(ids[i], leases[i]);
      commit;
    end loop;
    exit when coalesce(array_length(ids, 1), 0) < quantity or clock_timestamp() - started > interval '40 seconds';
  end loop;
end;
$$;

-- Aggregates only.
create function miyori_cloud.job_health() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'pending', count(*) filter (where status = 'pending'),
    'due', count(*) filter (where status = 'pending' and due_at <= now()),
    'lag_seconds', coalesce(floor(extract(epoch from now() - min(due_at)
      filter (where status = 'pending' and due_at <= now()))), 0),
    'running', count(*) filter (where status = 'running'),
    'expired_leases', count(*) filter (where status = 'running' and lease_until <= now()),
    'retrying', count(*) filter (where status = 'pending' and attempts > 0),
    'failed_24h', count(*) filter (where status = 'failed' and updated_at > now() - interval '24 hours'),
    'by_kind', coalesce((select jsonb_object_agg(k.kind, k.n) from (select s.kind, count(*) as n
      from miyori_cloud.scheduled_jobs s where s.status = 'pending' and s.due_at <= now()
      group by s.kind) k), '{}'::jsonb))
  from miyori_cloud.scheduled_jobs;
$$;

-- 6. Job kinds -------------------------------------------------------------------------

-- content_release: enqueued by the sealed-records migration with the author
-- as account and payload {record, kind} when a letter or capsule unlocks. A
-- letter notifies the other active member; a capsule notifies both. The
-- notice is generic and its event key is the job id.
create function miyori_cloud.job_content_release(job miyori_cloud.scheduled_jobs) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare entity uuid; subject text := job.payload->>'kind'; member record;
begin
  if job.couple_id is null or coalesce(job.payload->>'record', '') !~
      '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    or subject is null or subject not in ('letter', 'capsule', 'gift', 'message') then
    return jsonb_build_object('status', 'cancelled', 'reason', 'invalid_payload');
  end if;
  entity := (job.payload->>'record')::uuid;
  for member in select m.account_id from miyori_cloud.members m
    where m.couple_id = job.couple_id and m.left_at is null
      and (subject = 'capsule' or m.account_id is distinct from job.account_id) loop
    perform miyori_cloud.add_notice(job.couple_id, member.account_id, 'content_released', entity,
      md5(job.id::text || ':' || job.due_at::text)::uuid, subject);
  end loop;
  return jsonb_build_object('status', 'done');
end;
$$;

-- The anniversary of start in year: Feb 29 falls on Feb 28 in other years,
-- matching the app's On This Day rule.
create function miyori_cloud.anniversary_in(start date, year integer) returns date
language sql immutable strict set search_path = '' as $$
  select make_date(year, extract(month from start)::int,
    least(extract(day from start)::int,
      extract(day from (make_date(year, extract(month from start)::int, 1) + interval '1 month'
        - interval '1 day'))::int));
$$;

-- 09:00 on day in zone (a wall time that exists on every DST transition day).
create function miyori_cloud.anniversary_at(day date, zone text) returns timestamptz
language sql stable strict set search_path = '' as $$
  select (day + time '09:00') at time zone zone;
$$;

-- The next anniversary day whose 09:00 local time is after the instant.
create function miyori_cloud.next_anniversary(start date, zone text, after timestamptz) returns date
language plpgsql stable strict set search_path = '' as $$
declare year integer := extract(year from timezone(zone, after))::int; candidate date;
begin
  for offset_year in 0..2 loop
    candidate := miyori_cloud.anniversary_in(start, year + offset_year);
    if candidate > start and miyori_cloud.anniversary_at(candidate, zone) > after then
      return candidate;
    end if;
  end loop;
  return null;
end;
$$;

-- (Re)enqueues the anniversary job of every active member of room, or cancels
-- them when the shared relationship date is missing or the couple is not paired.
create function miyori_cloud.schedule_anniversaries(room uuid, only_account uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
declare start date; member record; zone text; next_day date;
begin
  select (r.payload->>'date')::date into start from miyori_cloud.records r
    where r.couple_id = room and r.id = room and r.kind = 'counter' and not r.deleted;
  for member in select m.account_id from miyori_cloud.members m
      join miyori_cloud.couples c on c.id = m.couple_id
      where m.couple_id = room and m.left_at is null and c.closed_at is null
        and (only_account is null or m.account_id = only_account) loop
    -- A due occurrence still waiting for the runner is kept for catch-up.
    if only_account is not null and exists(select 1 from miyori_cloud.scheduled_jobs s
        where s.couple_id = room and s.kind = 'anniversary' and s.dedupe = 'anniversary:' || member.account_id::text
          and s.status = 'pending' and s.due_at <= now()) then
      continue;
    end if;
    if start is null or (select count(*) from miyori_cloud.members m2
        where m2.couple_id = room and m2.left_at is null) <> 2 then
      perform miyori_cloud.cancel_job(room, 'anniversary', 'anniversary:' || member.account_id::text);
      continue;
    end if;
    select coalesce(p.quiet_zone, 'UTC') into zone from (select 1) one
      left join miyori_cloud.notification_preferences p on p.account_id = member.account_id;
    next_day := miyori_cloud.next_anniversary(start, zone, statement_timestamp());
    perform miyori_cloud.schedule_job(room, member.account_id, 'anniversary',
      'anniversary:' || member.account_id::text, miyori_cloud.anniversary_at(next_day, zone), zone,
      jsonb_build_object('day', next_day));
  end loop;
end;
$$;

create function miyori_cloud.job_anniversary(job miyori_cloud.scheduled_jobs) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare start date; zone text; day date; next_day date;
begin
  if job.account_id is null or (select count(*) from miyori_cloud.members m
      where m.couple_id = job.couple_id and m.left_at is null) <> 2 then
    return jsonb_build_object('status', 'cancelled', 'reason', 'not_paired');
  end if;
  select (r.payload->>'date')::date into start from miyori_cloud.records r
    where r.couple_id = job.couple_id and r.id = job.couple_id and r.kind = 'counter' and not r.deleted;
  if start is null then return jsonb_build_object('status', 'cancelled', 'reason', 'no_date'); end if;
  select coalesce(p.quiet_zone, job.time_zone, 'UTC') into zone from (select 1) one
    left join miyori_cloud.notification_preferences p on p.account_id = job.account_id;
  day := case when job.payload->>'day' ~ '^\d{4}-\d{2}-\d{2}$' then (job.payload->>'day')::date end;
  -- Notify only for a current date that is not more than 36 hours late. A
  -- changed date or a long outage skips to the next occurrence.
  if day is not null and day = miyori_cloud.anniversary_in(start, extract(year from day)::int) and day > start
    and clock_timestamp() - job.due_at < interval '36 hours' then
    perform miyori_cloud.add_notice(job.couple_id, job.account_id, 'anniversary', null,
      md5(job.couple_id::text || ':' || job.account_id::text || ':' || day::text)::uuid, null);
  end if;
  next_day := miyori_cloud.next_anniversary(start, zone, greatest(clock_timestamp(), job.due_at,
    case when day is not null then miyori_cloud.anniversary_at(day, zone) end));
  return jsonb_build_object('status', 'reschedule', 'due_at', miyori_cloud.anniversary_at(next_day, zone),
    'time_zone', zone, 'payload', jsonb_build_object('day', next_day));
end;
$$;

insert into miyori_cloud.job_handlers(kind, handler) values
  ('content_release', 'miyori_cloud.job_content_release(miyori_cloud.scheduled_jobs)'),
  ('anniversary', 'miyori_cloud.job_anniversary(miyori_cloud.scheduled_jobs)');

create function miyori_cloud.anniversary_on_counter() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform miyori_cloud.schedule_anniversaries(new.couple_id);
  return null;
end;
$$;
create trigger miyori_anniversary_on_counter after insert or update on miyori_cloud.records
  for each row when (new.kind = 'counter') execute function miyori_cloud.anniversary_on_counter();

create function miyori_cloud.anniversary_on_member() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.left_at is null then perform miyori_cloud.schedule_anniversaries(new.couple_id); end if;
  return null;
end;
$$;
create trigger miyori_anniversary_on_member after insert on miyori_cloud.members
  for each row execute function miyori_cloud.anniversary_on_member();

-- A time-zone change moves the account's pending anniversary jobs.
create function miyori_cloud.anniversary_on_zone() returns trigger
language plpgsql security definer set search_path = '' as $$
declare room uuid;
begin
  if tg_op = 'UPDATE' and new.quiet_zone is not distinct from old.quiet_zone then return null; end if;
  for room in select m.couple_id from miyori_cloud.members m
    where m.account_id = new.account_id and m.left_at is null loop
    perform miyori_cloud.schedule_anniversaries(room, new.account_id);
  end loop;
  return null;
end;
$$;
create trigger miyori_anniversary_on_zone after insert or update on miyori_cloud.notification_preferences
  for each row execute function miyori_cloud.anniversary_on_zone();

-- 7. Further event coverage ------------------------------------------------------------

-- Photobooth progress: a partner marked their frames ready, or the print was
-- approved by both. Recorded once per session revision.
create function miyori_cloud.notify_booth_progress() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.state = 'completed' and old.state <> 'completed' then
    perform miyori_cloud.notify_partner(new.couple_id,
      coalesce(auth.uid(), '00000000-0000-0000-0000-000000000000'::uuid), 'booth_completed', new.id,
      md5(new.id::text || ':completed')::uuid);
  elsif new.state in ('shooting', 'review') and new.host_ready and not old.host_ready then
    perform miyori_cloud.notify_partner(new.couple_id, new.host_id, 'booth_progress', new.id,
      md5(new.id::text || ':ready:' || new.revision::text || ':host')::uuid);
  elsif new.state in ('shooting', 'review') and new.guest_ready and not old.guest_ready then
    perform miyori_cloud.notify_partner(new.couple_id,
      (select m.account_id from miyori_cloud.members m where m.couple_id = new.couple_id
        and m.account_id <> new.host_id and m.left_at is null limit 1),
      'booth_progress', new.id, md5(new.id::text || ':ready:' || new.revision::text || ':guest')::uuid);
  end if;
  return null;
end;
$$;
create trigger miyori_booth_progress after update on miyori_cloud.booth_sessions
  for each row execute function miyori_cloud.notify_booth_progress();

-- Security: a shared space closed (partner left, unpaired or account deleted).
-- Recorded on the account, since the couple is no longer readable. Pending
-- jobs of the couple are cancelled.
create function miyori_cloud.notify_couple_closed() returns trigger
language plpgsql security definer set search_path = '' as $$
declare member record;
begin
  if old.closed_at is null and new.closed_at is not null then
    for member in select m.account_id from miyori_cloud.members m
      where m.couple_id = new.id and m.account_id is distinct from auth.uid()
        and (m.left_at is null or m.left_at >= new.closed_at)
        and (select count(*) from miyori_cloud.members a where a.couple_id = new.id) = 2 loop
      perform miyori_cloud.add_notice(null, member.account_id, 'security_couple_closed', null, new.id, null);
    end loop;
    update miyori_cloud.scheduled_jobs set status = 'cancelled', lease_id = null, lease_until = null,
      last_error = 'couple_closed', finished_at = now(), updated_at = now()
      where couple_id = new.id and status in ('pending', 'running');
  end if;
  return null;
end;
$$;
create trigger miyori_couple_closed_notice after update of closed_at on miyori_cloud.couples
  for each row execute function miyori_cloud.notify_couple_closed();

-- Security: a new sign-in while another session is active. Failures never
-- block Auth.
-- The trigger only enqueues a job (one indexed insert); the job runner
-- creates the notice and push with retries. The notice event key is derived
-- from the session id and does not reveal it.
create function miyori_cloud.notify_sign_in() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  begin
    if exists(select 1 from auth.sessions s where s.user_id = new.user_id and s.id <> new.id
        and (s.not_after is null or s.not_after > statement_timestamp())) then
      perform miyori_cloud.schedule_job(null, new.user_id, 'security_sign_in', 'sign-in:' || new.id::text,
        statement_timestamp());
    end if;
  exception when others then
    null;
  end;
  return null;
end;
$$;

create function miyori_cloud.job_security_sign_in(job miyori_cloud.scheduled_jobs) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if job.account_id is null or job.dedupe !~ '^sign-in:' then
    return jsonb_build_object('status', 'cancelled', 'reason', 'invalid_payload');
  end if;
  perform miyori_cloud.add_notice(null, job.account_id, 'security_sign_in', null,
    md5('miyori-sign-in:' || job.dedupe)::uuid, null);
  return jsonb_build_object('status', 'done');
end;
$$;
insert into miyori_cloud.job_handlers(kind, handler, needs_member) values
  ('security_sign_in', 'miyori_cloud.job_security_sign_in(miyori_cloud.scheduled_jobs)', false);
create trigger miyori_sign_in_notice after insert on auth.sessions
  for each row execute function miyori_cloud.notify_sign_in();

-- 8. Permissions ------------------------------------------------------------------------

revoke all on function miyori_cloud.notice_fill(), miyori_cloud.enqueue_push(uuid,uuid),
  miyori_cloud.add_notice(uuid,uuid,text,uuid,uuid,text),
  miyori_cloud.notice_visible(miyori_cloud.notifications,uuid), miyori_cloud.unread_notices(uuid),
  miyori_cloud.push_gate(uuid,uuid,text,timestamptz,uuid,timestamptz),
  miyori_cloud.notification_health(), miyori_cloud.notification_maintenance(),
  miyori_cloud.cancel_job(uuid,text,text), miyori_cloud.claim_jobs(integer,interval),
  miyori_cloud.execute_job(uuid,uuid), miyori_cloud.run_due_jobs(integer), miyori_cloud.job_health(),
  miyori_cloud.job_content_release(miyori_cloud.scheduled_jobs),
  miyori_cloud.anniversary_in(date,integer), miyori_cloud.anniversary_at(date,text),
  miyori_cloud.next_anniversary(date,text,timestamptz), miyori_cloud.schedule_anniversaries(uuid,uuid),
  miyori_cloud.schedule_job(uuid,uuid,text,text,timestamptz,text,jsonb),
  miyori_cloud.job_security_sign_in(miyori_cloud.scheduled_jobs),
  miyori_cloud.job_anniversary(miyori_cloud.scheduled_jobs), miyori_cloud.anniversary_on_counter(),
  miyori_cloud.anniversary_on_member(), miyori_cloud.anniversary_on_zone(),
  miyori_cloud.notify_booth_progress(), miyori_cloud.notify_couple_closed(), miyori_cloud.notify_sign_in()
  from public, anon, authenticated;
revoke all on procedure miyori_cloud.run_jobs(integer) from public, anon, authenticated;
revoke all on function public.miyori_v3_notification_settings(),
  public.miyori_v3_set_notification_settings(text[],text,time,time,text),
  public.miyori_v3_notices(uuid,timestamptz,uuid,integer), public.miyori_v3_notice_summary(uuid),
  public.miyori_v3_read_notices(uuid,uuid[],timestamptz),
  public.miyori_v3_inbox(uuid,timestamptz,uuid,integer),
  public.miyori_v3_claim_push(integer), public.miyori_v3_authorize_push(uuid,uuid,uuid),
  public.miyori_v3_authorize_push_payload(uuid,uuid,uuid), public.miyori_v3_finish_push(uuid,uuid,uuid,text)
  from public, anon, authenticated;
grant execute on function public.miyori_v3_notification_settings(),
  public.miyori_v3_set_notification_settings(text[],text,time,time,text),
  public.miyori_v3_notices(uuid,timestamptz,uuid,integer), public.miyori_v3_notice_summary(uuid),
  public.miyori_v3_read_notices(uuid,uuid[],timestamptz),
  public.miyori_v3_inbox(uuid,timestamptz,uuid,integer)
  to authenticated;
grant execute on function public.miyori_v3_claim_push(integer), public.miyori_v3_authorize_push(uuid,uuid,uuid),
  public.miyori_v3_authorize_push_payload(uuid,uuid,uuid), public.miyori_v3_finish_push(uuid,uuid,uuid,text)
  to service_role;
-- notification_health() and job_health() stay private: the admin migration
-- reads them through its own security definer functions.
