-- Private, account-scoped reconciliation hints. Domain payloads stay in RPCs.
-- Hosted projects own realtime.messages as supabase_realtime_admin with RLS
-- already on; only enable it where it is still off.
do $$ begin
  if not (select relrowsecurity from pg_class where oid = 'realtime.messages'::regclass) then
    alter table realtime.messages enable row level security;
  end if;
end $$;

create policy miyori_v3_receive_own_hint on realtime.messages for select to authenticated
using (
  extension = 'broadcast' and (select auth.uid()) is not null
  and (select realtime.topic()) = 'miyori-v3:' || (select auth.uid())::text
  and topic = (select realtime.topic())
);

create function miyori_cloud.signal_plan() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform realtime.send('{}'::jsonb, 'changed', 'miyori-v3:' || account_id::text, true)
    from miyori_cloud.members where couple_id = new.couple_id and left_at is null;
  return new;
end;
$$;

create function miyori_cloud.signal_membership() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    perform realtime.send('{}'::jsonb, 'changed', 'miyori-v3:' || new.account_id::text, true);
  else
    perform realtime.send('{}'::jsonb, 'changed', 'miyori-v3:' || account_id::text, true)
      from miyori_cloud.members where couple_id = new.couple_id and left_at is null;
  end if;
  return new;
end;
$$;

create trigger miyori_v3_plan_changed after insert or update on miyori_cloud.records
for each row execute function miyori_cloud.signal_plan();

create trigger miyori_v3_membership_changed after insert or update of left_at on miyori_cloud.members
for each row execute function miyori_cloud.signal_membership();

revoke all on function miyori_cloud.signal_plan(), miyori_cloud.signal_membership()
from public, anon, authenticated;
