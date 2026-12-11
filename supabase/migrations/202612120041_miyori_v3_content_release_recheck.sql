-- Bind each sealed release job to the revision being scheduled. Sealed writes
-- hold the couple lock, so they can replace an outstanding lease safely.
create or replace function miyori_cloud.schedule_job(room uuid, account uuid, job_kind text, key text,
  due timestamptz, zone text default null, details jsonb default '{}'::jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare result uuid; release_revision integer;
begin
  if job_kind = 'content_release' and jsonb_typeof(details) = 'object' then
    select r.revision into release_revision from miyori_cloud.sealed_records r
      where r.couple_id = room
        and r.id = case when details->>'record' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
          then (details->>'record')::uuid end
        and r.account_id = account and r.kind = details->>'kind'
        and r.kind in ('letter','capsule') and not r.deleted and r.release_at = due;
    details := details || jsonb_build_object('revision', release_revision);
  end if;
  if due is null or octet_length(coalesce(details, '{}'::jsonb)::text) > 2048
    or (zone is not null and (length(zone) > 128
      or not exists(select 1 from pg_timezone_names where name = zone))) then
    raise exception 'Invalid job' using errcode = '22023';
  end if;
  insert into miyori_cloud.scheduled_jobs(couple_id, account_id, kind, dedupe, due_at, time_zone, payload)
    values (room, account, job_kind, key, due, zone, coalesce(details, '{}'::jsonb))
  on conflict (couple_id, kind, dedupe) do update
    set due_at = excluded.due_at, time_zone = excluded.time_zone, payload = excluded.payload,
      account_id = excluded.account_id, status = 'pending', attempts = 0, last_error = null,
      finished_at = null, lease_id = null, lease_until = null, updated_at = now()
    where miyori_cloud.scheduled_jobs.status <> 'running'
      or (excluded.kind = 'content_release' and release_revision is not null)
  returning id into result;
  return result;
end;
$$;

-- Requeue outstanding legacy releases using the current sealed schedule and
-- clear their leases. Leave finished jobs and superseded failures untouched.
update miyori_cloud.scheduled_jobs j set
  payload = j.payload || jsonb_build_object('revision', r.revision),
  due_at = r.release_at, time_zone = r.time_zone,
  status = case when j.status = 'running' then 'pending' else j.status end,
  attempts = case when j.status = 'running' then 0 else j.attempts end,
  lease_id = null, lease_until = null, updated_at = now()
from miyori_cloud.sealed_records r
where j.kind = 'content_release' and j.status in ('pending','running','failed')
  and not (j.payload ? 'revision')
  and r.couple_id = j.couple_id and j.dedupe = r.id::text and j.payload->>'record' = j.dedupe
  and r.account_id = j.account_id and r.kind = j.payload->>'kind'
  and r.kind in ('letter','capsule') and not r.deleted and r.release_at is not null
  and (j.status <> 'failed' or r.updated_at <= j.updated_at);

-- The runner and admin retry both hold the couple lock before reading the
-- gate. It serializes this check with sealed writes and unpairing.
create function miyori_cloud.content_release_gate(job miyori_cloud.scheduled_jobs)
returns table(record_id uuid, record_kind text, release_at timestamptz, released boolean)
language sql stable set search_path = '' as $$
  select r.id, r.kind, g.release_at, g.released
  from miyori_cloud.sealed_records r
  cross join lateral miyori_cloud.sealed_gate(r.couple_id, r.id) g
  where r.couple_id = job.couple_id
    and r.id = case when job.payload->>'record' ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
      then (job.payload->>'record')::uuid end
    and r.account_id = job.account_id and r.kind = job.payload->>'kind'
    and r.kind in ('letter','capsule') and not r.deleted
    and to_jsonb(r.revision) = job.payload->'revision' and g.release_at is not null;
$$;
revoke all on function miyori_cloud.content_release_gate(miyori_cloud.scheduled_jobs)
  from public, anon, authenticated;

create or replace function miyori_cloud.job_content_release(job miyori_cloud.scheduled_jobs) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare gate record; member record;
begin
  select * into gate from miyori_cloud.content_release_gate(job);
  if not found then
    return jsonb_build_object('status', 'cancelled', 'reason', 'stale_release');
  end if;
  if not gate.released then
    -- A long runner statement can cross the release time seen by sealed_gate.
    -- Avoid immediately reclaiming the job with the same statement timestamp.
    return jsonb_build_object('status', 'reschedule', 'due_at',
      case when gate.release_at <= clock_timestamp() then clock_timestamp() + interval '1 minute'
        else gate.release_at end);
  end if;

  for member in select m.account_id from miyori_cloud.members m
    where m.couple_id = job.couple_id and m.left_at is null
      and (gate.record_kind = 'capsule' or m.account_id <> job.account_id) loop
    perform miyori_cloud.add_notice(job.couple_id, member.account_id, 'content_released', gate.record_id,
      md5(job.id::text || ':' || (job.payload->>'revision'))::uuid, gate.record_kind);
  end loop;
  return jsonb_build_object('status', 'done');
end;
$$;

create or replace function public.miyori_v3_admin_retry_job(job uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.admin('operator'); target miyori_cloud.scheduled_jobs;
  due timestamptz := now(); changed boolean := false;
begin
  -- Match the runner's lock order even if the job has yet to fail.
  perform 1 from miyori_cloud.couples where id = (
    select j.couple_id from miyori_cloud.scheduled_jobs j where j.id = job and j.kind = 'content_release'
  ) for share;
  select * into target from miyori_cloud.scheduled_jobs where id = job and status = 'failed' for update;
  if found then
    if target.kind = 'content_release' then
      select greatest(now(), g.release_at) into due from miyori_cloud.content_release_gate(target) g;
    end if;
    if due is not null then
      update miyori_cloud.scheduled_jobs set status = 'pending', attempts = 0, due_at = due,
        lease_until = null, lease_id = null, finished_at = null, last_error = null, updated_at = now()
        where id = target.id;
      changed := true;
    end if;
  end if;
  perform miyori_cloud.admin_log(actor, 'retry_job', job::text, jsonb_build_object('changed', changed));
  return changed;
end;
$$;
