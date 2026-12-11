-- Run as the database owner after enabling pg_cron. Admin audit rows are kept
-- for 400 days; the append-only trigger rejects deleting anything younger.
select cron.schedule('miyori-v3-admin-audit-retention', '17 3 * * *',
  $$delete from miyori_cloud.admin_audit where at < clock_timestamp() - interval '400 days'$$);
