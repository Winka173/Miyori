-- V3 §12.7 Galaxy, Tree and Avatar sync.
--
-- Four record kinds join the registry from migration 0026. All of them go
-- through miyori_v3_push_plan / miyori_v3_pull_plans, so membership, the
-- revision check, idempotent operation ids, the per-couple record cap, the
-- 32 KB payload cap and the content-free realtime hint stay as they are.
--
-- avatar      One wardrobe look per account in the couple. Only its owner,
--             while paired, may create, change or withdraw it.
-- sky_moment  One approved relationship event (memory, completed adventure,
--             milestone, capsule or reached anniversary) per source id.
--             Append-only: never edited or deleted (no decay). The unique
--             source index removes duplicates when both partners approve the
--             same event. grow = true marks a Tree growth step.
-- sky_star    Colour, style, pin, hidden flag, note, date and name of one
--             star key. Either partner may change it; it is never deleted.
-- galaxy      One per couple: sky, starlight, constellation links and names.
--             Either partner may change it; it is never deleted.
--
-- No score, streak, decay or purchase input exists in any payload. Ids and
-- value lists below mirror lib/ui/wardrobe.dart and lib/core/cloud_sky.dart;
-- a new costume or accessory needs a new migration that replaces the
-- validator.

create function miyori_cloud.avatar_index(value jsonb, size integer) returns boolean
language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(value) = 'number' and value::text ~ '^[0-9]{1,2}$'
    then value::text::integer < size else false end
$$;

create function miyori_cloud.valid_avatar(payload jsonb) returns boolean
language plpgsql stable set search_path = '' as $$
declare field text; item jsonb; label text; ok boolean;
begin
  if octet_length(payload::text) > 32768 then return false; end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or jsonb_typeof(payload->'title') is distinct from 'string'
    or payload->>'title' <> 'Avatar' then
    return false;
  end if;
  for field, item in select * from jsonb_each(payload) loop
    if field = 'title' then continue; end if;
    if field in ('hair','skin','clothes','patternInk') then
      if not miyori_cloud.avatar_index(item, case field
        when 'hair' then 6 when 'skin' then 6 when 'clothes' then 24 else 8 end) then
        return false;
      end if;
      continue;
    end if;
    if jsonb_typeof(item) is distinct from 'string' then return false; end if;
    label := item #>> '{}';
    ok := case field
      when 'pattern' then label = any(array['stripes','pinstripes','diagonal','dots','polka','hearts','stars','gingham','checker',
      'plaid','zigzag','waves','flowers','sparkles'])
      when 'costume' then label = any(array['tee','couple','hoodie','denim','stripes','flannel','polo','sweats','summer','street',
      'bomber','leather','cozy','autumn','campus','overalls','date','winter','western',
      'sailor','beach','surf','resort','bikini','swimsuit','retroswim','poolfloat','hiking',
      'trek','camping','picnic','travel','festival','cycling','garden','safari','rain','ski',
      'pajamas','onesie','robe','lounge','kitchen','party','office','wedding','xmas',
      'halloween','stage','royal','aodai','yukata','hanbok','qipao','kurta','dirndl','kilt',
      'mexico','aloha','ankara','thai','batik','barong','vyshyvanka','sporty','yoga','soccer',
      'tennis','gym','chef','doctor','astronaut'])
      when 'wearHead' then label = any(array['beanie','bucket','beret','cap','sunhat','crown','flowercrown','bunny','cat','bear',
      'santa','witch','party','chef','gradcap','headphones','bow','tiara','frog','strawberry',
      'halo','horns','sprout','sunflower','pearlberet','sailor','chick','aliceband',
      'earwarmer','sheeptowel','pearlband','silkscarf','nonla','kanzashi','hibiscus','tam',
      'fez','chullo','alpine','paperflowers','boater','visor','sweatband','earmuffs',
      'rainhat','cowboy','trapper','bandanaband','headlamp','goggleshead','nightcap','pirate',
      'tophat','sleepmaskup','laurel','unicorn','antlers','panda'])
      when 'wearFace' then label = any(array['roundglasses','squareglasses','heartshades','starshades','aviators','nerdglasses',
      'cateye','cheekhearts','mask','skigoggles','snorkel','retroshades','sportshades',
      'masquerade','pixelshades','rainbowpaint','nosebandage','starstickers','sleepmask',
      'moustache','clownnose','freckles','whiskers','sparkles','blush','bandaids','vrheadset'])
      when 'wearNeck' then label = any(array['scarf','stripescarf','bowtie','pearls','heartnecklace','bandana','lei','collarbow',
      'bell','camera','lanyard','medal','shells','jade','marigold','tartanscarf','binoculars',
      'towel','stethoscope','necktie','boa','whistle','corsage','pawpendant','xmasscarf',
      'clover','starpendant'])
      else false end;
    if not coalesce(ok, false) then return false; end if;
  end loop;
  return true;
end;
$$;

