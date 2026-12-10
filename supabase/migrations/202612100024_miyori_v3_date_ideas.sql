-- Date Planner: custom date ideas and the shared Date Jar join the cloud plans.
--
-- date_idea mirrors validDateIdea in lib/core/date_ideas.dart: a title, optional
-- notes and price text, and tags chosen from fixed lists (plus the tags older
-- app versions stored). Only ideas the author marks as shared and explicitly
-- publishes reach the server; private ideas have no cloud write path.
--
-- date_jar mirrors validDateJarPick: one pick in the couple's shared jar, with
-- the idea id (a catalog slug or a custom idea UUID) and its title. Either
-- partner can add or remove picks. The bundled catalog itself stays on-device.
--
-- Plan writes keep the existing content-free inbox events, Realtime hints and
-- generic push.

alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_check
  check (kind in ('event','goal','milestone','counter','wishlist','notes','playlist','expense',
    'first_moment','coupon','partner_care','passport','virtual_gift','date_idea','date_jar'));

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_plan_or_gift;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare field text; value jsonb;
begin
  if kind not in ('date_idea','date_jar') then
    return miyori_cloud.valid_plan_or_gift(payload,kind);
  end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or jsonb_typeof(payload->'title') is distinct from 'string'
    or length(payload->>'title') > 170 or length(btrim(payload->>'title')) = 0 then
    return false;
  end if;
  if kind = 'date_jar' then
    return payload - array['title','idea'] = '{}'::jsonb
      and jsonb_typeof(payload->'idea') = 'string'
      and ((payload->>'idea') ~ '^[a-z][a-z0-9-]{0,39}$'
        or (payload->>'idea') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
  end if;
  for field, value in select * from jsonb_each(payload) loop
    if jsonb_typeof(value) <> 'string' then return false; end if;
    if not (case field
      when 'title' then true
      when 'body' then length(value #>> '{}') <= 2000
      when 'cost' then length(value #>> '{}') <= 60
      when 'category' then (value #>> '{}') in ('At home','Outdoors','Food','Creative','Budget-free',
        'Long distance','Rainy day','Adventure','Seasonal')
      when 'budget' then (value #>> '{}') in ('Free','Small budget','Flexible budget')
      when 'duration' then (value #>> '{}') in ('Under an hour','One to two hours','Half a day','A full day')
      when 'setting' then (value #>> '{}') in ('At home','Outdoors','Indoors','Long distance')
      when 'interest' then (value #>> '{}') in ('Food','Creative','Explore','Rest','Conversation')
      when 'weather' then (value #>> '{}') in ('Any weather','Dry weather','Rainy day')
      else false end) then
      return false;
    end if;
  end loop;
  return true;
end;
$$;

revoke all on function miyori_cloud.valid_plan(jsonb,text) from public,anon,authenticated;
