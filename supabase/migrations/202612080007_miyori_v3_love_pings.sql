alter table miyori_cloud.notifications
  drop constraint miyori_notice_kind,
  add constraint miyori_notice_kind check (
    kind in ('partner_joined','plan_added','plan_changed','plan_removed','question_answered','love_ping')
  );

create table miyori_cloud.love_pings (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid not null references miyori_cloud.couples(id) on delete cascade,
  account_id uuid not null references auth.users(id) on delete cascade,
  operation_id uuid not null,
  signal text not null check (signal in ('hug','kiss','miss','thinking','love','morning','night')),
  reply_to uuid,
  created_at timestamptz not null default clock_timestamp(),
  send_at timestamptz,
  intended_zone text,
  released_at timestamptz,
  cancelled_at timestamptz,
  unique(couple_id, id),
  unique(couple_id, operation_id),
  foreign key(couple_id, reply_to) references miyori_cloud.love_pings(couple_id, id),
  check ((send_at is null) = (intended_zone is null)),
  check (released_at is null or cancelled_at is null),
  check (send_at is not null or released_at is not null),
  check (reply_to is null or send_at is null)
);
create index miyori_love_history on miyori_cloud.love_pings(couple_id, released_at desc, id desc)
  where released_at is not null;
create index miyori_love_rate on miyori_cloud.love_pings(couple_id, account_id, created_at desc);
create index miyori_love_due on miyori_cloud.love_pings(send_at, couple_id)
  where released_at is null and cancelled_at is null;
create unique index miyori_love_reply_active on miyori_cloud.love_pings(couple_id, account_id, reply_to)
  where reply_to is not null;
alter table miyori_cloud.love_pings enable row level security;
revoke all on miyori_cloud.love_pings from public, anon, authenticated;

create function miyori_cloud.ping_signal(room uuid) returns void
language sql set search_path = '' as $$
  select realtime.send('{}'::jsonb, 'love', 'miyori-v3:' || m.account_id::text, true)
  from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
$$;

create function public.miyori_v3_ping_send(
  room uuid, operation uuid, preset text, reply uuid default null,
  delivery_time timestamptz default null, zone text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); moment timestamptz := clock_timestamp();
  ping miyori_cloud.love_pings;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  if operation is null or preset is null or preset not in ('hug','kiss','miss','thinking','love','morning','night')
    or (delivery_time is null) <> (zone is null) or (reply is not null and delivery_time is not null) then
    raise exception 'Invalid Love Ping' using errcode = '22023';
  end if;
  select * into ping from miyori_cloud.love_pings where couple_id = room and operation_id = operation;
  if found then
    if ping.account_id <> actor or ping.signal <> preset or ping.reply_to is distinct from reply
      or ping.send_at is distinct from delivery_time or ping.intended_zone is distinct from zone then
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
  insert into miyori_cloud.love_pings(couple_id,account_id,operation_id,signal,reply_to,send_at,intended_zone,released_at)
    values(room,actor,operation,preset,reply,delivery_time,zone,case when delivery_time is null then moment end)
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

create function public.miyori_v3_ping_list(room uuid, before_time timestamptz default null, before_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); recent jsonb; scheduled jsonb;
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room, actor);
  if (before_time is null) <> (before_id is null) then
    raise exception 'Incomplete ping cursor' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.released_at desc, x.id desc),'[]'::jsonb) into recent
    from (
      select id, signal, reply_to, released_at, (account_id = actor) as mine
      from miyori_cloud.love_pings
      where couple_id = room and released_at is not null
        and (before_time is null or (released_at,id) < (before_time,before_id))
      order by released_at desc,id desc limit 30
    ) x;
  select coalesce(jsonb_agg(to_jsonb(y) order by y.send_at),'[]'::jsonb) into scheduled
    from (
      select id,signal,send_at,intended_zone from miyori_cloud.love_pings
      where couple_id = room and account_id = actor and released_at is null and cancelled_at is null
      order by send_at,id limit 8
    ) y;
  return jsonb_build_object('recent',recent,'scheduled',scheduled);
end;
$$;

create function public.miyori_v3_ping_cancel(room uuid, ping uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  update miyori_cloud.love_pings set cancelled_at = coalesce(cancelled_at,clock_timestamp())
    where couple_id = room and id = ping and account_id = actor and released_at is null;
  if not found then return false; end if;
  perform realtime.send('{}'::jsonb, 'love', 'miyori-v3:' || actor::text, true);
  return true;
end;
$$;

create function miyori_cloud.ping_close() returns trigger
language plpgsql set search_path = '' as $$
begin
  update miyori_cloud.love_pings set cancelled_at = new.closed_at
    where couple_id = new.id and released_at is null and cancelled_at is null;
  return new;
end;
$$;
create trigger miyori_ping_close after update of closed_at on miyori_cloud.couples
  for each row when (old.closed_at is null and new.closed_at is not null) execute function miyori_cloud.ping_close();

create function miyori_cloud.ping_release_due() returns integer
language plpgsql security definer set search_path = '' as $$
declare room uuid; ping miyori_cloud.love_pings; released integer := 0; cutoff timestamptz := statement_timestamp();
begin
  for room in
    select couple_id from miyori_cloud.love_pings
    where released_at is null and cancelled_at is null and send_at <= cutoff
    group by couple_id order by min(send_at),couple_id limit 24
  loop
    perform 1 from miyori_cloud.couples where id = room and closed_at is null for update skip locked;
    if not found then continue; end if;
    if (select count(*) from miyori_cloud.members where couple_id = room and left_at is null) <> 2 then
      continue;
    end if;
    for ping in
      update miyori_cloud.love_pings p set released_at = clock_timestamp()
      where p.couple_id = room and p.released_at is null and p.cancelled_at is null and p.send_at <= cutoff
        and exists(select 1 from miyori_cloud.members m where m.couple_id = room and m.left_at is null
          and m.account_id = p.account_id)
      returning p.*
    loop
      perform miyori_cloud.notify_partner(room,ping.account_id,'love_ping',ping.id,ping.operation_id);
      released := released + 1;
    end loop;
    perform miyori_cloud.ping_signal(room);
  end loop;
  return released;
end;
$$;

revoke all on function miyori_cloud.ping_signal(uuid),miyori_cloud.ping_close(),
  miyori_cloud.ping_release_due() from public,anon,authenticated;
revoke all on function public.miyori_v3_ping_send(uuid,uuid,text,uuid,timestamptz,text),
  public.miyori_v3_ping_list(uuid,timestamptz,uuid),public.miyori_v3_ping_cancel(uuid,uuid)
  from public,anon,authenticated;
grant execute on function public.miyori_v3_ping_send(uuid,uuid,text,uuid,timestamptz,text),
  public.miyori_v3_ping_list(uuid,timestamptz,uuid),public.miyori_v3_ping_cancel(uuid,uuid)
  to authenticated;
