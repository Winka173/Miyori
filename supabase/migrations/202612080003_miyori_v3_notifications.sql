create table miyori_cloud.notification_preferences (
  account_id uuid primary key references auth.users(id) on delete cascade,
  partner_updates boolean not null default false,
  quiet_start time,
  quiet_end time,
  quiet_zone text not null default 'UTC',
  check ((quiet_start is null) = (quiet_end is null)),
  check (quiet_start is null or quiet_start <> quiet_end)
);

create table miyori_cloud.notification_devices (
  id uuid primary key default gen_random_uuid(),
  account_id uuid not null references auth.users(id) on delete cascade,
  session_id uuid not null references auth.sessions(id) on delete cascade,
  token text not null unique check (length(token) between 16 and 4096),
  locale text not null check (locale in ('en','vi')),
  updated_at timestamptz not null default statement_timestamp()
);
create index miyori_v3_notification_devices_owner on miyori_cloud.notification_devices(account_id);
create index miyori_v3_notification_devices_session on miyori_cloud.notification_devices(session_id);

create table miyori_cloud.notifications (
  id uuid primary key default gen_random_uuid(),
  account_id uuid not null references auth.users(id) on delete cascade,
  couple_id uuid not null references miyori_cloud.couples(id) on delete cascade,
  kind text not null check (kind in ('partner_joined','plan_added','plan_changed','plan_removed')),
  record_id uuid,
  event_key uuid not null,
  created_at timestamptz not null default statement_timestamp(),
  read_at timestamptz,
  unique(couple_id, account_id, kind, event_key),
  check ((kind = 'partner_joined') = (record_id is null))
);
create index miyori_v3_inbox_order on miyori_cloud.notifications(account_id, couple_id, created_at desc, id desc);

create table miyori_cloud.notification_outbox (
  notification_id uuid not null references miyori_cloud.notifications(id) on delete cascade,
  device_id uuid not null references miyori_cloud.notification_devices(id) on delete cascade,
  state text not null default 'queued' check (state in ('queued','provider_accepted','cancelled','failed')),
  next_attempt timestamptz not null default statement_timestamp(),
  leased_until timestamptz,
  lease_id uuid,
  attempts smallint not null default 0 check (attempts between 0 and 5),
  finished_at timestamptz,
  primary key(notification_id, device_id)
);
create index miyori_v3_outbox_due on miyori_cloud.notification_outbox(next_attempt)
  where state = 'queued';

alter table miyori_cloud.notification_preferences enable row level security;
alter table miyori_cloud.notification_devices enable row level security;
alter table miyori_cloud.notifications enable row level security;
alter table miyori_cloud.notification_outbox enable row level security;

create function miyori_cloud.notify_partner(room uuid, sender uuid, action text, entity uuid, operation uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  with added as (
    insert into miyori_cloud.notifications(account_id,couple_id,kind,record_id,event_key)
    select account_id, room, action, entity, operation
    from miyori_cloud.members
    where couple_id = room and left_at is null and account_id <> sender
    on conflict(couple_id,account_id,kind,event_key) do nothing
    returning id, account_id
  )
  insert into miyori_cloud.notification_outbox(notification_id,device_id)
    select added.id, d.id from added
    join miyori_cloud.notification_preferences p on p.account_id = added.account_id and p.partner_updates
    join miyori_cloud.notification_devices d on d.account_id = added.account_id
    where d.updated_at > statement_timestamp() - interval '60 days';
end;
$$;

create function miyori_cloud.notify_on_plan() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform miyori_cloud.notify_partner(new.couple_id, new.actor_id,
    case when r.deleted then 'plan_removed'
         when r.revision = 1 then 'plan_added' else 'plan_changed' end,
    new.entity_id, new.operation_id)
    from miyori_cloud.records r where r.couple_id = new.couple_id and r.id = new.entity_id;
  return new;
end;
$$;

create function miyori_cloud.notify_on_pair() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.slot = 2 then
    perform miyori_cloud.notify_partner(new.couple_id, new.account_id, 'partner_joined', null, new.couple_id);
  end if;
  return new;
end;
$$;

create trigger miyori_v3_notify_plan after insert on miyori_cloud.operations
for each row execute function miyori_cloud.notify_on_plan();
create trigger miyori_v3_notify_partner_joined after insert on miyori_cloud.members
for each row execute function miyori_cloud.notify_on_pair();

create function public.miyori_v3_inbox(room uuid, before_time timestamptz default null,
  before_id uuid default null, page_limit integer default 30) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); result jsonb;
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_member(room, actor);
  if (before_time is null) <> (before_id is null) or page_limit is null or page_limit not between 1 and 100 then
    raise exception 'Invalid notification page' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(n) order by n.created_at desc, n.id desc), '[]'::jsonb) into result
    from (select id, kind, record_id, created_at, read_at from miyori_cloud.notifications
      where account_id = actor and couple_id = room
      and (before_time is null or (created_at,id) < (before_time,before_id))
      order by created_at desc,id desc limit page_limit) n;
  return result;
