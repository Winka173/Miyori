-- Love Ping presets 2: three more presets (proud, call, coming) and an optional
-- short custom note.
--
-- The note is bounded (1 to 80 characters, no control or bidirectional override
-- characters). It is returned only by the paired members' authenticated
-- ping_list RPC. Realtime messages, inbox rows and push jobs stay content-free:
-- they never read the note or the preset.
--
-- Older clients call ping_send without a note and keep their exact behavior.
-- ping_list takes presets => 2 to return the new presets and notes. Without it
-- (older clients) a new preset is listed as 'thinking' and the note is left
-- out, so an older app never meets a preset code it cannot parse.

alter table miyori_cloud.love_pings
  drop constraint love_pings_signal_check,
  add constraint love_pings_signal_check check (signal in (
    'hug','kiss','miss','thinking','love','morning','night','proud','call','coming'
  )),
  add column note text,
  add constraint love_pings_note_check check (
    note is null or (
      length(note) between 1 and 80
      and note = btrim(note)
      and note !~ '[\x01-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069]'
    )
  );

drop function public.miyori_v3_ping_send(uuid,uuid,text,uuid,timestamptz,text);
drop function public.miyori_v3_ping_list(uuid,timestamptz,uuid);

create function public.miyori_v3_ping_send(
  room uuid, operation uuid, preset text, reply uuid default null,
  delivery_time timestamptz default null, zone text default null, message text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); moment timestamptz := clock_timestamp();
  ping miyori_cloud.love_pings;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  if operation is null or preset is null
    or preset not in ('hug','kiss','miss','thinking','love','morning','night','proud','call','coming')
    or (delivery_time is null) <> (zone is null) or (reply is not null and delivery_time is not null)
    or (message is not null and (length(message) not between 1 and 80 or message <> btrim(message)
      or message ~ '[\x01-\x1f\x7f-\x9f\u200e\u200f\u202a-\u202e\u2066-\u2069]')) then
    raise exception 'Invalid Love Ping' using errcode = '22023';
  end if;
  select * into ping from miyori_cloud.love_pings where couple_id = room and operation_id = operation;
  if found then
    if ping.account_id <> actor or ping.signal <> preset or ping.reply_to is distinct from reply
      or ping.send_at is distinct from delivery_time or ping.intended_zone is distinct from zone
      or ping.note is distinct from message then
      raise exception 'Ping operation already used' using errcode = '23505';
    end if;
    return jsonb_build_object('id',ping.id,'status',case when ping.cancelled_at is not null then 'cancelled'
      when ping.released_at is not null then 'sent' else 'scheduled' end);
  end if;
  if reply is not null then
    if not exists (select 1 from miyori_cloud.love_pings
      where couple_id = room and id = reply and account_id <> actor and released_at is not null) then
      raise exception 'This Love Ping is unavailable' using errcode = '42501';
    end if;
    if exists (select 1 from miyori_cloud.love_pings where couple_id = room and reply_to = reply and account_id = actor) then
      return jsonb_build_object('status','replied');
    end if;
  end if;
  if (select count(*) from miyori_cloud.love_pings
      where couple_id = room and account_id = actor and created_at >= moment - interval '1 minute') >= 6
    or (select count(*) from miyori_cloud.love_pings
      where couple_id = room and account_id = actor and created_at >= moment - interval '24 hours') >= 60 then
    return jsonb_build_object('status','rate');
  end if;
  if delivery_time is not null then
    if length(zone) > 64 or not exists(select 1 from pg_timezone_names where name = zone) then
      raise exception 'Unknown time zone' using errcode = '22023';
    end if;
    if delivery_time <= moment then return jsonb_build_object('status','expired'); end if;
    if delivery_time > moment + interval '30 days' then
      raise exception 'Schedule must be within 30 days' using errcode = '22023';
    end if;
    if (select count(*) from miyori_cloud.love_pings
        where couple_id = room and account_id = actor and released_at is null and cancelled_at is null) >= 8 then
      return jsonb_build_object('status','scheduled_limit');
    end if;
  end if;
  insert into miyori_cloud.love_pings(couple_id,account_id,operation_id,signal,reply_to,send_at,intended_zone,released_at,note)
    values(room,actor,operation,preset,reply,delivery_time,zone,case when delivery_time is null then moment end,message)
    returning * into ping;
  if delivery_time is null then
    perform miyori_cloud.notify_partner(room,actor,'love_ping',ping.id,operation);
    perform miyori_cloud.ping_signal(room);
  else
    perform realtime.send('{}'::jsonb, 'love', 'miyori-v3:' || actor::text, true);
  end if;
  return jsonb_build_object('id',ping.id,'status',case when delivery_time is null then 'sent' else 'scheduled' end);
end;
$$;

create function miyori_cloud.ping_preset(code text, presets smallint) returns text
language sql immutable strict set search_path = '' as $$
  select case when presets = 1 and code in ('proud','call','coming') then 'thinking' else code end;
$$;

create function public.miyori_v3_ping_list(room uuid, before_time timestamptz default null, before_id uuid default null,
  presets smallint default 1)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); recent jsonb; scheduled jsonb;
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room, actor);
  if (before_time is null) <> (before_id is null) then
    raise exception 'Incomplete ping cursor' using errcode = '22023';
  end if;
  if presets is null or presets not in (1,2) then
    raise exception 'Unknown ping presets' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.released_at desc, x.id desc),'[]'::jsonb) into recent
    from (
      select id, miyori_cloud.ping_preset(signal,presets) as signal, reply_to, released_at,
        (account_id = actor) as mine, case when presets = 2 then note end as note
      from miyori_cloud.love_pings
      where couple_id = room and released_at is not null
        and (before_time is null or (released_at,id) < (before_time,before_id))
      order by released_at desc,id desc limit 30
    ) x;
  select coalesce(jsonb_agg(to_jsonb(y) order by y.send_at),'[]'::jsonb) into scheduled
    from (
      select id,miyori_cloud.ping_preset(signal,presets) as signal,send_at,intended_zone,
        case when presets = 2 then note end as note from miyori_cloud.love_pings
      where couple_id = room and account_id = actor and released_at is null and cancelled_at is null
      order by send_at,id limit 8
    ) y;
  return jsonb_build_object('recent',recent,'scheduled',scheduled);
end;
$$;

revoke all on function miyori_cloud.ping_preset(text,smallint) from public,anon,authenticated;
revoke all on function public.miyori_v3_ping_send(uuid,uuid,text,uuid,timestamptz,text,text),
  public.miyori_v3_ping_list(uuid,timestamptz,uuid,smallint)
  from public,anon,authenticated;
grant execute on function public.miyori_v3_ping_send(uuid,uuid,text,uuid,timestamptz,text,text),
  public.miyori_v3_ping_list(uuid,timestamptz,uuid,smallint)
  to authenticated;
