-- Thumb kiss: a private Realtime channel per couple where both partners can
-- broadcast touch points and track presence while the Thumb kiss page is open.
-- Nothing is stored; the channel name is a random uuid only members can read.
alter table miyori_cloud.couples
  add column if not exists touch_channel uuid not null default gen_random_uuid();

create or replace function miyori_cloud.can_touch(topic_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select not public.miyori_v3_session_needs_factor()
    and topic_name ~ '^miyori-touch:[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
    and exists (
      select 1 from miyori_cloud.couples c
      join miyori_cloud.members m on m.couple_id = c.id and m.left_at is null and m.account_id = auth.uid()
      join miyori_cloud.members other on other.couple_id = c.id and other.left_at is null
        and other.account_id <> m.account_id
      where c.closed_at is null and 'miyori-touch:' || c.touch_channel::text = topic_name
    );
$$;

create policy miyori_touch_read on realtime.messages for select to authenticated
  using (extension in ('broadcast','presence') and topic = (select realtime.topic())
    and (select public.miyori_v3_session_active())
    and (select miyori_cloud.can_touch(realtime.topic())));
create policy miyori_touch_write on realtime.messages for insert to authenticated
  with check (extension in ('broadcast','presence') and topic = (select realtime.topic())
    and (select public.miyori_v3_session_active())
    and (select miyori_cloud.can_touch(realtime.topic())));

create or replace function public.miyori_v3_touch_topic(room uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); channel uuid;
begin
  perform miyori_cloud.assert_paired(room,actor);
  select touch_channel into channel from miyori_cloud.couples where id = room;
  return 'miyori-touch:' || channel::text;
end;
$$;

revoke all on function miyori_cloud.can_touch(text) from public,anon,authenticated;
grant execute on function miyori_cloud.can_touch(text) to authenticated;
revoke all on function public.miyori_v3_touch_topic(uuid) from public,anon,authenticated;
grant execute on function public.miyori_v3_touch_topic(uuid) to authenticated;
