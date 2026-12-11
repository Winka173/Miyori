-- Media cleanup (migration 202612110029). Install pg_cron, pg_net and Vault
-- first. After deploying the miyori-media Edge Function, store its URL as
-- miyori_media_url and a random secret of at least 32 characters as
-- miyori_media_cron_secret in Vault, and set the same secret as the
-- MIYORI_MEDIA_CRON_SECRET function secret. The Edge request is skipped while
-- nothing is due.
select cron.schedule('miyori-v3-media', '*/15 * * * *', $job$
  select net.http_post(
    url := endpoint.decrypted_secret,
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-miyori-cron', credential.decrypted_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 55000
  )
  from vault.decrypted_secrets endpoint, vault.decrypted_secrets credential
  where endpoint.name = 'miyori_media_url' and credential.name = 'miyori_media_cron_secret'
    and endpoint.decrypted_secret like 'https://%/functions/v1/miyori-media'
    and (exists (
      select 1 from miyori_cloud.media_assets a
      where (a.status = 'reserved' and a.expires_at <= statement_timestamp())
         or (a.status = 'removed' and a.purge_after <= statement_timestamp())
         or (a.status = 'ready' and a.purpose = 'memory'
           and a.finalized_at < statement_timestamp() - interval '7 days'
           and not exists (select 1 from miyori_cloud.records r where r.couple_id = a.couple_id
             and r.kind = 'memory' and not r.deleted and r.payload->'assets' ? a.id::text))
    ) or exists (
      select 1 from storage.objects o
      where o.bucket_id = 'miyori-media' and not exists (
        select 1 from miyori_cloud.media_assets a
        where a.couple_id::text = split_part(o.name, '/', 1)
          and a.id::text = split_part(split_part(o.name, '/', 2), '.', 1)
          and a.status in ('reserved','ready','removed'))));
$job$);
