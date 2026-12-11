-- Retain the hash of a replaced Play token even if it has no purchase row.
-- Delayed verification or notifications must not grant access on it again.
create table miyori_cloud.superseded_play_tokens (
  purchase_key bytea primary key check (octet_length(purchase_key) = 32)
);
alter table miyori_cloud.superseded_play_tokens enable row level security;
revoke all on miyori_cloud.superseded_play_tokens from public, anon, authenticated, service_role;

create or replace function miyori_cloud.store_write(actor uuid, claiming boolean, store text, key_hex text,
  product text, purchase_plan text, purchase_state text, env text, expiry timestamptz, renewing boolean,
  is_bound boolean, sealed text, observed timestamptz, linked_hex text) returns text
language plpgsql security definer set search_path = '' as $$
declare existing miyori_cloud.store_purchases; replaced miyori_cloud.store_purchases;
  digest bytea; linked_digest bytea; owner uuid := actor; next_state text := purchase_state;
begin
  perform miyori_cloud.valid_purchase_input(store, key_hex, product, purchase_plan, purchase_state, env, expiry);
  if renewing is null or claiming is null or observed is null
    or observed > statement_timestamp() + interval '1 minute'
    or observed < statement_timestamp() - interval '1 hour'
    or (linked_hex is not null and (store <> 'google' or purchase_plan <> 'monthly'
      or linked_hex !~ '^[0-9a-f]{64}$' or linked_hex = key_hex))
    or (claiming and (actor is null or is_bound is null or sealed is null)) then
    raise exception 'Invalid purchase' using errcode = '22023';
  end if;
  digest := decode(key_hex, 'hex');
  linked_digest := decode(linked_hex, 'hex');
  -- Serialize writes to either token, including keys with no purchase row.
  perform pg_advisory_xact_lock(hashtextextended(store || ':' || k, 51477))
    from unnest(array[key_hex, linked_hex]) k where k is not null order by k;
  select p.* into existing from miyori_cloud.store_purchases p
    where p.platform = store and p.purchase_key = digest for update;
  if linked_digest is not null then
    select p.* into replaced from miyori_cloud.store_purchases p
      where p.platform = store and p.purchase_key = linked_digest for update;
  end if;
  if existing.id is not null then
    owner := existing.account_id;
  elsif not claiming and replaced.account_id is not null then
    if actor is not null and actor is distinct from replaced.account_id then
      return 'unknown';
    end if;
    owner := replaced.account_id;
  end if;
  if claiming and owner is distinct from actor then
    return 'owned_elsewhere';
  end if;
  if replaced.account_id is not null and replaced.account_id is distinct from owner then
    return case when claiming then 'owned_elsewhere' else 'unknown' end;
  end if;
  if store = 'google' and exists (
    select 1 from miyori_cloud.superseded_play_tokens t where t.purchase_key = digest
  ) then
    return case when claiming then 'superseded' else 'unknown' end;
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
  -- Pending payment leaves the previous subscription in place.
  if linked_digest is not null and next_state <> 'pending' then
    insert into miyori_cloud.superseded_play_tokens(purchase_key) values (linked_digest)
    on conflict do nothing;
    if replaced.state not in ('expired', 'revoked') then
      update miyori_cloud.store_purchases p set state = 'expired', auto_renewing = false,
        reconcile_lease = null, updated_at = statement_timestamp()
      where p.id = replaced.id;
    end if;
  end if;
  return 'recorded';
end;
$$;

create or replace function public.miyori_v3_billing_claim(actor uuid, store text, key_hex text, product text,
  purchase_plan text, purchase_state text, env text, expiry timestamptz, renewing boolean,
  is_bound boolean, sealed text, observed timestamptz, linked_hex text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare outcome text;
begin
  outcome := miyori_cloud.store_write(actor, true, store, key_hex, product, purchase_plan, purchase_state,
    env, expiry, renewing, is_bound, sealed, observed, linked_hex);
  if outcome = 'stale' then
    outcome := 'recorded';
  end if;
  if outcome not in ('recorded', 'superseded') then
    return jsonb_build_object('status', outcome);
  end if;
  return jsonb_build_object('status', outcome, 'entitlement', miyori_cloud.entitlement_for(actor));
end;
$$;