end;
$$;

create function public.miyori_v3_mark_notification_read(room uuid, notification uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_member(room, actor);
  update miyori_cloud.notifications set read_at = coalesce(read_at,statement_timestamp())
    where account_id = actor and couple_id = room and id = notification;
  if found then
    perform realtime.send('{}'::jsonb,'inbox','miyori-v3:' || actor::text,true);
  end if;
  return found;
end;
$$;

create function public.miyori_v3_set_push(enabled boolean, start_at time default null,
  end_at time default null, zone text default 'UTC') returns void
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  if enabled is null or zone is null or length(zone) > 128
    or not exists(select 1 from pg_timezone_names where name = zone) then
    raise exception 'Invalid notification preference' using errcode = '22023';
  end if;
  insert into miyori_cloud.notification_preferences(account_id,partner_updates,quiet_start,quiet_end,quiet_zone)
    values(actor,enabled,start_at,end_at,zone)
  on conflict(account_id) do update set partner_updates = excluded.partner_updates,
    quiet_start = excluded.quiet_start, quiet_end = excluded.quiet_end, quiet_zone = excluded.quiet_zone;
  if not enabled then
    update miyori_cloud.notification_outbox o set state = 'cancelled',
      finished_at = statement_timestamp(), leased_until = null, lease_id = null
      where state = 'queued' and exists(select 1 from miyori_cloud.notification_devices d
        where d.id = o.device_id and d.account_id = actor);
  end if;
end;
$$;

create function public.miyori_v3_push_preferences() returns jsonb
language sql stable security definer set search_path = '' as $$
  select to_jsonb(p) - 'account_id'
    from miyori_cloud.notification_preferences p where p.account_id = miyori_cloud.account();
$$;

create function public.miyori_v3_register_push(device_token text, language_tag text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); session uuid; device uuid;
begin
  session := (auth.jwt()->>'session_id')::uuid;
  if session is null or not exists(select 1 from auth.sessions where id = session and user_id = actor)
    or device_token is null or length(device_token) not between 16 and 4096
    or language_tag is null or language_tag not in ('vi','en') then
    raise exception 'Invalid push registration' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(actor::text,917722));
  delete from miyori_cloud.notification_devices where session_id = session and token <> device_token;
  if (select count(*) from miyori_cloud.notification_devices where account_id = actor and token <> device_token) >= 10 then
    raise exception 'Too many registered devices' using errcode = '54000';
  end if;
  insert into miyori_cloud.notification_devices(account_id,session_id,token,locale)
    values(actor,session,device_token,language_tag)
  on conflict(token) do update set session_id = excluded.session_id, locale = excluded.locale,
    updated_at = statement_timestamp()
    where miyori_cloud.notification_devices.account_id = actor
  returning id into device;
  if device is null then raise exception 'The device needs a new FCM registration' using errcode = '23505'; end if;
  return device;
end;
$$;

create function public.miyori_v3_unregister_push() returns void
language sql security definer set search_path = '' as $$
  delete from miyori_cloud.notification_devices where account_id = miyori_cloud.account()
    and session_id = (auth.jwt()->>'session_id')::uuid;
$$;

create function miyori_cloud.push_allowed_at(zone text, starts time, ends time, instant timestamptz)
returns timestamptz language plpgsql stable set search_path = '' as $$
declare local_now timestamp := timezone(zone, instant);
begin
  if starts is null or ends is null then return instant; end if;
  if starts < ends and local_now::time >= starts and local_now::time < ends then
    return (local_now::date + ends) at time zone zone;
  end if;
  if starts > ends and local_now::time >= starts then
    return (local_now::date + 1 + ends) at time zone zone;
  end if;
  if starts > ends and local_now::time < ends then
    return (local_now::date + ends) at time zone zone;
  end if;
  return instant;
end;
$$;

