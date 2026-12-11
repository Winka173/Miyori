-- Pre-existing grants have no owner-approved factor. They stay inactive until
-- the owner binds each grant to a specific verified authenticator.
alter table miyori_cloud.admins add column totp_factor_id uuid;

create function miyori_cloud.admins_require_verified_totp() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not exists (
    select 1 from auth.mfa_factors f
    where f.id = new.totp_factor_id and f.user_id = new.account_id
      and f.factor_type = 'totp' and f.status = 'verified'
  ) then
    raise exception 'Admin grants require a verified TOTP factor for this account' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function miyori_cloud.admins_require_verified_totp() from public, anon, authenticated;

create trigger miyori_admins_verified_totp before insert or update of account_id, totp_factor_id
  on miyori_cloud.admins for each row execute function miyori_cloud.admins_require_verified_totp();

create or replace function miyori_cloud.admin(needs text default 'viewer') returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := auth.uid(); granted text;
begin
  if uid is null or coalesce(auth.jwt()->>'aal', '') <> 'aal2' or not public.miyori_v3_session_active()
    or not exists (
      select 1 from jsonb_array_elements(coalesce(auth.jwt()->'amr', '[]'::jsonb)) method
      where method->>'method' = 'totp'
        and (method->>'timestamp')::bigint >= extract(epoch from statement_timestamp() - interval '12 hours'))
  then
    raise exception 'Admin access denied' using errcode = '42501';
  end if;

  -- Supabase Auth records the factor used for MFA on the session row. Check it
  -- alongside the JWT so a stale token cannot authorize a downgraded session.
  select a.role into granted
  from miyori_cloud.admins a
  join auth.mfa_factors f on f.id = a.totp_factor_id and f.user_id = a.account_id
  join auth.sessions s on s.factor_id = f.id and s.user_id = a.account_id
  where a.account_id = uid and s.id = nullif(auth.jwt()->>'session_id', '')::uuid
    and s.aal = 'aal2' and f.factor_type = 'totp' and f.status = 'verified';
  if granted is null or (needs = 'operator' and granted <> 'operator') then
    raise exception 'Admin access denied' using errcode = '42501';
  end if;
  return uid;
end;
$$;
