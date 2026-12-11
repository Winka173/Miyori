-- Couple Premium reconciliation (V3 §14): re-verifies active, grace, on-hold,
-- paused and pending subscriptions with the stores every 30 minutes, in
-- batches of 20, so a missed RTDN or App Store notification is corrected.
-- Run as the database owner after deploying miyori-store-notifications and
-- installing pg_cron, pg_net and Vault.
-- Vault entries: miyori_billing_reconcile_url (exact HTTPS endpoint ending in
-- /functions/v1/miyori-store-notifications/reconcile) and
-- miyori_billing_cron_secret (same value as the MIYORI_BILLING_CRON_SECRET
-- function secret, at least 32 characters).
select cron.schedule('miyori-v3-billing-reconcile', '*/30 * * * *', $job$
  select net.http_post(
    url := endpoint.decrypted_secret,
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-miyori-cron', credential.decrypted_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 55000
  )
  from vault.decrypted_secrets endpoint, vault.decrypted_secrets credential
  where endpoint.name = 'miyori_billing_reconcile_url' and credential.name = 'miyori_billing_cron_secret'
    and endpoint.decrypted_secret like 'https://%/functions/v1/miyori-store-notifications/reconcile'
    and exists (
      select 1 from miyori_cloud.store_purchases p
      where p.state in ('pending', 'active', 'grace', 'on_hold', 'paused')
        and (p.reconcile_lease is null or p.reconcile_lease < statement_timestamp())
        and (
          (p.plan = 'lifetime' and p.verified_at < statement_timestamp() - interval '7 days')
          or (p.plan = 'monthly' and p.verified_at < statement_timestamp() - interval '6 hours')
          or (p.plan = 'monthly' and p.expires_at < statement_timestamp() and p.verified_at < p.expires_at)
        )
    );
$job$);
