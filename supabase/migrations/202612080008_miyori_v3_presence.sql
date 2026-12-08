alter table miyori_cloud.couples add column presence_channel uuid not null default gen_random_uuid();
create unique index miyori_presence_channel on miyori_cloud.couples(presence_channel);

create table miyori_cloud.presence_choices (
  couple_id uuid not null,
  account_id uuid not null,
  status text not null check (status in ('working','sleeping','studying','eating','busy','missing')),
  primary key(couple_id, account_id),
  foreign key(couple_id,account_id) references miyori_cloud.members(couple_id,account_id) on delete cascade
);
create table miyori_cloud.presence_leases (
  id uuid not null unique default gen_random_uuid(),
  couple_id uuid not null,
  account_id uuid not null,
  session_id uuid not null references auth.sessions(id) on delete cascade,
  expires_at timestamptz not null,
  primary key(couple_id, account_id, session_id),
  foreign key(couple_id,account_id) references miyori_cloud.presence_choices(couple_id,account_id) on delete cascade
);
create index miyori_presence_expires on miyori_cloud.presence_leases(expires_at);
alter table miyori_cloud.presence_choices enable row level security;
alter table miyori_cloud.presence_leases enable row level security;
revoke all on miyori_cloud.presence_choices,miyori_cloud.presence_leases from public,anon,authenticated;

create function miyori_cloud.can_share_presence(topic_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select not public.miyori_v3_session_needs_factor()
    and topic_name ~ '^miyori-presence:[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
    and exists (
      select 1 from miyori_cloud.couples c
      join miyori_cloud.members m on m.couple_id = c.id and m.left_at is null and m.account_id = auth.uid()
      join miyori_cloud.presence_choices mine on mine.couple_id = c.id and mine.account_id = m.account_id
      join miyori_cloud.presence_choices partner on partner.couple_id = c.id and partner.account_id <> m.account_id
      where c.closed_at is null and 'miyori-presence:' || c.presence_channel::text = topic_name
    );
$$;

create policy miyori_presence_read on realtime.messages for select to authenticated
  using (extension in ('broadcast','presence') and topic = (select realtime.topic())
    and (select miyori_cloud.can_share_presence(realtime.topic())));
create policy miyori_presence_write on realtime.messages for insert to authenticated
  with check (extension = 'presence' and topic = (select realtime.topic())
    and (select miyori_cloud.can_share_presence(realtime.topic())));

create function public.miyori_v3_presence_set(room uuid, status text)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); was_enabled boolean;
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  select exists(select 1 from miyori_cloud.presence_choices p where p.couple_id = room and p.account_id = actor)
    into was_enabled;
  if status is null then
    delete from miyori_cloud.presence_choices where couple_id = room and account_id = actor;
  else
    insert into miyori_cloud.presence_choices(couple_id,account_id,status) values(room,actor,status)
    on conflict(couple_id,account_id) do update set status = excluded.status;
  end if;
  if was_enabled <> (status is not null) then
    update miyori_cloud.couples set presence_channel = gen_random_uuid() where id = room;
    delete from miyori_cloud.presence_leases where couple_id = room;
  end if;
  perform realtime.send('{}'::jsonb,'presence_changed','miyori-v3:' || m.account_id::text,true)
    from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
end;
$$;

create function public.miyori_v3_presence_state(room uuid, renew_lease boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); channel uuid; mine text; other text; session uuid;
  lease uuid; leases jsonb; moment timestamptz := clock_timestamp(); latest timestamptz;
begin
  select presence_channel into channel from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room,actor);
  select p.status into mine from miyori_cloud.presence_choices p where p.couple_id = room and p.account_id = actor;
  select p.status into other from miyori_cloud.presence_choices p where p.couple_id = room and p.account_id <> actor;
  if mine is null or other is null then return jsonb_build_object('mine',mine); end if;
  if renew_lease then
    session := (auth.jwt()->>'session_id')::uuid;
    if session is null or not exists (select 1 from auth.sessions where id = session and user_id = actor
        and (not_after is null or not_after > moment)) then
      raise exception 'Device session is unavailable' using errcode = '42501';
    end if;
    insert into miyori_cloud.presence_leases(couple_id,account_id,session_id,expires_at)
      values (room,actor,session,moment + interval '100 seconds')
      on conflict(couple_id,account_id,session_id) do update
        set expires_at = greatest(miyori_cloud.presence_leases.expires_at,excluded.expires_at)
      returning id into lease;
  end if;
  select coalesce(jsonb_agg(l.id),'[]'::jsonb),max(l.expires_at)
    into leases,latest from miyori_cloud.presence_leases l
    join auth.sessions s on s.id = l.session_id and s.user_id = l.account_id
    where l.couple_id = room and l.account_id <> actor and l.expires_at > moment
      and (s.not_after is null or s.not_after > moment);
  return jsonb_build_object('mine',mine,'topic','miyori-presence:' || channel::text,
    'lease',lease,'partner',case when latest is not null then other end,
    'active_leases',leases,
    'ttl',case when latest is not null then ceil(extract(epoch from latest - moment))::integer end);
end;
$$;

create function miyori_cloud.clear_closed_presence() returns trigger
language plpgsql set search_path = '' as $$
begin
  delete from miyori_cloud.presence_choices where couple_id = new.id;
  return new;
end;
$$;
create trigger miyori_clear_closed_presence after update of closed_at on miyori_cloud.couples
  for each row when (old.closed_at is null and new.closed_at is not null)
  execute function miyori_cloud.clear_closed_presence();

revoke all on function miyori_cloud.can_share_presence(text),miyori_cloud.clear_closed_presence()
  from public,anon,authenticated;
grant execute on function miyori_cloud.can_share_presence(text) to authenticated;
revoke all on function public.miyori_v3_presence_set(uuid,text),public.miyori_v3_presence_state(uuid,boolean)
  from public,anon,authenticated;
grant execute on function public.miyori_v3_presence_set(uuid,text),public.miyori_v3_presence_state(uuid,boolean)
  to authenticated;
