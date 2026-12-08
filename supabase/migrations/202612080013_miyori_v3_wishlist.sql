alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_check
  check (kind in ('event','goal','milestone','counter','wishlist'));

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_plan_or_counter;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare key text; value jsonb;
begin
  if kind <> 'wishlist' then return miyori_cloud.valid_plan_or_counter(payload,kind); end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or octet_length(payload::text) > 32768
    or jsonb_typeof(payload -> 'title') is distinct from 'string'
    or length(trim(payload ->> 'title')) not between 1 and 170
  then return false; end if;
  for key,value in select * from jsonb_each(payload) loop
    if jsonb_typeof(value) <> 'string' then return false; end if;
    case key
      when 'title' then null;
      when 'body' then if length(value #>> '{}') > 12000 then return false; end if;
      when 'budget' then if length(value #>> '{}') > 120 then return false; end if;
      when 'link' then
        if length(value #>> '{}') > 2048 or
          (value #>> '{}' <> '' and value #>> '{}' !~ '^https://[^[:space:]@/]+(/[^[:space:]]*|[?#][^[:space:]]*|)$')
        then return false; end if;
      when 'priority' then
        if value #>> '{}' not in ('Low','Normal','High') then return false; end if;
      when 'status' then
        if value #>> '{}' not in ('Idea','Reserved for later','Bought','Given') then return false; end if;
      else return false;
    end case;
  end loop;
  return true;
end;
$$;

revoke all on function miyori_cloud.valid_plan(jsonb,text) from public,anon,authenticated;