create function miyori_cloud.sky_civil_day(value jsonb) returns boolean
language plpgsql stable set search_path = '' as $$
begin
  return jsonb_typeof(value) = 'string'
    and (value #>> '{}') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    and (value #>> '{}')::date between date '1900-01-01' and date '2200-12-31';
exception when datetime_field_overflow or invalid_datetime_format then
  return false;
end;
$$;

create function miyori_cloud.sky_star_key(value text) returns boolean
language sql immutable set search_path = '' as $$
  select value ~ '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$'
    or value = 'start' or value ~ '^anniversary-[0-9]{4}$'
$$;

create function miyori_cloud.sky_text(value jsonb, size integer) returns boolean
language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(value) = 'string'
    then char_length(value #>> '{}') <= size and (value #>> '{}') ~ '[^ \t\n\r\f\v]'
    else false end
$$;

-- RFC 4122 name-based id (version 5, URL namespace), the same function the
-- app uses (`skyRecordId` in lib/core/cloud_sky.dart). Sky records must use
-- the id derived from the couple, the kind and the logical key, so nobody
-- can park a record under another id to block the expected one, and a
-- star's key or a moment's source can never move to another record.
create function miyori_cloud.uuid5(name text) returns uuid
language sql immutable set search_path = '' as $$
  select encode(set_byte(set_byte(h, 6, (get_byte(h, 6) & 15) | 80), 8, (get_byte(h, 8) & 63) | 128),
    'hex')::uuid
  from (select substring(extensions.digest(
    decode('6ba7b8119dad11d180b400c04fd430c8', 'hex') || convert_to(name, 'UTF8'), 'sha1') from 1 for 16) as h) s
$$;

create function miyori_cloud.valid_sky_moment(payload jsonb) returns boolean
language plpgsql stable set search_path = '' as $$
declare source text := payload->>'source'; kind text := payload->>'kind';
begin
  if octet_length(payload::text) > 32768 then return false; end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or payload - array['title','source','kind','day','grow'] <> '{}'::jsonb
    or (select count(*) from jsonb_object_keys(payload)) <> 5
    or jsonb_typeof(payload->'title') <> 'string' or payload->>'title' <> 'Sky moment'
    or jsonb_typeof(payload->'source') <> 'string'
    or jsonb_typeof(payload->'kind') <> 'string'
    or jsonb_typeof(payload->'grow') <> 'boolean'
    or kind not in ('goal','memory','milestone','capsule','anniversary')
    or not miyori_cloud.sky_civil_day(payload->'day') then
    return false;
  end if;
  if kind = 'anniversary' then
    return source ~ '^anniversary/[0-9]{4}$' and (payload->'grow')::boolean;
  end if;
  return source ~ '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$'
    and (kind <> 'capsule' or not (payload->'grow')::boolean);
end;
$$;

create function miyori_cloud.valid_sky_star(payload jsonb) returns boolean
language plpgsql stable set search_path = '' as $$
declare field text; item jsonb; ok boolean;
begin
  if octet_length(payload::text) > 32768 then return false; end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or jsonb_typeof(payload->'title') is distinct from 'string' or payload->>'title' <> 'Star'
    or jsonb_typeof(payload->'key') is distinct from 'string'
    or not miyori_cloud.sky_star_key(payload->>'key') then
    return false;
  end if;
  for field, item in select * from jsonb_each(payload) loop
    ok := case field
      when 'title' then true
      when 'key' then true
      when 'pinned' then item = 'true'::jsonb
      when 'hidden' then item = 'true'::jsonb
      when 'color' then item in ('"Gold"','"Pink"','"Mint"','"Lavender"','"Sky"')
      when 'style' then item in ('"Sparkle"','"Heart"','"Moon"','"Flower"')
      when 'note' then miyori_cloud.sky_text(item, 2000)
      when 'date' then miyori_cloud.sky_civil_day(item)
      when 'name' then miyori_cloud.sky_text(item, 120)
      else false end;
    if not coalesce(ok, false) then return false; end if;
  end loop;
  return true;
end;
$$;

create function miyori_cloud.valid_galaxy(payload jsonb) returns boolean
language plpgsql stable set search_path = '' as $$
declare field text; item jsonb; star text; label jsonb;
begin
  if octet_length(payload::text) > 32768 then return false; end if;
  if jsonb_typeof(payload) is distinct from 'object'
    or jsonb_typeof(payload->'title') is distinct from 'string' or payload->>'title' <> 'Our sky' then
    return false;
  end if;
  for field, item in select * from jsonb_each(payload) loop
    if field = 'title' then continue; end if;
    if field = 'sky' then
      if item not in ('"Twilight"','"Aurora"','"Rose nebula"','"Deep ocean"') then return false; end if;
    elsif field = 'color' then
      if item not in ('"Gold"','"Pink"','"Mint"','"Lavender"','"Sky"') then return false; end if;
    elsif field = 'edges' then
      if jsonb_typeof(item) <> 'array' or jsonb_array_length(item) > 300
        or (select count(distinct e) from jsonb_array_elements(item) e) <> jsonb_array_length(item)
        or exists(
          select 1 from jsonb_array_elements(item) e
          where jsonb_typeof(e) <> 'string'
            or array_length(string_to_array(e #>> '{}', '/'), 1) is distinct from 2
            or not miyori_cloud.sky_star_key(split_part(e #>> '{}', '/', 1))
            or not miyori_cloud.sky_star_key(split_part(e #>> '{}', '/', 2))
            or split_part(e #>> '{}', '/', 1) collate "C" >= split_part(e #>> '{}', '/', 2) collate "C"
        ) then
        return false;
      end if;
    elsif field = 'constellations' then
      if jsonb_typeof(item) <> 'object' or (select count(*) from jsonb_object_keys(item)) > 60 then
        return false;
      end if;
      for star, label in select * from jsonb_each(item) loop
        if not miyori_cloud.sky_star_key(star) or jsonb_typeof(label) <> 'object'
          or label = '{}'::jsonb or label - array['name','description'] <> '{}'::jsonb
          or (label ? 'name' and not miyori_cloud.sky_text(label->'name', 60))
          or (label ? 'description' and not miyori_cloud.sky_text(label->'description', 280)) then
          return false;
        end if;
      end loop;
    else
      return false;
    end if;
  end loop;
  return true;
end;
$$;

insert into miyori_cloud.record_kinds(kind, validator) values
  ('avatar', 'miyori_cloud.valid_avatar(jsonb)'),
  ('sky_moment', 'miyori_cloud.valid_sky_moment(jsonb)'),
  ('sky_star', 'miyori_cloud.valid_sky_star(jsonb)'),
  ('galaxy', 'miyori_cloud.valid_galaxy(jsonb)');

-- One live avatar per account, one moment per source, one star record per
-- key and one galaxy per couple. A second device or partner approving the
-- same source collides here instead of adding a second star or growth step.
create unique index miyori_one_active_avatar
  on miyori_cloud.records (couple_id, account_id) where kind = 'avatar' and not deleted;
create unique index miyori_one_sky_moment
  on miyori_cloud.records (couple_id, (payload->>'source')) where kind = 'sky_moment';
create unique index miyori_one_sky_star
  on miyori_cloud.records (couple_id, (payload->>'key')) where kind = 'sky_star';
create unique index miyori_one_galaxy
  on miyori_cloud.records (couple_id) where kind = 'galaxy';

create function miyori_cloud.avatar_owner_only() returns trigger
language plpgsql set search_path = '' as $$
begin
  if auth.uid() is distinct from new.account_id or
    (select count(*) from miyori_cloud.members where couple_id = new.couple_id and left_at is null) <> 2
  then raise exception 'Only the paired owner can change this avatar' using errcode = '42501'; end if;
  return new;
end;
$$;

create trigger miyori_avatar_owner_only after insert or update on miyori_cloud.records
  for each row when (new.kind = 'avatar') execute function miyori_cloud.avatar_owner_only();

-- Sky records belong to both partners; nothing here can remove or rewrite
-- history. Moments never change after insert, stars and galaxy never get a
-- tombstone, every record sits at its canonical id, and a couple holds at
-- most 3000 moments and 1000 star records so the sky cannot crowd out the
-- 10,000 shared plans. Writes need a paired couple, like the other partner
-- features. (Account erasure still removes the whole closed couple space,
-- see migration 0016; that is the documented exception.)
create function miyori_cloud.sky_history_kept() returns trigger
language plpgsql set search_path = '' as $$
declare part text := case new.kind
  when 'sky_moment' then new.payload->>'source'
  when 'sky_star' then new.payload->>'key'
  else '' end;
  cap integer := case new.kind when 'sky_moment' then 3000 else 1000 end;
begin
  if (select count(*) from miyori_cloud.members where couple_id = new.couple_id and left_at is null) <> 2 then
    raise exception 'Pair before sharing your sky' using errcode = '42501';
  end if;
  if new.deleted or (tg_op = 'UPDATE' and new.kind = 'sky_moment')
    or part is null
    or new.id <> miyori_cloud.uuid5('miyori:cloud:' || new.couple_id::text || ':' || new.kind || ':' || part) then
    raise exception 'Shared sky history cannot be removed or rewritten' using errcode = '22023';
  end if;
  if tg_op = 'INSERT' and new.kind in ('sky_moment','sky_star') and
    (select count(*) from miyori_cloud.records where couple_id = new.couple_id and kind = new.kind)
      >= cap then
    raise exception 'Shared sky allowance reached' using errcode = '54000';
  end if;
  return new;
end;
$$;

create trigger miyori_sky_history_kept after insert or update on miyori_cloud.records
  for each row when (new.kind in ('sky_moment','sky_star','galaxy'))
  execute function miyori_cloud.sky_history_kept();

revoke all on function miyori_cloud.avatar_index(jsonb,integer), miyori_cloud.valid_avatar(jsonb),
  miyori_cloud.sky_civil_day(jsonb), miyori_cloud.sky_star_key(text), miyori_cloud.sky_text(jsonb,integer),
  miyori_cloud.valid_sky_moment(jsonb), miyori_cloud.valid_sky_star(jsonb), miyori_cloud.valid_galaxy(jsonb),
  miyori_cloud.avatar_owner_only(), miyori_cloud.sky_history_kept(), miyori_cloud.uuid5(text)
from public, anon, authenticated;