create function public.miyori_v3_claim_push(quantity integer default 16) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t timestamptz := statement_timestamp(); items jsonb;
begin
  if quantity is null or quantity not between 1 and 32 then raise exception 'Invalid batch' using errcode = '22023'; end if;
  with selected as (
    select o.notification_id,o.device_id,o.attempts,d.token,d.locale,n.kind,
      case when m.account_id is null or d.account_id <> n.account_id or p.partner_updates is distinct from true
             or d.updated_at < t - interval '60 days' or n.created_at < t - interval '24 hours'
             or not exists(select 1 from auth.sessions s where s.id = d.session_id and s.user_id = d.account_id
               and (s.not_after is null or s.not_after > t))
           then null else miyori_cloud.push_allowed_at(p.quiet_zone,p.quiet_start,p.quiet_end,t) end as allowed_at
    from miyori_cloud.notification_outbox o
    join miyori_cloud.notifications n on n.id = o.notification_id
    join miyori_cloud.notification_devices d on d.id = o.device_id
    left join miyori_cloud.members m on m.couple_id = n.couple_id and m.account_id = n.account_id and m.left_at is null
    left join miyori_cloud.notification_preferences p on p.account_id = n.account_id
    where o.state = 'queued' and o.next_attempt <= t and (o.leased_until is null or o.leased_until <= t)
    order by o.next_attempt, o.notification_id, o.device_id
    limit quantity for update of o skip locked
  ), updated as (
    update miyori_cloud.notification_outbox o
    set state = case when s.allowed_at is null then 'cancelled' when s.attempts >= 5 then 'failed' else 'queued' end,
        next_attempt = coalesce(s.allowed_at,t),
        lease_id = case when s.allowed_at = t and s.attempts < 5 then gen_random_uuid() end,
        leased_until = case when s.allowed_at = t and s.attempts < 5 then t + interval '2 minutes' end,
        attempts = case when s.allowed_at = t and s.attempts < 5 then s.attempts + 1 else s.attempts end,
        finished_at = case when s.allowed_at is null or s.attempts >= 5 then t end
    from selected s where o.notification_id = s.notification_id and o.device_id = s.device_id
    returning o.notification_id,o.device_id,o.lease_id,s.token,s.locale,s.kind
  )
  select coalesce(jsonb_agg(to_jsonb(u)), '[]'::jsonb) into items from updated u where u.lease_id is not null;
  return items;
end;
$$;

create function public.miyori_v3_authorize_push(notification uuid, device uuid, lease uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from miyori_cloud.notification_outbox o
    join miyori_cloud.notifications n on n.id = o.notification_id
    join miyori_cloud.notification_devices d on d.id = o.device_id and d.account_id = n.account_id
    join miyori_cloud.members m on m.couple_id = n.couple_id and m.account_id = n.account_id and m.left_at is null
    join miyori_cloud.notification_preferences p on p.account_id = n.account_id and p.partner_updates
    join auth.sessions s on s.id = d.session_id and s.user_id = d.account_id
    where o.notification_id = notification and o.device_id = device and o.lease_id = lease
      and o.state = 'queued' and o.leased_until > statement_timestamp()
      and (s.not_after is null or s.not_after > statement_timestamp())
      and miyori_cloud.push_allowed_at(p.quiet_zone,p.quiet_start,p.quiet_end,statement_timestamp()) = statement_timestamp()
  );
$$;

create function public.miyori_v3_finish_push(notification uuid, device uuid, lease uuid, outcome text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare matched uuid;
begin
  if outcome is null or outcome not in ('provider_accepted','retry','failed','invalid_token','cancelled') then
    raise exception 'Invalid outcome' using errcode = '22023';
  end if;
  update miyori_cloud.notification_outbox o
  set state = case when outcome in ('provider_accepted','cancelled') then outcome
                   when outcome = 'retry' and attempts < 5 then 'queued' else 'failed' end,
      next_attempt = statement_timestamp() + make_interval(secs => (30 * (1 << attempts)) + floor(random() * 30)::int),
      lease_id = null, leased_until = null,
      finished_at = case when outcome <> 'retry' or attempts >= 5 then statement_timestamp() end
  where o.notification_id = notification and o.device_id = device and o.lease_id = lease and o.state = 'queued'
  returning o.device_id into matched;
  if matched is not null and outcome = 'invalid_token' then
    delete from miyori_cloud.notification_devices where id = matched;
  end if;
  return matched is not null;
end;
$$;

revoke all on function miyori_cloud.notify_on_pair(), miyori_cloud.notify_on_plan(),
  miyori_cloud.notify_partner(uuid,uuid,text,uuid,uuid), miyori_cloud.push_allowed_at(text,time,time,timestamptz)
  from public, anon, authenticated;
revoke all on function public.miyori_v3_inbox(uuid,timestamptz,uuid,integer),
  public.miyori_v3_mark_notification_read(uuid,uuid), public.miyori_v3_set_push(boolean,time,time,text),
  public.miyori_v3_push_preferences(), public.miyori_v3_register_push(text,text), public.miyori_v3_unregister_push(),
  public.miyori_v3_claim_push(integer), public.miyori_v3_authorize_push(uuid,uuid,uuid),
  public.miyori_v3_finish_push(uuid,uuid,uuid,text)
  from public, anon, authenticated;
grant execute on function public.miyori_v3_inbox(uuid,timestamptz,uuid,integer),
  public.miyori_v3_mark_notification_read(uuid,uuid), public.miyori_v3_set_push(boolean,time,time,text),
  public.miyori_v3_push_preferences(), public.miyori_v3_register_push(text,text), public.miyori_v3_unregister_push()
  to authenticated;
grant execute on function public.miyori_v3_claim_push(integer), public.miyori_v3_authorize_push(uuid,uuid,uuid),
  public.miyori_v3_finish_push(uuid,uuid,uuid,text)
  to service_role;
