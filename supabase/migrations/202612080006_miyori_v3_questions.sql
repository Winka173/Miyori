alter table miyori_cloud.couples add column question_timezone text not null default 'UTC';

create table miyori_cloud.question_assignments (
  couple_id uuid not null references miyori_cloud.couples(id) on delete cascade,
  day date not null,
  prompt_id smallint not null check (prompt_id between 0 and 30),
  catalog_version smallint not null default 1 check (catalog_version = 1),
  primary key (couple_id,day)
);

create table miyori_cloud.question_answers (
  couple_id uuid not null,
  day date not null,
  account_id uuid not null references auth.users(id) on delete cascade,
  operation_id uuid not null,
  answer text not null check (length(trim(answer)) between 1 and 1200),
  submitted_at timestamptz not null default clock_timestamp(),
  primary key (couple_id,day,account_id),
  unique (couple_id,operation_id),
  foreign key (couple_id,day) references miyori_cloud.question_assignments(couple_id,day) on delete cascade
);
alter table miyori_cloud.question_assignments enable row level security;
alter table miyori_cloud.question_answers enable row level security;
revoke all on miyori_cloud.question_assignments,miyori_cloud.question_answers from public, anon, authenticated;

alter table miyori_cloud.notifications
  drop constraint notifications_kind_check,
  drop constraint notifications_check,
  add constraint miyori_notice_kind check (kind in ('partner_joined','plan_added','plan_changed','plan_removed','question_answered')),
  add constraint miyori_notice_record check ((kind in ('partner_joined','question_answered')) = (record_id is null));

create function miyori_cloud.question_prompt(day date) returns smallint
language sql immutable strict set search_path = '' as $$
  select (((day - date '2026-12-01') % 31 + 31) % 31)::smallint;
$$;

create function miyori_cloud.assert_paired(room uuid, actor uuid) returns void
language plpgsql stable set search_path = '' as $$
begin
  perform miyori_cloud.assert_member(room, actor);
  if (select count(*) from miyori_cloud.members
      where couple_id = room and left_at is null) <> 2 then
    raise exception 'Pair with your partner first' using errcode = '42501';
  end if;
end;
$$;

create function miyori_cloud.question_signal(room uuid) returns void
language sql set search_path = '' as $$
  select realtime.send('{}'::jsonb,'questions','miyori-v3:' || m.account_id::text,true)
  from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
$$;

create function public.miyori_v3_question_list(room uuid, before_day date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); zone text; today date; history jsonb;
begin
  select question_timezone into zone from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room, actor);
  today := (statement_timestamp() at time zone zone)::date;
  select coalesce(jsonb_agg(to_jsonb(q) order by q.day desc),'[]'::jsonb) into history
  from (
    select a.day, a.prompt_id, a.catalog_version,
      mine.answer as my_answer,
      case when mine.answer is not null then partner.answer end as partner_answer,
      (partner.account_id is not null) as partner_submitted
    from miyori_cloud.question_assignments a
    left join miyori_cloud.question_answers mine
      on mine.couple_id = a.couple_id and mine.day = a.day and mine.account_id = actor
    left join miyori_cloud.question_answers partner
      on partner.couple_id = a.couple_id and partner.day = a.day and partner.account_id <> actor
    where a.couple_id = room and (before_day is null or a.day < before_day)
    order by a.day desc limit 30
  ) q;
  return jsonb_build_object('today',today,'timezone',zone,
    'prompt_id',miyori_cloud.question_prompt(today),'catalog_version',1,'days',history);
end;
$$;

create function public.miyori_v3_question_submit(room uuid, answer_day date, operation uuid, response text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); zone text; today date; first_day date;
  prior miyori_cloud.question_answers;
begin
  select question_timezone into zone from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  if answer_day is null or operation is null or response is null or length(trim(response)) not between 1 and 1200 then
    raise exception 'Invalid answer' using errcode = '22023';
  end if;
  select * into prior from miyori_cloud.question_answers where couple_id = room and operation_id = operation;
  if found then
    if prior.account_id <> actor or prior.day <> answer_day or prior.answer <> trim(response) then
      raise exception 'Answer operation already used' using errcode = '23505';
    end if;
    return jsonb_build_object('status','submitted');
  end if;
  select * into prior from miyori_cloud.question_answers
    where couple_id = room and day = answer_day and account_id = actor;
  if found then
    return jsonb_build_object('status',case when prior.answer = trim(response) then 'submitted' else 'conflict' end);
  end if;

  today := (statement_timestamp() at time zone zone)::date;
  select max(joined_at at time zone zone)::date into first_day from miyori_cloud.members
    where couple_id = room and left_at is null;
  if answer_day > today or answer_day < greatest(today - 7,first_day) then
    return jsonb_build_object('status','outside_window');
  end if;

  insert into miyori_cloud.question_assignments(couple_id,day,prompt_id)
    values(room,answer_day,miyori_cloud.question_prompt(answer_day)) on conflict do nothing;
  insert into miyori_cloud.question_answers(couple_id,day,account_id,operation_id,answer)
    values(room,answer_day,actor,operation,trim(response));
  perform miyori_cloud.notify_partner(room,actor,'question_answered',null,operation);
  perform miyori_cloud.question_signal(room);
  return jsonb_build_object('status','submitted');
end;
$$;

create function public.miyori_v3_question_timezone(room uuid, zone text)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  if zone is null or length(zone) > 64 or not exists (select 1 from pg_timezone_names where name = zone) then
    raise exception 'Unknown time zone' using errcode = '22023';
  end if;
  update miyori_cloud.couples set question_timezone = zone where id = room and question_timezone <> zone;
  if found then perform miyori_cloud.question_signal(room); end if;
end;
$$;

revoke all on function miyori_cloud.question_prompt(date), miyori_cloud.question_signal(uuid),
  miyori_cloud.assert_paired(uuid,uuid)
  from public, anon, authenticated;
revoke all on function public.miyori_v3_question_list(uuid,date),
  public.miyori_v3_question_submit(uuid,date,uuid,text),public.miyori_v3_question_timezone(uuid,text)
  from public, anon, authenticated;
grant execute on function public.miyori_v3_question_list(uuid,date),
  public.miyori_v3_question_submit(uuid,date,uuid,text),public.miyori_v3_question_timezone(uuid,text)
  to authenticated;
