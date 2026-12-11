-- Couple Premium (V3 §14) and storage plans (V3 §9).
--
-- Store purchases are written only by the trusted Edge Functions
-- (verify-miyori-purchase, miyori-store-notifications) after they verified the
-- purchase with Google Play or the App Store. Clients never assign a plan.
--
-- Ownership: a purchase belongs to the account that first proved it. The
-- store reference is unique per platform, so one store purchase can never be
-- claimed by two Miyori accounts, and a later claim from another account gets
-- 'owned_elsewhere'. The partner of the purchaser gets Premium through the
-- current couple membership only; the purchase never moves. Unpairing (or the
-- purchaser deleting the account) ends the grant immediately, because every
-- check joins the live membership.
--
-- The purchase token (Google) or original transaction id (Apple) is stored
-- twice: as a SHA-256 key for uniqueness and as `reference_sealed`, an AES-GCM
-- ciphertext made by the Edge Functions with a secret the database never sees.
-- Reconciliation needs the token to ask the store again.

create table miyori_cloud.store_purchases (
  id uuid primary key default gen_random_uuid(),
  platform text not null check (platform in ('google', 'apple')),
  purchase_key bytea not null check (octet_length(purchase_key) = 32),
  account_id uuid references auth.users(id) on delete set null,
  product_id text not null check (product_id ~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,149}$'),
  plan text not null check (plan in ('monthly', 'lifetime')),
  state text not null
    check (state in ('pending', 'active', 'grace', 'on_hold', 'paused', 'expired', 'revoked')),
  environment text not null check (environment in ('production', 'sandbox')),
  expires_at timestamptz,
  auto_renewing boolean not null default false,
  -- true when the store carried this account id (obfuscatedAccountId or
  -- appAccountToken); false for a first claim of a purchase made without one.
  bound boolean not null,
  reference_sealed text not null
    check (char_length(reference_sealed) between 24 and 4096 and reference_sealed ~ '^[A-Za-z0-9_-]+$'),
  verified_at timestamptz not null default now(),
  -- When the store lookup behind the current state started. Writes from an
  -- older lookup are ignored, so a slow 'active' answer cannot undo a newer
  -- refund or expiry.
  store_checked_at timestamptz not null default now(),
  reconcile_lease timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (platform, purchase_key),
  check (plan = 'monthly' or expires_at is null)
);
create index store_purchases_account on miyori_cloud.store_purchases(account_id) where account_id is not null;
create index store_purchases_due on miyori_cloud.store_purchases(verified_at)
  where state in ('pending', 'active', 'grace', 'on_hold', 'paused');

-- Replay protection for store notifications (Pub/Sub messageId, Apple
-- notificationUUID). A failed or abandoned attempt can be retried; a finished
-- one is never processed twice.
create table miyori_cloud.store_notifications (
  source text not null check (source in ('google', 'apple')),
  notification_id text not null check (notification_id ~ '^[A-Za-z0-9._:-]{1,128}$'),
  status text not null default 'processing' check (status in ('processing', 'done', 'failed')),
  lease uuid,
  received_at timestamptz not null default now(),
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  primary key (source, notification_id)
);
create index store_notifications_age on miyori_cloud.store_notifications(received_at);

-- Bounds how often one account can ask the server to call the stores.
create table miyori_cloud.billing_attempts (
  account_id uuid primary key references auth.users(id) on delete cascade,
  window_started timestamptz not null default now(),
  attempts smallint not null check (attempts between 1 and 30)
);

alter table miyori_cloud.store_purchases enable row level security;
alter table miyori_cloud.store_notifications enable row level security;
alter table miyori_cloud.billing_attempts enable row level security;
revoke all on miyori_cloud.store_purchases, miyori_cloud.store_notifications, miyori_cloud.billing_attempts
  from public, anon, authenticated;

-- A purchase grants Premium while the store says the user is entitled:
-- active, or in a grace period, and not past the entitlement end.
create function miyori_cloud.purchase_grants(p miyori_cloud.store_purchases) returns boolean
language sql stable set search_path = '' as $$
  select p.account_id is not null and p.state in ('active', 'grace')
    and (p.plan = 'lifetime' or p.expires_at > statement_timestamp())
$$;

-- The best granting purchase of one account. Ties prefer the larger storage
-- allowance, then the later end (lifetime first).
create function miyori_cloud.account_purchase(actor uuid) returns miyori_cloud.store_purchases
language sql stable set search_path = '' as $$
  select p.* from miyori_cloud.store_purchases p
  join miyori_cloud.storage_limits l on l.plan = p.plan
  where p.account_id = actor and miyori_cloud.purchase_grants(p)
  order by l.byte_limit desc, p.expires_at desc nulls first, p.id
  limit 1
