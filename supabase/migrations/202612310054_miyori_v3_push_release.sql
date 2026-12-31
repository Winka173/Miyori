-- Waiting pushes follow what the recipient does.
--
-- 1. A notice read in the app is no news: its waiting pushes are cancelled.
--    Before, a notice read during quiet hours still rang in the morning.
-- 2. Changed quiet hours, mutes or the push switch are applied to waiting
--    pushes at once: the dispatcher claims them again and its gate decides.
--    Before, a push deferred to 08:00 stayed there after quiet hours were
--    turned off.
-- Rows a dispatcher holds on a live lease are left to it.

create function miyori_cloud.release_read_push() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update miyori_cloud.notification_outbox set state = 'cancelled', lease_id = null, leased_until = null,
    last_outcome = 'cancelled', finished_at = statement_timestamp()
    where notification_id = new.id and state = 'queued'
      and (leased_until is null or leased_until <= statement_timestamp());
  return null;
end;
$$;

create trigger miyori_notice_read after update of read_at on miyori_cloud.notifications
  for each row when (old.read_at is null and new.read_at is not null)
  execute function miyori_cloud.release_read_push();

create function miyori_cloud.release_deferred_push() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update miyori_cloud.notification_outbox o set next_attempt = statement_timestamp()
    from miyori_cloud.notification_devices d
    where d.id = o.device_id and d.account_id = new.account_id
      and o.state = 'queued' and o.attempts = 0 and o.next_attempt > statement_timestamp()
      and (o.leased_until is null or o.leased_until <= statement_timestamp());
  return null;
end;
$$;

create trigger miyori_push_rules after update on miyori_cloud.notification_preferences
  for each row when ((old.partner_updates, old.quiet_start, old.quiet_end, old.quiet_zone, old.muted)
    is distinct from (new.partner_updates, new.quiet_start, new.quiet_end, new.quiet_zone, new.muted))
  execute function miyori_cloud.release_deferred_push();

revoke all on function miyori_cloud.release_read_push(), miyori_cloud.release_deferred_push()
  from public, anon, authenticated;

-- 3. A shared memory or album is a memory, not a plan: its notice follows the
--    "Journal, memories & reactions" choice.
update miyori_cloud.record_kinds set notice_category = 'shared' where kind in ('memory', 'album');
