-- Store the deployed HTTPS function URL and a dedicated random credential in
-- Supabase Vault. Match the credential in the Edge Function's secret store.
select cron.schedule('miyori-v3-account-deletion', '* * * * *', $job$
  select net.http_post(
    url := endpoint.decrypted_secret,
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-miyori-cron', credential.decrypted_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 55000
  )
  from vault.decrypted_secrets endpoint, vault.decrypted_secrets credential
  where endpoint.name = 'miyori_deletion_url' and credential.name = 'miyori_deletion_cron_secret'
    and endpoint.decrypted_secret like 'https://%/functions/v1/delete-miyori-account'
    and exists (
      select 1 from miyori_cloud.account_deletions d
      where (d.account_id is not null and d.next_attempt_at <= statement_timestamp())
        or d.completed_at < statement_timestamp() - interval '30 days'
    );
$job$);
