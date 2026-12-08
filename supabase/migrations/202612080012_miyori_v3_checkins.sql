create table miyori_cloud.checkin_shares (
  couple_id uuid not null,
  account_id uuid not null,
  day date not null,
  mood text not null check (mood in (
    'happy','loved','excited','relaxed','tired','stressed','sad','lonely',
    'missing','grateful','angry','calm','anxious','overwhelmed','unsure'
  )),
  shared_at timestamptz not null default clock_timestamp(),
  primary key (couple_id,day,account_id),
  foreign key (couple_id,account_id) references miyori_cloud.members(couple_id,account_id) on delete cascade
);
alter table miyori_cloud.checkin_shares enable row level security;
revoke all on miyori_cloud.checkin_shares from public,anon,authenticated;

create function miyori_cloud.checkin_signal(room uuid) returns void
language sql set search_path = '' as $$
  select realtime.send('{}'::jsonb,'checkins','miyori-v3:' || m.account_id::text,true)
  from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
$$;

create function public.miyori_v3_checkin_list(room uuid, before_day date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); zone text; result jsonb;
begin
  select question_timezone into zone from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room,actor);
  select coalesce(jsonb_agg(to_jsonb(x) order by x.day desc),'[]'::jsonb) into result
  from (
    select s.day,
      jsonb_agg(jsonb_build_object(
        'mood',s.mood,'shared_at',s.shared_at,'mine',s.account_id = actor
      ) order by (s.account_id = actor) desc) as moods
    from miyori_cloud.checkin_shares s
    where s.couple_id = room and (before_day is null or s.day < before_day)
    group by s.day
    order by s.day desc limit 30
  ) x;
  return jsonb_build_object(
    'today',(statement_timestamp() at time zone zone)::date,'timezone',zone,'days',result
  );
end;
$$;

create function public.miyori_v3_checkin_share(room uuid, shared_day date, preset text)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); zone text;
begin
  select question_timezone into zone from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  if shared_day is distinct from (statement_timestamp() at time zone zone)::date then
    raise exception 'Shared check-in day has changed' using errcode = '22023';
  end if;
  insert into miyori_cloud.checkin_shares(couple_id,account_id,day,mood)
    values(room,actor,shared_day,preset)
    on conflict(couple_id,day,account_id) do update
      set mood = excluded.mood,shared_at = excluded.shared_at
      where miyori_cloud.checkin_shares.mood <> excluded.mood;
  if found then perform miyori_cloud.checkin_signal(room); end if;
end;
$$;

create function public.miyori_v3_checkin_revoke(room uuid, shared_day date)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  delete from miyori_cloud.checkin_shares where couple_id = room and day = shared_day and account_id = actor;
  if found then perform miyori_cloud.checkin_signal(room); end if;
end;
$$;

create function miyori_cloud.clear_closed_checkins() returns trigger
language plpgsql set search_path = '' as $$
begin
  delete from miyori_cloud.checkin_shares where couple_id = new.id;
  return new;
end;
$$;
create trigger miyori_clear_closed_checkins after update of closed_at on miyori_cloud.couples
  for each row when (old.closed_at is null and new.closed_at is not null)
  execute function miyori_cloud.clear_closed_checkins();

revoke all on function miyori_cloud.checkin_signal(uuid),miyori_cloud.clear_closed_checkins()
  from public,anon,authenticated;
revoke all on function public.miyori_v3_checkin_list(uuid,date),
  public.miyori_v3_checkin_share(uuid,date,text),public.miyori_v3_checkin_revoke(uuid,date)
  from public,anon,authenticated;
grant execute on function public.miyori_v3_checkin_list(uuid,date),
  public.miyori_v3_checkin_share(uuid,date,text),public.miyori_v3_checkin_revoke(uuid,date) to authenticated;
