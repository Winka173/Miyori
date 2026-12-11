-- Account deletion also removes the account's sealed (E2EE) attachments.
-- Their objects live under <couple>/<file>.bin, so the couple prefix rule that
-- covers photos and media covers them too. The deletion worker removes the
-- listed objects from every bucket before the couple rows are cleared.
create or replace function miyori_cloud.account_deletion_objects(actor uuid) returns table(path text)
language sql stable set search_path = '' as $$
  select o.name from storage.objects o
  where o.bucket_id in ('miyori-shared-photos', 'miyori-media', 'miyori-sealed-files') and (
    o.owner_id = actor::text or exists (
      select 1 from miyori_cloud.members m
      where m.account_id = actor and m.couple_id::text = split_part(o.name,'/',1)
    )
  );
$$;
revoke all on function miyori_cloud.account_deletion_objects(uuid) from public, anon, authenticated;
