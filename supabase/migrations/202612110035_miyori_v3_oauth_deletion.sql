-- Accounts that sign in with Google or Apple have no email code. A fresh
-- provider sign-in (amr method 'oauth', within 10 minutes, on a session
-- created in the same window) now confirms deletion as a fresh email code does.
create or replace function public.miyori_v3_request_account_deletion(receipt uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid();
  proof bytea := extensions.digest(receipt::text,'sha256');
  room uuid;
begin
  if actor is null or receipt is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  -- Same lock as create/join/leave, with all room locks taken in stable order.
  perform pg_advisory_xact_lock(hashtextextended(actor::text,917721));
  if exists(select 1 from miyori_cloud.account_deletions
    where receipt_hash = proof and account_id = actor) then
    return 'queued';
  end if;
  perform miyori_cloud.account();
  if not exists(
    select 1 from auth.sessions s
    where s.id = (auth.jwt()->>'session_id')::uuid and s.user_id = actor
      and s.created_at >= statement_timestamp() - interval '10 minutes'
  ) or not exists(
    select 1 from jsonb_array_elements(coalesce(auth.jwt()->'amr','[]'::jsonb)) method
    where method->>'method' in ('otp', 'oauth')
      and (method->>'timestamp')::bigint >= extract(epoch from statement_timestamp() - interval '10 minutes')
  ) then
    raise exception 'Verify a new email code first' using errcode = '42501';
  end if;
  insert into miyori_cloud.account_deletions(receipt_hash,account_id) values(proof,actor);
  for room in
    select c.id from miyori_cloud.couples c join miyori_cloud.members m on m.couple_id = c.id
    where m.account_id = actor order by c.id for update of c
  loop
    update miyori_cloud.couples set closed_at = clock_timestamp() where id = room and closed_at is null;
    update miyori_cloud.members set left_at = clock_timestamp() where couple_id = room and left_at is null;
    update miyori_cloud.invites set cancelled_at = clock_timestamp()
      where couple_id = room and consumed_at is null and cancelled_at is null;
  end loop;
  delete from miyori_cloud.notification_devices where account_id = actor;
  delete from auth.sessions where user_id = actor;
  return 'queued';
end;
$$;
