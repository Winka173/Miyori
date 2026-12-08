alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_check
  check (kind in ('event','goal','milestone','counter'));
alter table miyori_cloud.records add constraint miyori_shared_counter_identity
  check (kind <> 'counter' or (id = couple_id and not deleted));

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_text_plan;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare day text;
begin
  if kind <> 'counter' then return miyori_cloud.valid_text_plan(payload,kind); end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or payload->'title' is distinct from '"Relationship start date"'::jsonb
    or jsonb_typeof(payload->'date') is distinct from 'string'
    or payload - array['title','date'] <> '{}'::jsonb then return false;
  end if;
  day := payload->>'date';
  return day ~ '^\d{4}-\d{2}-\d{2}$' and day::date between date '1900-01-01'
    and (statement_timestamp() at time zone 'Pacific/Kiritimati')::date;
exception when datetime_field_overflow or invalid_datetime_format then
  return false;
end;
$$;

create function miyori_cloud.guard_shared_counter() returns trigger
language plpgsql set search_path = '' as $$
begin
  perform miyori_cloud.assert_paired(new.couple_id,miyori_cloud.account());
  return new;
end;
$$;

create trigger miyori_guard_shared_counter before insert or update on miyori_cloud.records
  for each row when (new.kind = 'counter') execute function miyori_cloud.guard_shared_counter();

revoke all on function miyori_cloud.valid_plan(jsonb,text),miyori_cloud.guard_shared_counter()
  from public,anon,authenticated;
