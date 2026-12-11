-- Run as the database owner after applying migration 0030 and enabling pg_cron.
-- One batched entry for every couple: each minute it claims due server jobs
-- (content release, anniversaries and kinds registered later in
-- miyori_cloud.job_handlers), runs them under leases for up to about 40
-- seconds and catches up after missed runs. Notices it creates are delivered
-- by the existing miyori-v3-push schedule (schedule_push.sql).
-- run_jobs commits after each claim and each job; pg_cron runs CALL as a
-- top-level statement so that transaction control is allowed.
select cron.schedule('miyori-v3-jobs', '* * * * *', 'call miyori_cloud.run_jobs(100)');

-- Pause: select cron.unschedule('miyori-v3-jobs');
-- Pending jobs stay queued and are caught up when the schedule resumes.
-- Manual run inside one transaction: select miyori_cloud.run_due_jobs(100);
-- Monitor: select miyori_cloud.job_health(); select miyori_cloud.notification_health();
