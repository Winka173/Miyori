create table miyori_cloud.distance_shares (
  couple_id uuid not null,
  account_id uuid not null,
  lat_tenths smallint not null check (lat_tenths between -900 and 900),
  lon_tenths smallint not null check (lon_tenths between -1800 and 1800),
  accuracy_km smallint not null check (accuracy_km between 11 and 2000),
  time_zone text not null check (length(time_zone) between 1 and 64),
  shared_at timestamptz not null,
  expires_at timestamptz not null,
  primary key (couple_id,account_id),
  foreign key (couple_id,account_id) references miyori_cloud.members(couple_id,account_id) on delete cascade,
  check (expires_at > shared_at)
);
create index miyori_distance_expiry on miyori_cloud.distance_shares(expires_at);
alter table miyori_cloud.distance_shares enable row level security;
revoke all on miyori_cloud.distance_shares from public,anon,authenticated;

create function miyori_cloud.distance_signal(room uuid) returns void
language sql set search_path = '' as $$
  select realtime.send('{}'::jsonb,'distance','miyori-v3:' || m.account_id::text,true)
  from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
$$;

create function public.miyori_v3_distance_share(room uuid, latitude smallint, longitude smallint, km smallint, zone text)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); moment timestamptz := clock_timestamp();
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  if zone is null or length(zone) > 64 or not exists (select 1 from pg_timezone_names where name = zone) then
    raise exception 'Unknown time zone' using errcode = '22023';
  end if;
  insert into miyori_cloud.distance_shares(couple_id,account_id,lat_tenths,lon_tenths,accuracy_km,time_zone,shared_at,expires_at)
    values(room,actor,latitude,longitude,km,zone,moment,moment + interval '24 hours')
    on conflict(couple_id,account_id) do update
      set lat_tenths = excluded.lat_tenths,lon_tenths = excluded.lon_tenths,accuracy_km = excluded.accuracy_km,
        time_zone = excluded.time_zone,shared_at = excluded.shared_at,expires_at = excluded.expires_at
      where miyori_cloud.distance_shares.shared_at < moment - interval '30 seconds';
  if not found then raise exception 'Wait before sharing again' using errcode = '54000'; end if;
  perform miyori_cloud.distance_signal(room);
end;
$$;

create function public.miyori_v3_distance_state(room uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); moment timestamptz := clock_timestamp(); result jsonb;
begin
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room,actor);
  with visible as (
    select account_id, lat_tenths, lon_tenths, accuracy_km, time_zone, shared_at,
      ceil(extract(epoch from expires_at - moment))::integer as expires_in,
      floor(extract(epoch from moment - shared_at))::integer as age_seconds
    from miyori_cloud.distance_shares where couple_id = room and expires_at > moment
  )
  select jsonb_build_object(
      'mine', (select to_jsonb(me) - 'account_id' from visible me where me.account_id = actor),
      'partner', (select to_jsonb(p) - 'account_id' from visible p where p.account_id <> actor
        and exists(select 1 from visible me where me.account_id = actor))
    ) into result;
  return result;
end;
$$;

create function public.miyori_v3_distance_revoke(room uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  delete from miyori_cloud.distance_shares where couple_id = room and account_id = actor;
  if found then perform miyori_cloud.distance_signal(room); end if;
end;
$$;

create function miyori_cloud.clear_closed_distance() returns trigger
language plpgsql set search_path = '' as $$
begin
  delete from miyori_cloud.distance_shares where couple_id = new.id;
  return new;
end;
$$;
create trigger miyori_clear_closed_distance after update of closed_at on miyori_cloud.couples
  for each row when (old.closed_at is null and new.closed_at is not null)
  execute function miyori_cloud.clear_closed_distance();

revoke all on function miyori_cloud.distance_signal(uuid),miyori_cloud.clear_closed_distance()
  from public,anon,authenticated;
revoke all on function public.miyori_v3_distance_share(uuid,smallint,smallint,smallint,text),
  public.miyori_v3_distance_state(uuid),public.miyori_v3_distance_revoke(uuid)
  from public,anon,authenticated;
grant execute on function public.miyori_v3_distance_share(uuid,smallint,smallint,smallint,text),
  public.miyori_v3_distance_state(uuid),public.miyori_v3_distance_revoke(uuid) to authenticated;
