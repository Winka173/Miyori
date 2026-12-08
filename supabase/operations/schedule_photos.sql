-- Install pg_cron, pg_net and Vault before scheduling. Set miyori_photo_url
-- and miyori_photo_cron_secret in Vault after deploying miyori-photos.
select cron.schedule('miyori-v3-photos', '*/15 * * * *', $job$
  select net.http_post(
    url := endpoint.decrypted_secret,
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-miyori-cron', credential.decrypted_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 55000
  )
  from vault.decrypted_secrets endpoint, vault.decrypted_secrets credential
  where endpoint.name = 'miyori_photo_url' and credential.name = 'miyori_photo_cron_secret'
    and endpoint.decrypted_secret like 'https://%/functions/v1/miyori-photos'
    and exists (
      select 1 from miyori_cloud.photos p
      where (p.status = 'reserved' and p.expires_at <= statement_timestamp())
         or (p.status = 'removed' and p.purge_after <= statement_timestamp())
    );
$job$);
select cron.schedule('miyori-v3-booth-expiry', '*/15 * * * *',
  'select miyori_cloud.expire_booth_sessions()');
