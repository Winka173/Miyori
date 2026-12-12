-- E2EE cloud writes are disabled for 1.0 pending identity hardening.
insert into miyori_cloud.feature_flags(key, enabled, description)
values ('e2ee_sync', false, 'Allow encrypted sync writes and device enrollment.')
on conflict (key) do update set enabled = false, updated_at = now();

create function miyori_cloud.e2ee_sync_enabled() returns boolean
language sql stable set search_path = '' as $$
  select coalesce((select enabled from miyori_cloud.feature_flags
    where key = 'e2ee_sync'), false);
$$;

create function miyori_cloud.require_e2ee_sync() returns void
language plpgsql stable set search_path = '' as $$
begin
  if not miyori_cloud.e2ee_sync_enabled() then
    raise exception 'Encrypted sync is disabled' using errcode = '42501';
  end if;
end;
$$;

revoke all on function miyori_cloud.e2ee_sync_enabled(),
  miyori_cloud.require_e2ee_sync() from public, anon, authenticated;

-- Add entry guards to the existing RPCs without duplicating their bodies
-- or changing their signatures, ownership or grants.
do $$
declare
  target regprocedure;
  guard text;
  definition text;
  guarded text;
begin
  for target, guard in
    select signature::regprocedure, entry_guard from (values
      ('public.miyori_v3_e2ee_device_register(uuid,text,text,text)', null),
      ('public.miyori_v3_e2ee_identity_set(text,integer,jsonb)', null),
      ('public.miyori_v3_e2ee_device_certify(uuid,text,integer)', null),
      ('public.miyori_v3_e2ee_enroll(uuid,uuid,text)', null),
      ('public.miyori_v3_e2ee_recovery_set(uuid,text,integer,integer,integer,text,integer)', null),
      ('public.miyori_v3_sealed_rewrap(uuid,uuid,jsonb)', null),
      ('public.miyori_v3_sealed_file_prepare(uuid,uuid,uuid,bigint)', null),
      ('public.miyori_v3_sealed_file_finish(uuid,uuid)', null),
      ('public.miyori_v3_sealed_push(uuid,uuid,uuid,integer,text,uuid,timestamptz,text,uuid,text,jsonb,uuid[],boolean)',
        'if removed is not true then perform miyori_cloud.require_e2ee_sync(); end if;'),
      ('miyori_cloud.sealed_file_access(text,boolean)',
        'if uploading and not miyori_cloud.e2ee_sync_enabled() then return false; end if;')
    ) as guards(signature, entry_guard)
  loop
    definition := pg_get_functiondef(target);
    guarded := regexp_replace(definition, E'\nbegin\r?\n', E'\nbegin\n  ' ||
      coalesce(guard, 'perform miyori_cloud.require_e2ee_sync();') || E'\n');
    if definition = guarded then
      raise exception 'Could not add encrypted sync guard to %', target;
    end if;
    execute guarded;
  end loop;
end;
$$;
