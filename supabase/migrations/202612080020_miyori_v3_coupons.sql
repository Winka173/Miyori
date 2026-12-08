alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_check
  check (kind in ('event','goal','milestone','counter','wishlist','notes','playlist','expense','first_moment','coupon'));

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_plan_or_firsts;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare expiry text;
begin
  if kind <> 'coupon' then return miyori_cloud.valid_plan_or_firsts(payload,kind); end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or payload - array['title','body','expiry','status'] <> '{}'::jsonb
    or exists(select 1 from unnest(array['title','body','expiry','status']) field
      where jsonb_typeof(payload->field) is distinct from 'string')
    or length(payload->>'title') > 100 or trim(payload->>'title') = ''
    or length(payload->>'body') > 800
    or payload->>'status' not in ('available','requested','redeemed','archived')
  then return false; end if;
  expiry := payload->>'expiry';
  return expiry = '' or expiry ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    and expiry::date between date '1900-01-01' and date '2200-12-31';
exception when datetime_field_overflow or invalid_datetime_format then
  return false;
end;
$$;

create function miyori_cloud.coupon_transition() returns trigger
language plpgsql set search_path = '' as $$
declare issuer boolean := auth.uid() = new.account_id;
  after_status text := new.payload->>'status';
  today date := (statement_timestamp() at time zone 'UTC')::date;
  before_status text;
  expires_on date;
begin
  if new.deleted then
    raise exception 'Archive the coupon' using errcode = '42501';
  end if;
  expires_on := nullif(new.payload->>'expiry','')::date;
  if tg_op = 'INSERT' then
    if issuer and after_status = 'available' and (expires_on is null or expires_on >= today)
      and (select count(*) from miyori_cloud.members where couple_id = new.couple_id and left_at is null) = 2
    then return new; end if;
  else
    before_status := old.payload->>'status';
    if (new.payload - 'status') = (old.payload - 'status') and (
      (issuer and after_status = 'archived' and before_status in ('available','requested','redeemed'))
      or ((expires_on is null or expires_on >= today) and (
        (not issuer and before_status = 'available' and after_status = 'requested')
        or (before_status = 'requested' and (
          after_status = 'available' or issuer and after_status = 'redeemed'
        ))
      ))
    ) then return new; end if;
  end if;
  raise exception 'Coupon transition is unavailable' using errcode = '42501';
end;
$$;

create trigger miyori_coupon_transition after insert or update on miyori_cloud.records
for each row when (new.kind = 'coupon') execute function miyori_cloud.coupon_transition();

revoke all on function miyori_cloud.valid_plan(jsonb,text), miyori_cloud.coupon_transition()
from public,anon,authenticated;
