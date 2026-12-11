-- Let the scheduler skip idle runs without changing any reservations.
create function miyori_cloud.sealed_file_cleanup_due()
returns boolean language sql stable set search_path = '' as $$
  select exists (
    select 1 from miyori_cloud.sealed_files f
    where (f.status = 'reserved' and f.expires_at <= statement_timestamp())
       or (f.status = 'ready' and not f.attached and f.created_at <= statement_timestamp() - interval '1 day')
       or (f.status = 'removed' and f.purge_after <= statement_timestamp())
  );
$$;
revoke all on function miyori_cloud.sealed_file_cleanup_due() from public, anon, authenticated;

-- Overlapping runs may acknowledge the same file. Release its quota only
-- after the grace period and once the Storage object is gone.
create or replace function public.miyori_v3_sealed_file_cleanup_ack(file uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  update miyori_cloud.sealed_files f set status = 'purged', size_bytes = 0
    where f.id = file and f.status in ('removed', 'purged')
      and f.purge_after <= statement_timestamp()
      and not exists (select 1 from storage.objects o where o.bucket_id = 'miyori-sealed-files'
        and o.name = miyori_cloud.sealed_file_path(f.couple_id, f.id));
  return found;
end;
$$;
