alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_check
  check (kind in ('event','goal','milestone','counter','wishlist','notes','playlist','expense',
    'first_moment','coupon','partner_care','passport'));

create unique index miyori_one_active_care
  on miyori_cloud.records (couple_id,account_id) where kind = 'partner_care' and not deleted;

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_plan_or_coupons;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare field text; item jsonb; civil_day text;
begin
  if kind not in ('partner_care','passport') then
    return miyori_cloud.valid_plan_or_coupons(payload,kind);
  end if;
  if jsonb_typeof(payload) is distinct from 'object' then return false; end if;
  if kind = 'partner_care' then
    if payload->>'title' is distinct from 'About me' or payload - 'title' = '{}'::jsonb then
      return false;
    end if;
    for field,item in select * from jsonb_each(payload - 'title') loop
      if field not in ('food','color','dates','gifts','giving','receiving') or
        jsonb_typeof(item) is distinct from 'string' or
        length(item #>> '{}') > 340 or (item #>> '{}') !~ '[^[:space:]]'
      then return false; end if;
    end loop;
    return true;
  end if;
  if payload - array['title','country','city','date','body','stamp'] <> '{}'::jsonb or
    exists(select 1 from unnest(array['title','country','city','date','body','stamp']) key
      where jsonb_typeof(payload->key) is distinct from 'string') or
    exists(select 1 from unnest(array['title','country','city']) key
      where length(payload->>key) > 120 or payload->>key !~ '[^[:space:]]') or
    length(payload->>'body') > 1800 or
    payload->>'stamp' not in ('Sunrise stamp','Mountain stamp','Blossom stamp','City arch stamp')
  then return false; end if;
  civil_day := payload->>'date';
  return civil_day ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    and civil_day::date between date '1900-01-01' and date '2200-12-31';
exception when datetime_field_overflow or invalid_datetime_format then
  return false;
end;
$$;

create function miyori_cloud.care_owner_only() returns trigger
language plpgsql set search_path = '' as $$
begin
  if auth.uid() is distinct from new.account_id or
    (select count(*) from miyori_cloud.members where couple_id = new.couple_id and left_at is null) <> 2
  then raise exception 'Only the paired profile owner can publish details' using errcode = '42501'; end if;
  return new;
end;
$$;

create trigger miyori_care_owner_only after insert or update on miyori_cloud.records
  for each row when (new.kind = 'partner_care') execute function miyori_cloud.care_owner_only();

revoke all on function miyori_cloud.valid_plan(jsonb,text), miyori_cloud.care_owner_only()
from public,anon,authenticated;
