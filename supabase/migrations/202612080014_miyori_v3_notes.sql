alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_check
  check (kind in ('event','goal','milestone','counter','wishlist','notes'));

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_plan_or_wishlist;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare key text; value jsonb; item jsonb; ids text[] := array[]::text[];
begin
  if kind <> 'notes' then return miyori_cloud.valid_plan_or_wishlist(payload,kind); end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or octet_length(payload::text) > 32768
    or jsonb_typeof(payload -> 'title') is distinct from 'string'
    or length(trim(payload ->> 'title')) not between 1 and 170
  then return false; end if;
  for key,value in select * from jsonb_each(payload) loop
    case key
      when 'title' then null;
      when 'body' then
        if jsonb_typeof(value) <> 'string' or length(value #>> '{}') > 12000 then return false; end if;
      when 'archived' then
        if jsonb_typeof(value) <> 'boolean' then return false; end if;
      when 'tasks' then
        if jsonb_typeof(value) <> 'array' or jsonb_array_length(value) > 60 then return false; end if;
        for item in select jsonb_array_elements(value) loop
          if jsonb_typeof(item) <> 'object'
            or item - array['id','text','done'] <> '{}'::jsonb
            or jsonb_typeof(item->'id') is distinct from 'string'
            or item->>'id' !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
            or item->>'id' = any(ids)
            or jsonb_typeof(item->'text') is distinct from 'string'
            or length(item->>'text') not between 1 and 260 or trim(item->>'text') = ''
            or position(chr(10) in item->>'text') > 0
            or jsonb_typeof(item->'done') is distinct from 'boolean'
          then return false; end if;
          ids := array_append(ids,item->>'id');
        end loop;
      else return false;
    end case;
  end loop;
  return true;
end;
$$;

revoke all on function miyori_cloud.valid_plan(jsonb,text) from public,anon,authenticated;
