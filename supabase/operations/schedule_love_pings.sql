-- Run as the database owner after enabling pg_cron.
select cron.schedule('miyori-v3-love-pings', '* * * * *',
  'select miyori_cloud.ping_release_due()');
select cron.schedule('miyori-v3-presence-expiry', '*/15 * * * *',
  'delete from miyori_cloud.presence_leases where expires_at <= statement_timestamp()');