$$;

-- The current partner in an open couple, or null.
create function miyori_cloud.current_partner(actor uuid) returns uuid
language sql stable set search_path = '' as $$
  select other.account_id
  from miyori_cloud.members me
  join miyori_cloud.couples c on c.id = me.couple_id and c.closed_at is null
  join miyori_cloud.members other on other.couple_id = me.couple_id
    and other.account_id <> me.account_id and other.left_at is null
  where me.account_id = actor and me.left_at is null
  limit 1
$$;

-- Replaces the 0026 placeholder (same signature). Either current member's
-- verified purchase counts; with two, the larger storage allowance wins.
create or replace function miyori_cloud.couple_storage_plan(room uuid) returns text
language sql stable set search_path = '' as $$
  select coalesce((
    select p.plan
    from miyori_cloud.members m
    join miyori_cloud.couples c on c.id = m.couple_id and c.closed_at is null
    join miyori_cloud.store_purchases p on p.account_id = m.account_id
    join miyori_cloud.storage_limits l on l.plan = p.plan
    where m.couple_id = room and m.left_at is null and miyori_cloud.purchase_grants(p)
    order by l.byte_limit desc
    limit 1
  ), 'free')
$$;

create function miyori_cloud.billing_signal(actor uuid) returns void
language sql security definer set search_path = '' as $$
  select realtime.send('{}'::jsonb, 'changed', 'miyori-v3:' || target::text, true)
  from (select actor as target union select miyori_cloud.current_partner(actor)) t
  where target is not null
$$;

create function miyori_cloud.billing_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.account_id is not null and (tg_op = 'INSERT' or old.state is distinct from new.state
    or old.expires_at is distinct from new.expires_at or old.plan is distinct from new.plan) then
    perform miyori_cloud.billing_signal(new.account_id);
  end if;
  return new;
end;
$$;
create trigger miyori_billing_changed after insert or update on miyori_cloud.store_purchases
  for each row execute function miyori_cloud.billing_changed();

create function miyori_cloud.valid_purchase_input(store text, key_hex text, product text, purchase_plan text,
  purchase_state text, env text, expiry timestamptz) returns void
language plpgsql immutable set search_path = '' as $$
begin
  if store is null or store not in ('google', 'apple')
    or key_hex is null or key_hex !~ '^[0-9a-f]{64}$'
    or product is null or product !~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,149}$'
    or purchase_plan is null or purchase_plan not in ('monthly', 'lifetime')
    or purchase_state is null
    or purchase_state not in ('pending', 'active', 'grace', 'on_hold', 'paused', 'expired', 'revoked')
    or env is null or env not in ('production', 'sandbox')
    or (purchase_plan = 'lifetime' and expiry is not null) then
    raise exception 'Invalid purchase' using errcode = '22023';
  end if;
end;
$$;

-- What the signed-in account may use, and why. `source` is 'mine' for the
-- account's own purchase and 'partner' for the couple grant. The partner's
-- purchase details (store, expiry, state) are not exposed.
create function miyori_cloud.entitlement_for(actor uuid) returns jsonb
language plpgsql stable set search_path = '' as $$
declare mine miyori_cloud.store_purchases; latest miyori_cloud.store_purchases;
  partner uuid := miyori_cloud.current_partner(actor); theirs miyori_cloud.store_purchases;
  room uuid; storage_plan text; limits jsonb;
begin
  mine := miyori_cloud.account_purchase(actor);
  if partner is not null then theirs := miyori_cloud.account_purchase(partner); end if;
  select p.* into latest from miyori_cloud.store_purchases p where p.account_id = actor
    order by p.updated_at desc, p.id limit 1;
  select m.couple_id into room from miyori_cloud.members m
    join miyori_cloud.couples c on c.id = m.couple_id and c.closed_at is null
    where m.account_id = actor and m.left_at is null;
  storage_plan := case when room is not null then miyori_cloud.couple_storage_plan(room)
    else coalesce(mine.plan, 'free') end;
  select jsonb_object_agg(l.plan, l.byte_limit) into limits from miyori_cloud.storage_limits l;
  return jsonb_build_object(
    'plan', coalesce(mine.plan, theirs.plan, 'free'),
    'source', case when mine.id is not null then 'mine' when theirs.id is not null then 'partner' end,
    'state', case when mine.id is not null then mine.state when theirs.id is not null then 'active'
      else coalesce(latest.state, 'none') end,
    'expires_at', mine.expires_at,
    'renewing', coalesce(mine.auto_renewing, false),
    'own_state', coalesce(latest.state, 'none'),
    'own_plan', latest.plan,
    'storage', jsonb_build_object('plan', storage_plan,
      'limit', (select byte_limit from miyori_cloud.storage_limits where plan = storage_plan),
      'used', case when room is null then 0 else miyori_cloud.couple_storage_used(room) end),
    'limits', limits,
    'checked_at', statement_timestamp());
