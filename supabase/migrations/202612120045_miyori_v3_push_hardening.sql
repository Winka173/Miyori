-- The dispatcher renders from the final authorization payload, including the
-- current device registration, without using any claim-time preview fields.
create or replace function public.miyori_v3_authorize_push_payload(notification uuid, device uuid, lease uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('notification_id', n.id, 'token', d.token, 'locale', d.locale,
      'kind', n.kind, 'category', n.category, 'record_kind', n.record_kind,
      'preview', coalesce(p.preview, 'generic'), 'badge', miyori_cloud.unread_notices(n.account_id))
    from miyori_cloud.notification_outbox o
    join miyori_cloud.notifications n on n.id = o.notification_id
    join miyori_cloud.notification_devices d on d.id = o.device_id
    left join miyori_cloud.notification_preferences p on p.account_id = n.account_id
    where o.notification_id = notification and o.device_id = device and o.lease_id = lease
      and o.state = 'queued' and o.leased_until > statement_timestamp()
      and miyori_cloud.push_gate(n.account_id, n.couple_id, n.category, n.created_at, o.device_id,
        statement_timestamp()) = statement_timestamp();
$$;

create or replace function public.miyori_v3_finish_push(notification uuid, device uuid, lease uuid, outcome text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare matched uuid;
begin
  if outcome is null or outcome not in ('provider_accepted','retry','failed','invalid_token','cancelled') then
    raise exception 'Invalid outcome' using errcode = '22023';
  end if;
  -- Check the deadline after obtaining the row lock, including when the
  -- current lease expires while this acknowledgement is waiting for the lock.
  perform 1 from miyori_cloud.notification_outbox o
    where o.notification_id = notification and o.device_id = device and o.lease_id = lease and o.state = 'queued'
    for update;
  if not found then return false; end if;
  update miyori_cloud.notification_outbox o
  set state = case when outcome in ('provider_accepted','cancelled') then outcome
                   when outcome = 'retry' and attempts < 5 then 'queued'
                   when outcome = 'retry' then 'dead_letter' else 'failed' end,
      next_attempt = statement_timestamp() + make_interval(secs => (30 * (1 << attempts)) + floor(random() * 30)::int),
      lease_id = null, leased_until = null,
      accepted_at = case when outcome = 'provider_accepted' then statement_timestamp() end,
      last_outcome = case when outcome = 'retry' and attempts >= 5 then 'attempts_exhausted' else outcome end,
      finished_at = case when outcome <> 'retry' or attempts >= 5 then statement_timestamp() end
  where o.notification_id = notification and o.device_id = device and o.lease_id = lease and o.state = 'queued'
    and o.leased_until > clock_timestamp()
  returning o.device_id into matched;
  if matched is not null and outcome = 'invalid_token' then
    delete from miyori_cloud.notification_devices where id = matched;
  end if;
  return matched is not null;
end;
$$;

-- A backlog of ordinary jobs must not put sign-in alerts at the end of the
-- next claim batch. Return the claimed jobs in the same order for the runner.
create or replace function miyori_cloud.claim_jobs(quantity integer default 50, lease interval default interval '2 minutes')
returns table (id uuid, lease_id uuid, kind text)
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
declare t timestamptz := clock_timestamp();
begin
  if quantity is null or quantity not between 1 and 500
    or lease is null or lease not between interval '10 seconds' and interval '30 minutes' then
    raise exception 'Invalid job claim' using errcode = '22023';
  end if;
  return query
  with due as (
    select j.id, j.due_at, (j.kind = 'security_sign_in') as security
    from miyori_cloud.scheduled_jobs j
    where j.kind in (select h.kind from miyori_cloud.job_handlers h)
      and ((j.status = 'pending' and j.due_at <= t) or (j.status = 'running' and j.lease_until <= t))
    order by security desc, j.due_at, j.id
    limit quantity
    for update of j skip locked
  ), claimed as (
    update miyori_cloud.scheduled_jobs j set status = 'running', lease_id = gen_random_uuid(),
      lease_until = t + lease, attempts = j.attempts + 1, updated_at = t
    from due where j.id = due.id
    returning j.id, j.lease_id, j.kind
  )
  select c.id, c.lease_id, c.kind from claimed c join due d on d.id = c.id
  order by d.security desc, d.due_at, d.id;
end;
$$;

create or replace function miyori_cloud.execute_job(job uuid, lease uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare j miyori_cloud.scheduled_jobs; h miyori_cloud.job_handlers; result jsonb; outcome text; code text;
  t timestamptz := clock_timestamp(); room uuid;
begin
  -- Match the unpairing and sealed-write lock order.
  select s.couple_id into room from miyori_cloud.scheduled_jobs s where s.id = job;
  if room is not null then
    perform 1 from miyori_cloud.couples where id = room for share;
  end if;
  select * into j from miyori_cloud.scheduled_jobs where id = job for update;
  if not found or j.status <> 'running' or lease is null or j.lease_id is distinct from lease
    or j.lease_until is null or j.lease_until <= clock_timestamp() then
    return 'skipped';
  end if;
  select * into h from miyori_cloud.job_handlers where kind = j.kind;
  if not found then
    update miyori_cloud.scheduled_jobs set status = 'pending', lease_id = null, lease_until = null,
      updated_at = t where id = j.id and lease_id = lease and lease_until > clock_timestamp();
    return 'skipped';
  end if;
  if j.attempts > h.max_attempts then
    update miyori_cloud.scheduled_jobs set status = 'failed', lease_id = null, lease_until = null,
      last_error = 'attempts_exhausted', finished_at = t, updated_at = t
      where id = j.id and lease_id = lease and lease_until > clock_timestamp();
    return case when found then 'failed' else 'skipped' end;
  end if;
  if h.needs_member and (
      (j.couple_id is not null and not exists(select 1 from miyori_cloud.couples c
        where c.id = j.couple_id and c.closed_at is null))
      or (j.couple_id is not null and j.account_id is not null and not exists(select 1 from miyori_cloud.members m
        where m.couple_id = j.couple_id and m.account_id = j.account_id and m.left_at is null))) then
    update miyori_cloud.scheduled_jobs set status = 'cancelled', lease_id = null, lease_until = null,
      last_error = 'membership_ended', finished_at = t, updated_at = t
      where id = j.id and lease_id = lease and lease_until > clock_timestamp();
    return case when found then 'cancelled' else 'skipped' end;
  end if;
  begin
    execute format('select %s($1)', h.handler::regproc) into result using j;
    outcome := coalesce(result->>'status', 'done');
    if outcome = 'reschedule' then
      update miyori_cloud.scheduled_jobs set status = 'pending', due_at = (result->>'due_at')::timestamptz,
        payload = coalesce(result->'payload', payload), time_zone = coalesce(result->>'time_zone', time_zone),
        attempts = 0, lease_id = null, lease_until = null, last_error = null, updated_at = t
        where id = j.id and lease_id = lease and status = 'running' and lease_until > clock_timestamp();
      outcome := 'rescheduled';
    elsif outcome = 'cancelled' then
      update miyori_cloud.scheduled_jobs set status = 'cancelled', lease_id = null, lease_until = null,
        last_error = left(result->>'reason', 60), finished_at = t, updated_at = t
        where id = j.id and lease_id = lease and status = 'running' and lease_until > clock_timestamp();
    else
      update miyori_cloud.scheduled_jobs set status = 'done', lease_id = null, lease_until = null,
        last_error = null, finished_at = t, updated_at = t
        where id = j.id and lease_id = lease and status = 'running' and lease_until > clock_timestamp();
      outcome := 'done';
    end if;
    -- Abort the handler's subtransaction along with the stale completion.
    if not found then raise sqlstate 'M0045'; end if;
  exception when sqlstate 'M0045' then
    return 'skipped';
  when others then
    -- Record only the SQLSTATE, never a message that could carry data.
    get stacked diagnostics code = returned_sqlstate;
    update miyori_cloud.scheduled_jobs set
      status = case when j.attempts >= h.max_attempts then 'failed' else 'pending' end,
      due_at = case when j.attempts >= h.max_attempts then j.due_at
        else t + make_interval(secs => least(3600, 30 * (1 << least(j.attempts, 7)))) end,
      lease_id = null, lease_until = null, last_error = 'sqlstate ' || code,
      finished_at = case when j.attempts >= h.max_attempts then t end, updated_at = t
      where id = j.id and lease_id = lease and status = 'running' and lease_until > clock_timestamp();
    if not found then return 'skipped'; end if;
    outcome := case when j.attempts >= h.max_attempts then 'failed' else 'retry' end;
  end;
  return outcome;
end;
$$;
