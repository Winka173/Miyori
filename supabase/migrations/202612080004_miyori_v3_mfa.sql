create function public.miyori_v3_session_needs_factor() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt()->>'aal', '') <> 'aal2' and exists (
    select 1 from auth.mfa_factors where user_id = auth.uid() and status = 'verified'
  );
$$;

revoke all on function public.miyori_v3_session_needs_factor() from public, anon, authenticated;
grant execute on function public.miyori_v3_session_needs_factor() to authenticated;

create or replace function miyori_cloud.account() returns uuid
language plpgsql stable set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if public.miyori_v3_session_needs_factor() then
    raise exception 'Second factor required' using errcode = '42501';
  end if;
  return uid;
end;
$$;

alter policy miyori_v3_receive_own_hint on realtime.messages using (
  extension = 'broadcast' and (select auth.uid()) is not null
  and (select realtime.topic()) = 'miyori-v3:' || (select auth.uid())::text
  and topic = (select realtime.topic())
  and not (select public.miyori_v3_session_needs_factor())
);
