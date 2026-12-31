-- Miyori Plus Lifetime from the Microsoft Store (the Windows app).
--
-- Only Lifetime is sold there. Microsoft answers questions about a person's
-- purchases only with a Store ID key made on their PC, so the periodic
-- reconciliation leaves these purchases out; the app sends a new key when it
-- opens, which also brings refunds here.
alter table miyori_cloud.store_purchases drop constraint store_purchases_platform_check;
alter table miyori_cloud.store_purchases add constraint store_purchases_platform_check
  check (platform in ('google', 'apple', 'microsoft'));

create or replace function miyori_cloud.valid_purchase_input(store text, key_hex text, product text, purchase_plan text,
  purchase_state text, env text, expiry timestamptz) returns void
language plpgsql immutable set search_path = '' as $$
begin
  if store is null or store not in ('google', 'apple', 'microsoft')
    or key_hex is null or key_hex !~ '^[0-9a-f]{64}$'
    or product is null or product !~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,149}$'
    or purchase_plan is null or purchase_plan not in ('monthly', 'lifetime')
    or purchase_state is null
    or purchase_state not in ('pending', 'active', 'grace', 'on_hold', 'paused', 'expired', 'revoked')
    or env is null or env not in ('production', 'sandbox')
    or (store = 'microsoft' and purchase_plan <> 'lifetime')
    or (purchase_plan = 'lifetime' and expiry is not null) then
    raise exception 'Invalid purchase' using errcode = '22023';
  end if;
end;
$$;

create or replace function public.miyori_v3_billing_due(quantity integer default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t timestamptz := statement_timestamp(); items jsonb;
begin
  if quantity is null or quantity not between 1 and 50 then
    raise exception 'Invalid batch' using errcode = '22023';
  end if;
  delete from miyori_cloud.store_notifications where received_at < t - interval '60 days';
  with due as (
    select p.id from miyori_cloud.store_purchases p
    where p.platform <> 'microsoft'
      and p.state in ('pending', 'active', 'grace', 'on_hold', 'paused')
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
