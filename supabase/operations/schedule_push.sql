-- Run after provisioning the Edge Function and installing pg_cron, pg_net and Vault.
-- Vault entries: miyori_push_url (exact HTTPS Edge endpoint), miyori_push_cron_secret.
select cron.schedule('miyori-v3-push', '* * * * *', $job$
  select net.http_post(
    url := endpoint.decrypted_secret,
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-miyori-cron', credential.decrypted_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 55000
  )
  from vault.decrypted_secrets endpoint, vault.decrypted_secrets credential
  where endpoint.name = 'miyori_push_url' and credential.name = 'miyori_push_cron_secret'
    and endpoint.decrypted_secret like 'https://%/functions/v1/dispatch-miyori-push'
    and exists (
      select 1 from miyori_cloud.notification_outbox o
      where o.state = 'queued' and o.next_attempt <= statement_timestamp()
        and (o.leased_until is null or o.leased_until <= statement_timestamp())
    );
$job$);