end;
$$;

create function public.miyori_v3_billing_entitlement() returns jsonb
language sql stable security definer set search_path = '' as $$
  select miyori_cloud.entitlement_for(miyori_cloud.account())
$$;

-- Called by verify-miyori-purchase with the caller's own token. It confirms an
-- active, MFA-satisfied session and throttles store lookups per account
-- (null after 20 checks in 10 minutes).
create function public.miyori_v3_billing_verify_begin() returns uuid
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); used smallint;
begin
  insert into miyori_cloud.billing_attempts(account_id, attempts) values (actor, 1)
  on conflict (account_id) do update set
    attempts = case when miyori_cloud.billing_attempts.window_started < statement_timestamp() - interval '10 minutes'
      then 1 else least(miyori_cloud.billing_attempts.attempts + 1, 30) end,
    window_started = case when miyori_cloud.billing_attempts.window_started < statement_timestamp() - interval '10 minutes'
      then statement_timestamp() else miyori_cloud.billing_attempts.window_started end
  returning attempts into used;
  return case when used > 20 then null else actor end;
end;
$$;

-- The one write path for store answers. `observed` is when the store lookup
-- started; `linked_hex` is the purchase this one replaces (Play
-- linkedPurchaseToken on upgrade, downgrade or resubscribe).
--   claiming: the verify function, for `actor`. Never moves a purchase between
--     accounts, and a replacement of another account's purchase is rejected.
--   not claiming: notifications and reconciliation. Only changes store state;
--     creates a purchase only for the owner of the purchase it replaces, or
--     else for an existing account the store itself names (`actor` from
--     obfuscatedAccountId / appAccountToken).
-- A refunded or revoked Lifetime stays revoked (a reversed refund needs
-- operator action). Returns owned_elsewhere, stale, recorded, unknown.
create function miyori_cloud.store_write(actor uuid, claiming boolean, store text, key_hex text,
  product text, purchase_plan text, purchase_state text, env text, expiry timestamptz, renewing boolean,
  is_bound boolean, sealed text, observed timestamptz, linked_hex text) returns text
language plpgsql security definer set search_path = '' as $$
declare existing miyori_cloud.store_purchases; replaced miyori_cloud.store_purchases;
  digest bytea; owner uuid := actor; next_state text := purchase_state;
begin
  perform miyori_cloud.valid_purchase_input(store, key_hex, product, purchase_plan, purchase_state, env, expiry);
  if renewing is null or claiming is null or observed is null
    or observed > statement_timestamp() + interval '1 minute'
    or observed < statement_timestamp() - interval '1 hour'
    or (linked_hex is not null and (linked_hex !~ '^[0-9a-f]{64}$' or linked_hex = key_hex))
    or (claiming and (actor is null or is_bound is null or sealed is null)) then
    raise exception 'Invalid purchase' using errcode = '22023';
  end if;
  digest := decode(key_hex, 'hex');
  -- Lock both purchases in a fixed order.
  perform pg_advisory_xact_lock(hashtextextended(store || ':' || k, 51477))
    from unnest(array[key_hex, linked_hex]) k where k is not null order by k;
  select p.* into existing from miyori_cloud.store_purchases p
    where p.platform = store and p.purchase_key = digest for update;
  if linked_hex is not null then
    select p.* into replaced from miyori_cloud.store_purchases p
      where p.platform = store and p.purchase_key = decode(linked_hex, 'hex') for update;
  end if;
  if existing.id is not null then
    owner := existing.account_id;
  elsif replaced.id is not null then
    if not claiming and actor is not null and actor is distinct from replaced.account_id then
      return 'unknown';
    end if;
    owner := replaced.account_id;
  end if;
  if claiming and owner is distinct from actor then
    return 'owned_elsewhere';
  end if;
  if existing.id is null and (owner is null or sealed is null
    or not exists (select 1 from auth.users u where u.id = owner)) then
    return 'unknown';
  end if;
  if existing.id is not null and observed < existing.store_checked_at then
    return 'stale';
  end if;
  if existing.plan = 'lifetime' and existing.state = 'revoked' then
    next_state := 'revoked';
  end if;
  if existing.id is not null then
    update miyori_cloud.store_purchases p set product_id = product, plan = purchase_plan,
      state = next_state, environment = env, expires_at = expiry, auto_renewing = renewing,
      bound = p.bound or coalesce(is_bound, false), reference_sealed = coalesce(sealed, p.reference_sealed),
      verified_at = statement_timestamp(), store_checked_at = observed, reconcile_lease = null,
      updated_at = statement_timestamp()
    where p.id = existing.id;
  else
    insert into miyori_cloud.store_purchases(platform, purchase_key, account_id, product_id, plan, state,
      environment, expires_at, auto_renewing, bound, reference_sealed, store_checked_at)
    values (store, digest, owner, product, purchase_plan, next_state, env, expiry, renewing,
      case when claiming then is_bound else true end, sealed, observed);
  end if;
  -- The replaced purchase no longer grants anything.
  if replaced.id is not null and replaced.account_id is not distinct from owner
    and replaced.state not in ('expired', 'revoked') then
    update miyori_cloud.store_purchases p set state = 'expired', auto_renewing = false,
      updated_at = statement_timestamp()
    where p.id = replaced.id;
  end if;
  return 'recorded';
