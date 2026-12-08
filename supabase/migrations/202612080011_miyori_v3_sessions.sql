create function public.miyori_v3_session_active() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from auth.sessions s
    where s.id = nullif(auth.jwt()->>'session_id','')::uuid
      and s.user_id = auth.uid()
      and (s.not_after is null or s.not_after > statement_timestamp())
  );
$$;

create or replace function miyori_cloud.account() returns uuid
language plpgsql stable set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not public.miyori_v3_session_active() then
    raise exception 'Cloud sign-in has ended' using errcode = '42501';
  end if;
  if public.miyori_v3_session_needs_factor() then
    raise exception 'Second factor required' using errcode = '42501';
  end if;
  return uid;
end;
$$;

create function public.miyori_v3_device_sessions() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
  current_id uuid := (auth.jwt()->>'session_id')::uuid;
begin
  return coalesce((
    select jsonb_agg(to_jsonb(d) order by d.current_device desc,d.last_active_at desc)
    from (
      select s.id = current_id as current_device, s.created_at,
        greatest(s.updated_at,s.created_at) as last_active_at,
        case
          when s.user_agent ilike '%Android%' then 'android'
          when s.user_agent ilike '%iPhone%' or s.user_agent ilike '%iPad%' then 'ios'
          when s.user_agent ilike 'Mozilla/%' then 'browser'
          else 'unknown'
        end as device
      from auth.sessions s
      where s.user_id = actor and (s.not_after is null or s.not_after > statement_timestamp())
      order by current_device desc,last_active_at desc,s.id
      limit 50
    ) d
  ),'[]'::jsonb);
end;
$$;

alter policy miyori_v3_receive_own_hint on realtime.messages using (
  extension = 'broadcast' and (select auth.uid()) is not null
  and topic = (select realtime.topic())
  and (select realtime.topic()) = 'miyori-v3:' || (select auth.uid())::text
  and (select public.miyori_v3_session_active())
  and not (select public.miyori_v3_session_needs_factor())
);
alter policy miyori_presence_read on realtime.messages using (
  extension in ('broadcast','presence') and topic = (select realtime.topic())
  and (select public.miyori_v3_session_active())
  and (select miyori_cloud.can_share_presence(realtime.topic()))
);
alter policy miyori_presence_write on realtime.messages with check (
  extension = 'presence' and topic = (select realtime.topic())
  and (select public.miyori_v3_session_active())
  and (select miyori_cloud.can_share_presence(realtime.topic()))
);

create policy miyori_photo_active_session on storage.objects as restrictive for all to authenticated
  using (bucket_id <> 'miyori-shared-photos' or (select public.miyori_v3_session_active()))
  with check (bucket_id <> 'miyori-shared-photos' or (select public.miyori_v3_session_active()));

revoke all on function public.miyori_v3_session_active(),public.miyori_v3_device_sessions()
  from public,anon,authenticated;
grant execute on function public.miyori_v3_session_active(),public.miyori_v3_device_sessions()
  to authenticated;
