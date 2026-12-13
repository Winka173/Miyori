-- Today's mood (Home). A shared mood can be soothed: the partner sends a chibi
-- act and the upset one answers. An angry mood asks for bigger acts after
-- "not yet" (three steps at most; the third cannot be refused). Other low
-- moods take comfort acts and a "thanks". Only fixed labels are stored.
alter table miyori_cloud.checkin_shares
  add column soothe_act text check (soothe_act in (
    'sorry','sign','flowers','boba','gift','hug','tea','visit')),
  add column soothe_step smallint not null default 0 check (soothe_step between 0 and 3),
  add column soothe_at timestamptz,
  add column answer text check (answer in ('forgive','notyet','thanks')),
  add column answered_at timestamptz;

insert into miyori_cloud.notice_kinds(kind, category, needs_record) values
  ('mood_shared', 'love', false),
  ('mood_soothed', 'love', false),
  ('mood_answered', 'love', false)
on conflict (kind) do nothing;

do $$
declare kinds text[];
begin
  select array_agg(distinct m[1] order by m[1]) into kinds
    from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([a-z0-9_]+)''', 'g') m
    where c.conrelid = 'miyori_cloud.notifications'::regclass and c.conname = 'miyori_notice_kind';
  kinds := array(select distinct unnest(coalesce(kinds, array[]::text[])
    || array(select kind from miyori_cloud.notice_kinds)) order by 1);
  alter table miyori_cloud.notifications drop constraint if exists miyori_notice_kind;
  execute format('alter table miyori_cloud.notifications add constraint miyori_notice_kind check (kind = any (%L::text[]))', kinds);
end;
$$;

create or replace function public.miyori_v3_checkin_list(room uuid, before_day date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); zone text; result jsonb;
begin
  select question_timezone into zone from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room,actor);
  select coalesce(jsonb_agg(to_jsonb(x) order by x.day desc),'[]'::jsonb) into result
  from (
    select s.day,
      jsonb_agg(jsonb_build_object(
        'mood',s.mood,'shared_at',s.shared_at,'mine',s.account_id = actor,
        'soothe_act',s.soothe_act,'soothe_step',s.soothe_step,'soothe_at',s.soothe_at,
        'answer',s.answer,'answered_at',s.answered_at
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

-- A new mood starts a new soothing round, and the partner hears about it.
create or replace function public.miyori_v3_checkin_share(room uuid, shared_day date, preset text)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); zone text; partner uuid;
begin
  select question_timezone into zone from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  if shared_day is distinct from (statement_timestamp() at time zone zone)::date then
    raise exception 'Shared check-in day has changed' using errcode = '22023';
  end if;
  insert into miyori_cloud.checkin_shares(couple_id,account_id,day,mood)
    values(room,actor,shared_day,preset)
    on conflict(couple_id,day,account_id) do update
      set mood = excluded.mood,shared_at = excluded.shared_at,
        soothe_act = null,soothe_step = 0,soothe_at = null,answer = null,answered_at = null
      where miyori_cloud.checkin_shares.mood <> excluded.mood;
  if found then
    perform miyori_cloud.checkin_signal(room);
    select m.account_id into partner from miyori_cloud.members m
      where m.couple_id = room and m.left_at is null and m.account_id <> actor;
    if partner is not null then
      perform miyori_cloud.add_notice(room, partner, 'mood_shared', null, gen_random_uuid(), preset);
    end if;
  end if;
end;
$$;

-- The partner soothes today's mood of the other person.
create function public.miyori_v3_checkin_soothe(room uuid, shared_day date, act text)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); zone text; target miyori_cloud.checkin_shares;
begin
  select question_timezone into zone from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  if shared_day is distinct from (statement_timestamp() at time zone zone)::date then
    raise exception 'Shared check-in day has changed' using errcode = '22023';
  end if;
  select * into target from miyori_cloud.checkin_shares s
    where s.couple_id = room and s.day = shared_day and s.account_id <> actor
    for update;
  if target.account_id is null
    or target.mood not in ('angry','sad','tired','stressed','lonely','missing','anxious','overwhelmed') then
    raise exception 'Nothing to soothe' using errcode = '22023';
  end if;
  if target.answer in ('forgive','thanks')
    or target.soothe_at is not null and target.answer is null
    or target.soothe_step >= 3 then
    raise exception 'Wait for an answer' using errcode = '55000';
  end if;
  if target.mood = 'angry' and act not in ('sorry','sign','flowers','boba','gift')
    or target.mood <> 'angry' and act not in ('hug','tea','visit') then
    raise exception 'Invalid act' using errcode = '22023';
  end if;
  update miyori_cloud.checkin_shares s
    set soothe_act = act, soothe_step = s.soothe_step + 1, soothe_at = clock_timestamp(),
      answer = null, answered_at = null
    where s.couple_id = room and s.day = shared_day and s.account_id = target.account_id;
  perform miyori_cloud.checkin_signal(room);
  perform miyori_cloud.add_notice(room, target.account_id, 'mood_soothed', null, gen_random_uuid(), act);
end;
$$;

-- The upset person answers the latest act. The third angry act cannot be
-- refused, and comfort acts are only thanked.
create function public.miyori_v3_checkin_answer(room uuid, shared_day date, reply text)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); zone text; own miyori_cloud.checkin_shares; partner uuid;
begin
  select question_timezone into zone from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room,actor);
  if shared_day is distinct from (statement_timestamp() at time zone zone)::date then
    raise exception 'Shared check-in day has changed' using errcode = '22023';
  end if;
  select * into own from miyori_cloud.checkin_shares s
    where s.couple_id = room and s.day = shared_day and s.account_id = actor
    for update;
  if own.account_id is null or own.soothe_at is null or own.answer is not null then
    raise exception 'Nothing to answer' using errcode = '22023';
  end if;
  if own.mood = 'angry' and (reply not in ('forgive','notyet') or reply = 'notyet' and own.soothe_step >= 3)
    or own.mood <> 'angry' and reply <> 'thanks' then
    raise exception 'Invalid answer' using errcode = '22023';
  end if;
  update miyori_cloud.checkin_shares s
    set answer = reply, answered_at = clock_timestamp(),
      soothe_at = case when reply = 'notyet' then null else s.soothe_at end
    where s.couple_id = room and s.day = shared_day and s.account_id = actor;
  perform miyori_cloud.checkin_signal(room);
  select m.account_id into partner from miyori_cloud.members m
    where m.couple_id = room and m.left_at is null and m.account_id <> actor;
  if partner is not null then
    perform miyori_cloud.add_notice(room, partner, 'mood_answered', null, gen_random_uuid(), reply);
  end if;
end;
$$;

revoke all on function public.miyori_v3_checkin_soothe(uuid,date,text),
  public.miyori_v3_checkin_answer(uuid,date,text) from public, anon;
grant execute on function public.miyori_v3_checkin_soothe(uuid,date,text),
  public.miyori_v3_checkin_answer(uuid,date,text) to authenticated;