end;
$$;

-- Verify function: records a purchase verified for `actor`.
create function public.miyori_v3_billing_claim(actor uuid, store text, key_hex text, product text,
  purchase_plan text, purchase_state text, env text, expiry timestamptz, renewing boolean,
  is_bound boolean, sealed text, observed timestamptz, linked_hex text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare outcome text;
begin
  outcome := miyori_cloud.store_write(actor, true, store, key_hex, product, purchase_plan, purchase_state,
    env, expiry, renewing, is_bound, sealed, observed, linked_hex);
  if outcome <> 'recorded' and outcome <> 'stale' then
    return jsonb_build_object('status', outcome);
  end if;
  return jsonb_build_object('status', 'recorded', 'entitlement', miyori_cloud.entitlement_for(actor));
end;
$$;

-- Notifications and reconciliation: applies a fresh store answer.
-- Returns recorded, stale or unknown.
create function public.miyori_v3_billing_update(store text, key_hex text, product text,
  purchase_plan text, purchase_state text, env text, expiry timestamptz, renewing boolean,
  observed timestamptz, owner uuid default null, sealed text default null, linked_hex text default null)
returns text language sql security definer set search_path = '' as $$
  select miyori_cloud.store_write(owner, false, store, key_hex, product, purchase_plan, purchase_state,
    env, expiry, renewing, null, sealed, observed, linked_hex)
$$;

-- Product id of a known purchase (Google voided notifications carry no SKU).
create function public.miyori_v3_billing_product(store text, key_hex text) returns text
language sql stable security definer set search_path = '' as $$
  select p.product_id from miyori_cloud.store_purchases p
  where p.platform = store and key_hex ~ '^[0-9a-f]{64}$' and p.purchase_key = decode(key_hex, 'hex')
$$;

-- Purchases to re-verify with the store: subscriptions every 12 hours (6 while
-- in grace, on hold or pending, and right after the paid period ends) and
-- Lifetime purchases weekly, to catch a missed refund or revocation. Claimed
-- rows are leased for 10 minutes so overlapping runs do not repeat work.
-- Also prunes finished notification ids after 60 days.
create function public.miyori_v3_billing_due(quantity integer default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t timestamptz := statement_timestamp(); items jsonb;
begin
  if quantity is null or quantity not between 1 and 50 then
    raise exception 'Invalid batch' using errcode = '22023';
  end if;
  delete from miyori_cloud.store_notifications where received_at < t - interval '60 days';
  with due as (
    select p.id from miyori_cloud.store_purchases p
    where p.state in ('pending', 'active', 'grace', 'on_hold', 'paused')
      and (p.reconcile_lease is null or p.reconcile_lease < t)
      and (
        (p.plan = 'lifetime' and p.verified_at < t - interval '7 days')
        or (p.plan = 'monthly' and p.verified_at < t - interval '12 hours')
        or (p.plan = 'monthly' and p.state in ('pending', 'grace', 'on_hold', 'paused')
          and p.verified_at < t - interval '6 hours')
        or (p.plan = 'monthly' and p.expires_at < t and p.verified_at < p.expires_at)
      )
    order by p.verified_at, p.id
    limit quantity
    for update skip locked
  ), leased as (
    update miyori_cloud.store_purchases p set reconcile_lease = t + interval '10 minutes'
    from due where p.id = due.id
    returning p.platform, p.product_id, p.plan, p.environment, p.reference_sealed,
      encode(p.purchase_key, 'hex') as key_hex
  )
  select coalesce(jsonb_agg(to_jsonb(l)), '[]'::jsonb) into items from leased l;
  return items;
end;
$$;

-- Defers a purchase the store could not answer for one hour, so one failing
-- purchase cannot starve the rest of the batch.
create function public.miyori_v3_billing_release(store text, key_hex text) returns void
language sql security definer set search_path = '' as $$
  update miyori_cloud.store_purchases p set reconcile_lease = statement_timestamp() + interval '1 hour'
  where p.platform = store and key_hex ~ '^[0-9a-f]{64}$' and p.purchase_key = decode(key_hex, 'hex')
$$;

-- Claims a notification for processing. Answers {state: claimed, lease},
-- {state: done} (already handled: acknowledge) or {state: busy} (another
-- worker holds it: ask the store to retry later). A failed attempt, or one
-- abandoned for five minutes, can be claimed again.
create function public.miyori_v3_billing_notification_begin(store text, notification text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare claimed uuid; current_status text;
begin
  if store is null or store not in ('google', 'apple') or notification is null
    or notification !~ '^[A-Za-z0-9._:-]{1,128}$' then
    raise exception 'Invalid notification' using errcode = '22023';
  end if;
  insert into miyori_cloud.store_notifications(source, notification_id, lease)
    values (store, notification, gen_random_uuid())
  on conflict (source, notification_id) do update
    set status = 'processing', started_at = statement_timestamp(), finished_at = null, lease = gen_random_uuid()
    where miyori_cloud.store_notifications.status = 'failed'
      or (miyori_cloud.store_notifications.status = 'processing'
        and miyori_cloud.store_notifications.started_at < statement_timestamp() - interval '5 minutes')
  returning lease into claimed;
  if claimed is not null then
    return jsonb_build_object('state', 'claimed', 'lease', claimed);
  end if;
  select n.status into current_status from miyori_cloud.store_notifications n
    where n.source = store and n.notification_id = notification;
  return jsonb_build_object('state', case when current_status = 'done' then 'done' else 'busy' end);
end;
$$;

create function public.miyori_v3_billing_notification_finish(store text, notification text, attempt uuid,
  succeeded boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  update miyori_cloud.store_notifications set status = case when succeeded then 'done' else 'failed' end,
    finished_at = statement_timestamp(), lease = null
  where source = store and notification_id = notification and status = 'processing' and lease = attempt;
  return found;
end;
$$;

revoke all on function miyori_cloud.purchase_grants(miyori_cloud.store_purchases),
  miyori_cloud.account_purchase(uuid), miyori_cloud.current_partner(uuid),
  miyori_cloud.couple_storage_plan(uuid), miyori_cloud.billing_signal(uuid), miyori_cloud.billing_changed(),
  miyori_cloud.valid_purchase_input(text,text,text,text,text,text,timestamptz),
  miyori_cloud.entitlement_for(uuid),
  miyori_cloud.store_write(uuid,boolean,text,text,text,text,text,text,timestamptz,boolean,boolean,text,timestamptz,text)
  from public, anon, authenticated;
revoke all on function public.miyori_v3_billing_entitlement(), public.miyori_v3_billing_verify_begin(),
  public.miyori_v3_billing_claim(uuid,text,text,text,text,text,text,timestamptz,boolean,boolean,text,timestamptz,text),
  public.miyori_v3_billing_update(text,text,text,text,text,text,timestamptz,boolean,timestamptz,uuid,text,text),
  public.miyori_v3_billing_product(text,text), public.miyori_v3_billing_due(integer),
  public.miyori_v3_billing_release(text,text),
  public.miyori_v3_billing_notification_begin(text,text),
  public.miyori_v3_billing_notification_finish(text,text,uuid,boolean)
  from public, anon, authenticated;
grant execute on function public.miyori_v3_billing_entitlement(), public.miyori_v3_billing_verify_begin()
  to authenticated;
grant execute on function
  public.miyori_v3_billing_claim(uuid,text,text,text,text,text,text,timestamptz,boolean,boolean,text,timestamptz,text),
  public.miyori_v3_billing_update(text,text,text,text,text,text,timestamptz,boolean,timestamptz,uuid,text,text),
  public.miyori_v3_billing_product(text,text), public.miyori_v3_billing_due(integer),
  public.miyori_v3_billing_release(text,text),
  public.miyori_v3_billing_notification_begin(text,text),
  public.miyori_v3_billing_notification_finish(text,text,uuid,boolean)
  to service_role;
