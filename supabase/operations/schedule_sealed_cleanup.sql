-- Run as the database owner after applying migration 202612120040 and
-- enabling pg_cron, pg_net and Vault. After deploying miyori-sealed-cleanup,
-- store its URL as miyori_sealed_cleanup_url in Vault. Set a random secret of
-- at least 32 characters as miyori_sealed_cleanup_cron_secret in Vault and
-- MIYORI_SEALED_CLEANUP_CRON_SECRET in the Edge Function.
select cron.schedule('miyori-v3-sealed-cleanup', '*/15 * * * *', $job$
  select net.http_post(
    url := endpoint.decrypted_secret,
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-miyori-cron', credential.decrypted_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 55000
  )
  from vault.decrypted_secrets endpoint, vault.decrypted_secrets credential
  where endpoint.name = 'miyori_sealed_cleanup_url' and credential.name = 'miyori_sealed_cleanup_cron_secret'
    and endpoint.decrypted_secret like 'https://%/functions/v1/miyori-sealed-cleanup'
    and miyori_cloud.sealed_file_cleanup_due();
$job$);
