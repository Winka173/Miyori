alter table miyori_cloud.records drop constraint records_kind_check;
alter table miyori_cloud.records add constraint records_kind_check
  check (kind in ('event','goal','milestone','counter','wishlist','notes','playlist'));

alter function miyori_cloud.valid_plan(jsonb,text) rename to valid_plan_or_notes;

create function miyori_cloud.valid_plan(payload jsonb, kind text) returns boolean
language plpgsql stable set search_path = '' as $$
declare track jsonb; track_ids text[] := array[]::text[];
begin
  if kind <> 'playlist' then return miyori_cloud.valid_plan_or_notes(payload,kind); end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or payload - array['title','tracks'] <> '{}'::jsonb
    or octet_length(payload::text) > 32768
    or jsonb_typeof(payload->'title') is distinct from 'string'
    or length(payload->>'title') > 140 or trim(payload->>'title') = ''
    or jsonb_typeof(payload->'tracks') is distinct from 'array'
  then return false; end if;
  if jsonb_array_length(payload->'tracks') > 40 then return false; end if;
  for track in select jsonb_array_elements(payload->'tracks') loop
    if jsonb_typeof(track) is distinct from 'object'
      or track - array['id','title','artist','notes','link'] <> '{}'::jsonb
      or jsonb_typeof(track->'id') is distinct from 'string'
      or track->>'id' !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
      or track->>'id' = any(track_ids)
      or jsonb_typeof(track->'title') is distinct from 'string'
      or length(track->>'title') > 140 or trim(track->>'title') = ''
      or jsonb_typeof(track->'artist') is distinct from 'string'
      or length(track->>'artist') > 140
      or jsonb_typeof(track->'notes') is distinct from 'string'
      or length(track->>'notes') > 220
      or jsonb_typeof(track->'link') is distinct from 'string'
      or length(track->>'link') > 512
      or (track->>'link' <> '' and (
        track->>'link' !~ '^https://[^/@?#[:space:]]+([/?#][^[:space:]]*)?$'
        or (track->>'link') ~ '[[:cntrl:]]'
      ))
    then return false; end if;
    track_ids := array_append(track_ids,track->>'id');
  end loop;
  return true;
end;
$$;

revoke all on function miyori_cloud.valid_plan(jsonb,text) from public,anon,authenticated;
