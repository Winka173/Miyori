-- Run as the database owner after enabling pg_cron.
select cron.schedule('miyori-v3-distance-expiry', '*/15 * * * *',
  'delete from miyori_cloud.distance_shares where expires_at <= statement_timestamp()');
