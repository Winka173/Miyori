-- Question catalog version 2: the bundled bilingual bank (lib/core/question_bank.dart)
-- with prompt ids 0..1070. Ids 0..30 are the version 1 prompts in the same order,
-- so every existing version 1 row stays valid and keeps its meaning.
--
-- Clients pass catalog => 2 to receive version 2 prompts. Older clients omit the
-- argument, get the defaulted catalog 1 and keep their exact previous behavior.
-- A day's assignment is fixed by its first answer; later answers keep it, and
-- each history row reports its own catalog_version.

alter table miyori_cloud.question_assignments
  drop constraint question_assignments_prompt_id_check,
  drop constraint question_assignments_catalog_version_check,
  add constraint question_assignments_catalog_prompt check (
    (catalog_version = 1 and prompt_id between 0 and 30)
    or (catalog_version = 2 and prompt_id between 0 and 1070)
  );

-- Mirrors cloudPromptForDay in lib/core/question_bank.dart: each 1071-day cycle
-- visits every prompt once (389 is coprime with 1071) and each cycle starts at
-- a different offset.
create function miyori_cloud.question_prompt_v2(day date) returns smallint
language sql immutable strict set search_path = '' as $$
  with k as (select (day - date '2026-12-01') as n),
  r as (select n, ((n % 1071) + 1071) % 1071 as slot from k)
  select ((slot * 389 + ((n - slot) / 1071) * 97) % 1071 + 1071) % 1071
  from r;
$$;

create function miyori_cloud.question_prompt(day date, catalog smallint) returns smallint
language sql immutable strict set search_path = '' as $$
  select case catalog
    when 2 then miyori_cloud.question_prompt_v2(day)
    else miyori_cloud.question_prompt(day) end;
$$;

drop function public.miyori_v3_question_list(uuid,date);
drop function public.miyori_v3_question_submit(uuid,date,uuid,text);

create function public.miyori_v3_question_list(room uuid, before_day date default null, catalog smallint default 1)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); zone text; today date; history jsonb;
begin
  select question_timezone into zone from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_paired(room, actor);
  if catalog is null or catalog not in (1,2) then
    raise exception 'Unknown question catalog' using errcode = '22023';
  end if;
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
    'prompt_id',miyori_cloud.question_prompt(today,catalog),'catalog_version',catalog,'days',history);
end;
$$;

create function public.miyori_v3_question_submit(room uuid, answer_day date, operation uuid, response text, catalog smallint default 1)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); zone text; today date; first_day date;
  prior miyori_cloud.question_answers;
begin
  select question_timezone into zone from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_paired(room, actor);
  if answer_day is null or operation is null or response is null or length(trim(response)) not between 1 and 1200
    or catalog is null or catalog not in (1,2) then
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

  insert into miyori_cloud.question_assignments(couple_id,day,prompt_id,catalog_version)
    values(room,answer_day,miyori_cloud.question_prompt(answer_day,catalog),catalog) on conflict do nothing;
  insert into miyori_cloud.question_answers(couple_id,day,account_id,operation_id,answer)
    values(room,answer_day,actor,operation,trim(response));
  perform miyori_cloud.notify_partner(room,actor,'question_answered',null,operation);
  perform miyori_cloud.question_signal(room);
  return jsonb_build_object('status','submitted');
end;
$$;

revoke all on function miyori_cloud.question_prompt_v2(date), miyori_cloud.question_prompt(date,smallint)
  from public, anon, authenticated;
revoke all on function public.miyori_v3_question_list(uuid,date,smallint),
  public.miyori_v3_question_submit(uuid,date,uuid,text,smallint)
  from public, anon, authenticated;
grant execute on function public.miyori_v3_question_list(uuid,date,smallint),
  public.miyori_v3_question_submit(uuid,date,uuid,text,smallint)
  to authenticated;
