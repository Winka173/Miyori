alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_check
  check (kind in ('event','goal','milestone','counter','wishlist','notes','playlist','expense','first_moment'));

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_plan_or_expense;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare civil_day text;
begin
  if kind <> 'first_moment' then return miyori_cloud.valid_plan_or_expense(payload,kind); end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or payload - array['title','body','date','firstType'] <> '{}'::jsonb
    or exists(select 1 from unnest(array['title','body','date','firstType']) field
      where jsonb_typeof(payload->field) is distinct from 'string')
    or length(payload->>'title') > 140 or trim(payload->>'title') = ''
    or length(payload->>'body') > 2500
    or payload->>'firstType' not in ('meeting','date','trip','custom')
  then return false; end if;
  civil_day := payload->>'date';
  return civil_day ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    and civil_day::date between date '1900-01-01' and date '2200-12-31';
exception when datetime_field_overflow or invalid_datetime_format then
  return false;
end;
$$;

revoke all on function miyori_cloud.valid_plan(jsonb,text) from public,anon,authenticated;
