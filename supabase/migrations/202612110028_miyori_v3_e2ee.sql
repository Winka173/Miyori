-- End-to-end encrypted Journal entries, Love Letters, Time Capsules and
-- capsule contributions (V3 spec section 7, server time gate of section 11).
--
-- The server never sees plaintext or private keys. It stores:
--   * public identity keys (Ed25519) per account and public device keys
--     (X25519) with an identity signature the clients verify;
--   * one ciphertext per record and one key envelope per recipient device;
--   * an Argon2id-wrapped account key backup that only the recovery secret
--     opens;
--   * encrypted attachment blobs in a private bucket.
-- Metadata is not end-to-end encrypted: who wrote a record, its kind, its
-- revision, its release time, its time zone, its size and when it changed are
-- visible to the server.
--
-- Release of scheduled letters and capsules is enforced here: before the
-- server clock reaches release_at nobody (sender included) receives the
-- ciphertext, an envelope or an attachment. This is server-enforced release,
-- not cryptographic proof against a malicious server or sender.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('miyori-sealed-files', 'miyori-sealed-files', false, 42000000, array['application/octet-stream']);

create table miyori_cloud.e2ee_identities (
  account_id uuid primary key references auth.users(id) on delete cascade,
  sign_public bytea not null check (octet_length(sign_public) = 32),
  generation integer not null check (generation between 1 and 1000),
  updated_at timestamptz not null default clock_timestamp()
);

create table miyori_cloud.e2ee_devices (
  id uuid primary key,
  account_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('device','recovery')),
  enc_public bytea not null check (octet_length(enc_public) = 32),
  label text not null default '' check (char_length(label) <= 40),
  status text not null default 'pending' check (status in ('pending','active','revoked')),
  certificate bytea check (certificate is null or octet_length(certificate) = 64),
  generation integer check (generation is null or generation between 1 and 1000),
  created_at timestamptz not null default clock_timestamp(),
  approved_at timestamptz,
  revoked_at timestamptz,
  check (status <> 'active' or (certificate is not null and generation is not null))
);
create index miyori_e2ee_devices_account on miyori_cloud.e2ee_devices(account_id, status);

-- Account keys for a device that is waiting for approval, encrypted by an
-- already approved device of the same account to the new device key.
create table miyori_cloud.e2ee_enrollments (
  device_id uuid primary key references miyori_cloud.e2ee_devices(id) on delete cascade,
  account_id uuid not null references auth.users(id) on delete cascade,
  sender_device uuid not null references miyori_cloud.e2ee_devices(id) on delete cascade,
  payload bytea not null check (octet_length(payload) between 60 and 400),
  expires_at timestamptz not null default clock_timestamp() + interval '1 day'
);

-- Argon2id parameters are bounded from below so a client cannot store a
-- backup that is cheap to brute force. The secret itself is 128 random bits.
create table miyori_cloud.e2ee_recovery (
  account_id uuid primary key references auth.users(id) on delete cascade,
  device_id uuid not null references miyori_cloud.e2ee_devices(id) on delete cascade,
  salt bytea not null check (octet_length(salt) between 16 and 32),
  memory integer not null check (memory between 19456 and 262144),
  iterations integer not null check (iterations between 1 and 8),
  parallelism integer not null check (parallelism between 1 and 4),
  wrapped bytea not null check (octet_length(wrapped) between 60 and 600),
  generation integer not null check (generation between 1 and 1000),
  updated_at timestamptz not null default clock_timestamp()
);

create table miyori_cloud.sealed_heads (
  couple_id uuid primary key references miyori_cloud.couples(id) on delete cascade,
  head bigint not null check (head >= 0)
);

create table miyori_cloud.sealed_records (
  couple_id uuid not null references miyori_cloud.couples(id) on delete cascade,
  id uuid not null,
  kind text not null check (kind in ('journal','letter','capsule','contribution')),
  account_id uuid not null,
  parent_id uuid,
  operation_id uuid not null,
  revision integer not null check (revision > 0),
  cursor bigint not null check (cursor > 0),
  release_at timestamptz,
  -- For a contribution: the capsule's release when it was written. The
  -- capsule author may move the capsule later, but never open it earlier.
  release_floor timestamptz,
  time_zone text check (time_zone is null or time_zone ~ '^[A-Za-z0-9_+/:-]{1,64}$'),
  deleted boolean not null default false,
  ciphertext bytea check (ciphertext is null or octet_length(ciphertext) between 28 and 196608),
  sender_device uuid,
  updated_at timestamptz not null default clock_timestamp(),
  primary key (couple_id, id),
  unique (couple_id, cursor),
  foreign key (couple_id, account_id) references miyori_cloud.members(couple_id, account_id),
  check (deleted = (ciphertext is null)),
  check ((kind = 'contribution') = (parent_id is not null)),
  check (kind in ('letter','capsule') or release_at is null),
  check (kind = 'contribution' or release_floor is null)
);
create index miyori_sealed_parent on miyori_cloud.sealed_records(couple_id, parent_id) where parent_id is not null;

create table miyori_cloud.sealed_envelopes (
  couple_id uuid not null,
  record_id uuid not null,
  revision integer not null check (revision > 0),
  device_id uuid not null references miyori_cloud.e2ee_devices(id) on delete cascade,
  sender_device uuid not null,
  envelope bytea not null check (octet_length(envelope) = 92),
  primary key (couple_id, record_id, device_id),
  foreign key (couple_id, record_id) references miyori_cloud.sealed_records(couple_id, id) on delete cascade
);
create index miyori_sealed_envelopes_device on miyori_cloud.sealed_envelopes(device_id);

create table miyori_cloud.sealed_files (
  id uuid primary key,
  couple_id uuid not null references miyori_cloud.couples(id) on delete cascade,
  record_id uuid not null,
  account_id uuid references auth.users(id) on delete set null,
  status text not null default 'reserved' check (status in ('reserved','ready','removed','purged')),
  -- Set when a pushed revision lists the file; unattached files stay unreadable.
  attached boolean not null default false,
  size_bytes bigint not null check (size_bytes between 0 and 42000000),
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null default clock_timestamp() + interval '45 minutes',
  purge_after timestamptz
);
create index miyori_sealed_files_record on miyori_cloud.sealed_files(couple_id, record_id);
create index miyori_sealed_files_usage on miyori_cloud.sealed_files(couple_id) include (size_bytes)
  where status <> 'purged';
create index miyori_sealed_files_cleanup on miyori_cloud.sealed_files(purge_after, expires_at)
  where status in ('reserved','removed');

alter table miyori_cloud.e2ee_identities enable row level security;
alter table miyori_cloud.e2ee_devices enable row level security;
alter table miyori_cloud.e2ee_enrollments enable row level security;
alter table miyori_cloud.e2ee_recovery enable row level security;
alter table miyori_cloud.sealed_heads enable row level security;
alter table miyori_cloud.sealed_records enable row level security;
alter table miyori_cloud.sealed_envelopes enable row level security;
alter table miyori_cloud.sealed_files enable row level security;
revoke all on miyori_cloud.e2ee_identities, miyori_cloud.e2ee_devices, miyori_cloud.e2ee_enrollments,
  miyori_cloud.e2ee_recovery, miyori_cloud.sealed_heads, miyori_cloud.sealed_records,
  miyori_cloud.sealed_envelopes, miyori_cloud.sealed_files from public, anon, authenticated;

-- Helpers ------------------------------------------------------------------

create function miyori_cloud.e2ee_bytes(value text, low integer, high integer) returns bytea
language plpgsql immutable set search_path = '' as $$
declare result bytea;
begin
  if value is null or char_length(value) > ((high + 2) / 3) * 4 + 4
     or value !~ '^[A-Za-z0-9+/]*={0,2}$' then
    raise exception 'Invalid key material' using errcode = '22023';
  end if;
  result := decode(value, 'base64');
  if octet_length(result) not between low and high then
    raise exception 'Invalid key material' using errcode = '22023';
  end if;
  return result;
exception when invalid_parameter_value or invalid_text_representation or data_exception then
  raise exception 'Invalid key material' using errcode = '22023';
end;
$$;

create function miyori_cloud.e2ee_text(value bytea) returns text
language sql immutable set search_path = '' as $$
  select translate(encode(value, 'base64'), E'\n', '')
$$;

create function miyori_cloud.e2ee_uuid(value jsonb) returns uuid
language plpgsql immutable set search_path = '' as $$
begin
  if jsonb_typeof(value) is distinct from 'string'
     or (value #>> '{}') !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
    raise exception 'Invalid identifier' using errcode = '22023';
  end if;
  return (value #>> '{}')::uuid;
end;
$$;

create function miyori_cloud.assert_sealed_couple(room uuid, actor uuid) returns void
language plpgsql stable set search_path = '' as $$
begin
  perform miyori_cloud.assert_member(room, actor);
  if (select count(*) from miyori_cloud.members where couple_id = room and left_at is null) <> 2 then
    raise exception 'Pair with your partner first' using errcode = '42501';
  end if;
end;
$$;

-- The caller's own approved device. Envelopes are only handed to the
-- addressed device, and only while it is active.
create function miyori_cloud.assert_own_device(device uuid, actor uuid, roles text[]) returns void
language plpgsql stable set search_path = '' as $$
begin
  if device is null or not exists (
    select 1 from miyori_cloud.e2ee_devices d
    where d.id = device and d.account_id = actor and d.status = 'active' and d.role = any(roles)
  ) then
    raise exception 'This device is not approved for encrypted content' using errcode = '42501';
  end if;
end;
$$;

-- Effective release of a record. Contributions follow their capsule and stay
-- hidden when the capsule is missing or deleted.
create function miyori_cloud.sealed_gate(room uuid, record uuid)
returns table(release_at timestamptz, released boolean)
language sql stable set search_path = '' as $$
  select
    case when r.kind = 'contribution' then greatest(p.release_at, r.release_floor) else r.release_at end,
    case when r.kind = 'contribution'
      then p.id is not null and not p.deleted and (p.release_at is null or p.release_at <= statement_timestamp())
        and (r.release_floor is null or r.release_floor <= statement_timestamp())
      else r.release_at is null or r.release_at <= statement_timestamp() end
  from miyori_cloud.sealed_records r
  left join miyori_cloud.sealed_records p on p.couple_id = r.couple_id and p.id = r.parent_id
  where r.couple_id = room and r.id = record
$$;

create function miyori_cloud.sealed_view(room uuid, record uuid, device uuid, actor uuid)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
      'id', r.id, 'kind', r.kind, 'account_id', r.account_id, 'parent_id', r.parent_id,
      'revision', r.revision, 'cursor', r.cursor, 'operation_id', r.operation_id,
      'release_at', g.release_at, 'time_zone', r.time_zone, 'deleted', r.deleted,
      'updated_at', r.updated_at, 'released', g.released and not r.deleted)
    || case when g.released and not r.deleted then jsonb_build_object(
         'body', miyori_cloud.e2ee_text(r.ciphertext))
         -- The envelope's own sender: re-wrapped envelopes come from the
         -- device that added them, not from the record's original sender.
         || coalesce((select jsonb_build_object('envelope', miyori_cloud.e2ee_text(e.envelope),
             'sender_device', e.sender_device)
           from miyori_cloud.sealed_envelopes e
           where e.couple_id = r.couple_id and e.record_id = r.id and e.device_id = device
             and e.revision = r.revision), '{}'::jsonb)
       else '{}'::jsonb end
    || case when r.account_id = actor and not r.deleted then jsonb_build_object('recipients',
         coalesce((select jsonb_agg(e.device_id order by e.device_id) from miyori_cloud.sealed_envelopes e
           where e.couple_id = r.couple_id and e.record_id = r.id and e.revision = r.revision), '[]'::jsonb))
       else '{}'::jsonb end
  from miyori_cloud.sealed_records r
  cross join lateral miyori_cloud.sealed_gate(r.couple_id, r.id) g
  where r.couple_id = room and r.id = record
$$;

create function miyori_cloud.sealed_storage_used(room uuid) returns bigint
language sql stable set search_path = '' as $$
  select coalesce(sum(size_bytes), 0)::bigint from miyori_cloud.sealed_files
  where couple_id = room and status <> 'purged'
$$;

-- Until couple_storage_used includes sealed_storage_used (the media migration
-- owns that function), add the sealed bytes here so quota is never undercounted
-- and never counted twice.
create function miyori_cloud.sealed_quota_used(room uuid) returns bigint
language plpgsql stable set search_path = '' as $$
begin
  if position('sealed_storage_used' in pg_get_functiondef('miyori_cloud.couple_storage_used(uuid)'::regprocedure)) > 0 then
    return miyori_cloud.couple_storage_used(room);
  end if;
  return miyori_cloud.couple_storage_used(room) + miyori_cloud.sealed_storage_used(room);
end;
$$;

-- Keys and devices ---------------------------------------------------------

create function public.miyori_v3_e2ee_device_register(device uuid, device_role text, enc_public text, label text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); key bytea; existing miyori_cloud.e2ee_devices;
begin
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 917728));
  if device is null or device_role is null or device_role not in ('device','recovery') or label is null
     or char_length(label) > 40 or label ~ '[[:cntrl:]\u200e\u200f\u202a-\u202e\u2066-\u2069]' then
    raise exception 'Invalid device' using errcode = '22023';
  end if;
  key := miyori_cloud.e2ee_bytes(enc_public, 32, 32);
  select * into existing from miyori_cloud.e2ee_devices where id = device;
  if found then
    if existing.account_id <> actor or existing.enc_public <> key or existing.role <> device_role then
      raise exception 'Device ID already used' using errcode = '23505';
    end if;
    return jsonb_build_object('status', existing.status);
  end if;
  if (select count(*) from miyori_cloud.e2ee_devices where account_id = actor) >= 64
     or (select count(*) from miyori_cloud.e2ee_devices
         where account_id = actor and status <> 'revoked' and role = device_role)
        >= (case when device_role = 'device' then 8 else 2 end) then
    raise exception 'Remove an old device first' using errcode = '54000';
  end if;
  insert into miyori_cloud.e2ee_devices(id, account_id, role, enc_public, label)
    values (device, actor, device_role, key, label);
  return jsonb_build_object('status', 'pending');
end;
$$;

-- Publishes a new identity key (generation 1) or rotates it. Every listed
-- device is certified under the new key in the same transaction. Devices
-- that were active and are not listed are revoked: they lose future access.
create function public.miyori_v3_e2ee_identity_set(sign_public text, next_generation integer, certificates jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); key bytea; known miyori_cloud.e2ee_identities;
  item jsonb; listed uuid[] := array[]::uuid[]; target uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 917728));
  key := miyori_cloud.e2ee_bytes(sign_public, 32, 32);
  if next_generation is null or next_generation not between 1 and 1000
     or jsonb_typeof(certificates) is distinct from 'array'
     or jsonb_array_length(certificates) not between 1 and 10 then
    raise exception 'Invalid identity' using errcode = '22023';
  end if;
  select * into known from miyori_cloud.e2ee_identities where account_id = actor for update;
  if found and known.generation = next_generation and known.sign_public = key then
    return jsonb_build_object('status', 'unchanged', 'generation', known.generation);
  end if;
  if next_generation <> coalesce(known.generation, 0) + 1 then
    return jsonb_build_object('status', 'stale', 'generation', known.generation);
  end if;
  for item in select value from jsonb_array_elements(certificates) loop
    if jsonb_typeof(item) <> 'object' or item - array['device','certificate'] <> '{}'::jsonb then
      raise exception 'Invalid certificate' using errcode = '22023';
    end if;
    target := miyori_cloud.e2ee_uuid(item->'device');
    if target = any(listed) or not exists (select 1 from miyori_cloud.e2ee_devices
        where id = target and account_id = actor and status <> 'revoked') then
      raise exception 'Invalid certificate' using errcode = '22023';
    end if;
    listed := listed || target;
    update miyori_cloud.e2ee_devices set status = 'active', generation = next_generation,
        certificate = miyori_cloud.e2ee_bytes(item->>'certificate', 64, 64),
        approved_at = clock_timestamp()
      where id = target;
  end loop;
  insert into miyori_cloud.e2ee_identities(account_id, sign_public, generation)
    values (actor, key, next_generation)
    on conflict (account_id) do update set sign_public = excluded.sign_public,
      generation = excluded.generation, updated_at = clock_timestamp();
  with gone as (
    update miyori_cloud.e2ee_devices set status = 'revoked', revoked_at = clock_timestamp()
      where account_id = actor and status = 'active' and not (id = any(listed))
      returning id
  ), dropped as (
    delete from miyori_cloud.sealed_envelopes where device_id in (select id from gone)
  )
  delete from miyori_cloud.e2ee_enrollments where device_id in (select id from gone);
  delete from miyori_cloud.e2ee_recovery r where r.account_id = actor and not exists (
    select 1 from miyori_cloud.e2ee_devices d where d.id = r.device_id and d.status = 'active');
  return jsonb_build_object('status', 'applied', 'generation', next_generation);
end;
$$;

create function public.miyori_v3_e2ee_device_certify(device uuid, certificate text, identity_generation integer)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); signature bytea;
begin
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 917728));
  signature := miyori_cloud.e2ee_bytes(certificate, 64, 64);
  if identity_generation is null or identity_generation <> (
      select generation from miyori_cloud.e2ee_identities where account_id = actor) then
    raise exception 'Your keys changed. Refresh and try again.' using errcode = '22023';
  end if;
  update miyori_cloud.e2ee_devices set status = 'active', certificate = signature,
      generation = identity_generation, approved_at = clock_timestamp()
    where id = device and account_id = actor and status <> 'revoked';
  return found;
end;
$$;

create function public.miyori_v3_e2ee_device_revoke(device uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 917728));
  update miyori_cloud.e2ee_devices set status = 'revoked', revoked_at = clock_timestamp()
    where id = device and account_id = actor and status <> 'revoked';
  if not found then return false; end if;
  delete from miyori_cloud.sealed_envelopes where device_id = device;
  delete from miyori_cloud.e2ee_enrollments where device_id = device or sender_device = device;
  delete from miyori_cloud.e2ee_recovery where account_id = actor and device_id = device;
  return true;
end;
$$;

create function public.miyori_v3_e2ee_directory(room uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); people uuid[];
begin
  if room is null then
    people := array[actor];
  else
    perform miyori_cloud.assert_member(room, actor);
    select array_agg(account_id order by slot) into people from miyori_cloud.members
      where couple_id = room and left_at is null;
  end if;
  return jsonb_build_object('now', statement_timestamp(), 'accounts', (
    select coalesce(jsonb_agg(jsonb_build_object(
      'account', p.id, 'mine', p.id = actor,
      'identity', (select jsonb_build_object('sign_public', miyori_cloud.e2ee_text(i.sign_public),
          'generation', i.generation, 'updated_at', i.updated_at)
        from miyori_cloud.e2ee_identities i where i.account_id = p.id),
      'devices', coalesce((select jsonb_agg(jsonb_build_object(
          'id', d.id, 'role', d.role, 'enc_public', miyori_cloud.e2ee_text(d.enc_public),
          'certificate', case when d.certificate is null then null else miyori_cloud.e2ee_text(d.certificate) end,
          'generation', d.generation, 'status', d.status, 'label', d.label,
          'created_at', d.created_at, 'approved_at', d.approved_at, 'revoked_at', d.revoked_at)
          order by d.created_at, d.id)
        from miyori_cloud.e2ee_devices d
        where d.account_id = p.id and (d.status = 'active' or (p.id = actor and (d.status = 'pending'
          or (d.status = 'revoked' and d.revoked_at > statement_timestamp() - interval '30 days'))))), '[]'::jsonb)
    ) order by p.ord), '[]'::jsonb)
    from unnest(people) with ordinality as p(id, ord)
  ));
end;
$$;

create function public.miyori_v3_e2ee_enroll(device uuid, sender uuid, payload text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); sealed bytea;
begin
  perform miyori_cloud.assert_own_device(sender, actor, array['device']);
  sealed := miyori_cloud.e2ee_bytes(payload, 60, 400);
  if device is null or device = sender or not exists (select 1 from miyori_cloud.e2ee_devices
      where id = device and account_id = actor and role = 'device' and status <> 'revoked') then
    raise exception 'This device cannot be approved' using errcode = '42501';
  end if;
  insert into miyori_cloud.e2ee_enrollments(device_id, account_id, sender_device, payload)
    values (device, actor, sender, sealed)
    on conflict (device_id) do update set sender_device = excluded.sender_device,
      payload = excluded.payload, expires_at = clock_timestamp() + interval '1 day';
  return true;
end;
$$;

create function public.miyori_v3_e2ee_enrollment(device uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  return (select jsonb_build_object('sender', e.sender_device,
      'sender_public', miyori_cloud.e2ee_text(s.enc_public),
      'sender_certificate', miyori_cloud.e2ee_text(s.certificate),
      'payload', miyori_cloud.e2ee_text(e.payload))
    from miyori_cloud.e2ee_enrollments e
    join miyori_cloud.e2ee_devices d on d.id = e.device_id and d.account_id = actor and d.status <> 'revoked'
    join miyori_cloud.e2ee_devices s on s.id = e.sender_device and s.account_id = actor and s.status = 'active'
    where e.device_id = device and e.account_id = actor and e.expires_at > clock_timestamp());
end;
$$;

create function public.miyori_v3_e2ee_enrollment_clear(device uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  delete from miyori_cloud.e2ee_enrollments where device_id = device and account_id = actor;
  return found;
end;
$$;

create function public.miyori_v3_e2ee_recovery_set(device uuid, salt text, memory integer,
  iterations integer, parallelism integer, wrapped text, identity_generation integer)
returns boolean language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); old uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 917728));
  perform miyori_cloud.assert_own_device(device, actor, array['recovery']);
  if memory is null or memory not between 19456 and 262144 or iterations is null or iterations not between 1 and 8
     or parallelism is null or parallelism not between 1 and 4 or identity_generation is null
     or identity_generation <> (select generation from miyori_cloud.e2ee_identities where account_id = actor) then
    raise exception 'Invalid recovery parameters' using errcode = '22023';
  end if;
  insert into miyori_cloud.e2ee_recovery(account_id, device_id, salt, memory, iterations, parallelism, wrapped, generation)
    values (actor, device, miyori_cloud.e2ee_bytes(salt, 16, 32), memory, iterations, parallelism,
      miyori_cloud.e2ee_bytes(wrapped, 60, 600), identity_generation)
    on conflict (account_id) do update set device_id = excluded.device_id, salt = excluded.salt,
      memory = excluded.memory, iterations = excluded.iterations, parallelism = excluded.parallelism,
      wrapped = excluded.wrapped, generation = excluded.generation, updated_at = clock_timestamp();
  for old in select id from miyori_cloud.e2ee_devices
      where account_id = actor and role = 'recovery' and status <> 'revoked' and id <> device loop
    update miyori_cloud.e2ee_devices set status = 'revoked', revoked_at = clock_timestamp() where id = old;
    delete from miyori_cloud.sealed_envelopes where device_id = old;
  end loop;
  return true;
end;
$$;

create function public.miyori_v3_e2ee_recovery_get()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  return (select jsonb_build_object('device', r.device_id, 'enc_public', miyori_cloud.e2ee_text(d.enc_public),
      'salt', miyori_cloud.e2ee_text(r.salt), 'memory', r.memory, 'iterations', r.iterations,
      'parallelism', r.parallelism, 'wrapped', miyori_cloud.e2ee_text(r.wrapped), 'generation', r.generation)
    from miyori_cloud.e2ee_recovery r
    join miyori_cloud.e2ee_devices d on d.id = r.device_id and d.status = 'active'
    where r.account_id = actor);
end;
$$;

-- Sealed records -----------------------------------------------------------

create function public.miyori_v3_sealed_push(room uuid, record uuid, operation uuid, base integer,
  record_kind text, parent uuid, release_time timestamptz, zone text, sender uuid, body text,
  envelopes jsonb, files uuid[], removed boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); old miyori_cloud.sealed_records;
  capsule miyori_cloud.sealed_records; result miyori_cloud.sealed_records;
  cipher bytea; next_cursor bigint; item jsonb; seen uuid[] := array[]::uuid[]; target uuid;
  sealed_box bytea; was_released boolean;
begin
  perform miyori_cloud.assert_sealed_couple(room, actor);
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_sealed_couple(room, actor);
  perform miyori_cloud.assert_own_device(sender, actor, array['device']);
  if record is null or operation is null or base is null or base < 0 or removed is null
     or record_kind is null or record_kind not in ('journal','letter','capsule','contribution')
     or (record_kind = 'contribution') <> (parent is not null)
     or (release_time is not null and (record_kind not in ('letter','capsule')
         or release_time > statement_timestamp() + interval '30 years'))
     or (zone is not null and zone !~ '^[A-Za-z0-9_+/:-]{1,64}$')
     or (release_time > statement_timestamp() and zone is null)
     or (files is not null and cardinality(files) > 16) then
    raise exception 'Invalid encrypted record' using errcode = '22023';
  end if;

  select * into old from miyori_cloud.sealed_records where couple_id = room and id = record for update;
  if found then
    if old.account_id <> actor then
      raise exception 'Only the author can change this record' using errcode = '42501';
    end if;
    if old.operation_id = operation then
      return jsonb_build_object('status', 'duplicate', 'revision', old.revision, 'cursor', old.cursor);
    end if;
    if old.revision <> base or old.kind <> record_kind or old.deleted
       or old.parent_id is distinct from parent then
      return jsonb_build_object('status', 'conflict',
        'record', miyori_cloud.sealed_view(room, record, null, actor));
    end if;
    select g.released into was_released from miyori_cloud.sealed_gate(room, record) g;
    if was_released and record_kind <> 'contribution' and not removed
       and release_time > statement_timestamp() then
      raise exception 'Released content cannot be sealed again' using errcode = '22023';
    end if;
  elsif base <> 0 then
    return jsonb_build_object('status', 'conflict', 'record', null);
  elsif removed then
    raise exception 'Nothing to delete' using errcode = '22023';
  elsif (select count(*) from miyori_cloud.sealed_records where couple_id = room) >= 5000 then
    raise exception 'Encrypted record allowance reached' using errcode = '54000';
  end if;

  if parent is not null then
    select * into capsule from miyori_cloud.sealed_records
      where couple_id = room and id = parent and kind = 'capsule' and not deleted;
    if not found and not removed then
      raise exception 'The capsule is unavailable' using errcode = '22023';
    end if;
  end if;

  if removed then
    if body is not null or coalesce(cardinality(files), 0) > 0
       or (jsonb_typeof(envelopes) = 'array' and jsonb_array_length(envelopes) > 0) then
      raise exception 'A deletion carries no content' using errcode = '22023';
    end if;
  else
    if body is null or char_length(body) > 262148 then
      raise exception 'Invalid encrypted record' using errcode = '22023';
    end if;
    cipher := miyori_cloud.e2ee_bytes(body, 28, 196608);
    if jsonb_typeof(envelopes) is distinct from 'array' or jsonb_array_length(envelopes) not between 1 and 24 then
      raise exception 'Invalid key envelopes' using errcode = '22023';
    end if;
    for item in select value from jsonb_array_elements(envelopes) loop
      if jsonb_typeof(item) <> 'object' or item - array['device','data'] <> '{}'::jsonb
         or jsonb_typeof(item->'data') is distinct from 'string' then
        raise exception 'Invalid key envelopes' using errcode = '22023';
      end if;
      target := miyori_cloud.e2ee_uuid(item->'device');
      if target = any(seen) or not exists (
          select 1 from miyori_cloud.e2ee_devices d
          join miyori_cloud.members m on m.account_id = d.account_id and m.couple_id = room and m.left_at is null
          where d.id = target and d.status = 'active') then
        raise exception 'Envelopes must address approved devices of this couple' using errcode = '22023';
      end if;
      sealed_box := miyori_cloud.e2ee_bytes(item->>'data', 92, 92);
      seen := seen || target;
    end loop;
    if exists (select 1 from unnest(coalesce(files, array[]::uuid[])) f(id)
        where f.id is null or not exists (select 1 from miyori_cloud.sealed_files s
          where s.id = f.id and s.couple_id = room and s.record_id = record
            and s.account_id = actor and s.status = 'ready'))
       or cardinality(coalesce(files, array[]::uuid[])) <> (select count(distinct f) from unnest(files) f) then
      raise exception 'Attach uploaded files first' using errcode = '22023';
    end if;
  end if;

  insert into miyori_cloud.sealed_heads(couple_id, head) values (room, 1)
    on conflict (couple_id) do update set head = miyori_cloud.sealed_heads.head + 1
    returning head into next_cursor;
  insert into miyori_cloud.sealed_records(couple_id, id, kind, account_id, parent_id, operation_id,
      revision, cursor, release_at, release_floor, time_zone, deleted, ciphertext, sender_device, updated_at)
    values (room, record, record_kind, actor, parent, operation, base + 1, next_cursor,
      case when removed then null else release_time end,
      case when record_kind = 'contribution' and not removed and capsule.release_at > statement_timestamp()
        then capsule.release_at end,
      case when removed then null else zone end,
      removed, cipher, case when removed then null else sender end, clock_timestamp())
    on conflict (couple_id, id) do update set operation_id = excluded.operation_id,
      revision = excluded.revision, cursor = excluded.cursor, release_at = excluded.release_at,
      release_floor = excluded.release_floor, time_zone = excluded.time_zone, deleted = excluded.deleted, ciphertext = excluded.ciphertext,
      sender_device = excluded.sender_device, updated_at = excluded.updated_at
    returning * into result;
  delete from miyori_cloud.sealed_envelopes where couple_id = room and record_id = record;
  if not removed then
    insert into miyori_cloud.sealed_envelopes(couple_id, record_id, revision, device_id, sender_device, envelope)
      select room, record, result.revision, miyori_cloud.e2ee_uuid(e->'device'), sender,
        decode(e->>'data', 'base64')
      from jsonb_array_elements(envelopes) e;
  end if;
  update miyori_cloud.sealed_files set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
    where couple_id = room and record_id = record and status in ('ready','reserved')
      and (removed or not (id = any(coalesce(files, array[]::uuid[]))))
      and (removed or status = 'ready');
  update miyori_cloud.sealed_files set attached = true
    where couple_id = room and record_id = record and status = 'ready' and not removed
      and id = any(coalesce(files, array[]::uuid[]));

  -- A deleted capsule hides its contributions for good; they are removed too.
  if removed and record_kind = 'capsule' then
    update miyori_cloud.sealed_files f set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
      from miyori_cloud.sealed_records c
      where c.couple_id = room and c.parent_id = record and f.couple_id = room and f.record_id = c.id
        and f.status in ('ready','reserved');
  end if;

  if record_kind in ('letter','capsule') then
    if not removed and release_time > statement_timestamp() then
      -- A job cancelled by an earlier edit would block re-enqueueing under the
      -- same dedupe key, so clear it first.
      delete from miyori_cloud.scheduled_jobs
        where couple_id = room and kind = 'content_release' and dedupe = record::text and status = 'cancelled';
      perform miyori_cloud.schedule_job(room, actor, 'content_release', record::text, release_time, zone,
        jsonb_build_object('record', record, 'kind', record_kind));
    else
      perform miyori_cloud.cancel_job(room, 'content_release', record::text);
    end if;
  end if;

  perform realtime.send('{}'::jsonb, 'sealed', 'miyori-v3:' || m.account_id::text, true)
    from miyori_cloud.members m where m.couple_id = room and m.left_at is null;
  return jsonb_build_object('status', 'applied', 'revision', result.revision, 'cursor', result.cursor,
    'record', miyori_cloud.sealed_view(room, record, null, actor));
end;
$$;

create function public.miyori_v3_sealed_pull(room uuid, device uuid, after_cursor bigint, page_limit integer default 50)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); head bigint; rows jsonb; last_cursor bigint;
begin
  if after_cursor is null or after_cursor < 0 or page_limit is null or page_limit not between 1 and 100 then
    raise exception 'Invalid page cursor' using errcode = '22023';
  end if;
  perform miyori_cloud.assert_member(room, actor);
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_member(room, actor);
  perform miyori_cloud.assert_own_device(device, actor, array['device','recovery']);
  select coalesce((select h.head from miyori_cloud.sealed_heads h where h.couple_id = room), 0) into head;
  if after_cursor > head then raise exception 'Cursor exceeds server state' using errcode = '22023'; end if;
  select coalesce(jsonb_agg(miyori_cloud.sealed_view(room, r.id, device, actor) order by r.cursor), '[]'::jsonb),
      coalesce(max(r.cursor), after_cursor)
    into rows, last_cursor from (
      select id, cursor from miyori_cloud.sealed_records where couple_id = room and cursor > after_cursor
      order by cursor limit page_limit
    ) r;
  return jsonb_build_object('records', rows, 'cursor', last_cursor, 'hasMore', last_cursor < head,
    'now', statement_timestamp());
end;
$$;

-- Re-reads specific records, for example once a release time has passed.
create function public.miyori_v3_sealed_open(room uuid, device uuid, records uuid[])
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account();
begin
  if records is null or cardinality(records) not between 1 and 50 then
    raise exception 'Invalid record list' using errcode = '22023';
  end if;
  perform miyori_cloud.assert_member(room, actor);
  perform miyori_cloud.assert_own_device(device, actor, array['device','recovery']);
  return jsonb_build_object('now', statement_timestamp(), 'records', coalesce((
    select jsonb_agg(miyori_cloud.sealed_view(room, r.id, device, actor) order by r.cursor)
    from miyori_cloud.sealed_records r where r.couple_id = room and r.id = any(records)), '[]'::jsonb));
end;
$$;

-- Adds envelopes for devices that were approved after a record was written.
-- The author may address any approved device of the couple. Anyone else may
-- only add envelopes for their own devices, and only after release. Existing
-- envelopes are never replaced.
create function public.miyori_v3_sealed_rewrap(room uuid, sender uuid, envelopes jsonb)
returns integer language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); item jsonb; added integer := 0; rows integer;
  target uuid; entry uuid; box bytea;
begin
  perform miyori_cloud.assert_sealed_couple(room, actor);
  perform 1 from miyori_cloud.couples where id = room for share;
  perform miyori_cloud.assert_sealed_couple(room, actor);
  perform miyori_cloud.assert_own_device(sender, actor, array['device']);
  if jsonb_typeof(envelopes) is distinct from 'array' or jsonb_array_length(envelopes) not between 1 and 100 then
    raise exception 'Invalid key envelopes' using errcode = '22023';
  end if;
  for item in select value from jsonb_array_elements(envelopes) loop
    if jsonb_typeof(item) <> 'object' or item - array['record','revision','device','data'] <> '{}'::jsonb
       or jsonb_typeof(item->'revision') is distinct from 'number' then
      raise exception 'Invalid key envelopes' using errcode = '22023';
    end if;
    entry := miyori_cloud.e2ee_uuid(item->'record');
    target := miyori_cloud.e2ee_uuid(item->'device');
    box := miyori_cloud.e2ee_bytes(item->>'data', 92, 92);
    insert into miyori_cloud.sealed_envelopes(couple_id, record_id, revision, device_id, sender_device, envelope)
      select room, r.id, r.revision, d.id, sender, box
      from miyori_cloud.sealed_records r
      join miyori_cloud.e2ee_devices d on d.id = target and d.status = 'active'
      join miyori_cloud.members m on m.account_id = d.account_id and m.couple_id = room and m.left_at is null
      cross join lateral miyori_cloud.sealed_gate(room, r.id) g
      where r.couple_id = room and r.id = entry and not r.deleted
        and r.revision = (item->>'revision')::numeric
        and (r.account_id = actor or (d.account_id = actor and g.released))
      on conflict (couple_id, record_id, device_id) do nothing;
    get diagnostics rows = row_count;
    added := added + rows;
  end loop;
  return added;
end;
$$;

-- Encrypted attachments ----------------------------------------------------

create function miyori_cloud.sealed_file_path(room uuid, file uuid)
returns text language sql immutable strict set search_path = '' as $$
  select room::text || '/' || file::text || '.bin';
$$;

-- Storage policies only. Uploads need the uploader's live reservation; reads
-- need a ready file of a released, undeleted record of the caller's couple.
create function miyori_cloud.sealed_file_access(object_name text, uploading boolean)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare actor uuid := auth.uid();
begin
  if actor is null or object_name is null
     or object_name !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.bin$'
     or not public.miyori_v3_session_active() or public.miyori_v3_session_needs_factor() then
    return false;
  end if;
  return exists (
    select 1 from miyori_cloud.sealed_files f
    join miyori_cloud.couples c on c.id = f.couple_id and c.closed_at is null
    join miyori_cloud.members m on m.couple_id = c.id and m.account_id = actor and m.left_at is null
    where f.id = substring(object_name from 38 for 36)::uuid
      and miyori_cloud.sealed_file_path(f.couple_id, f.id) = object_name
      and case when uploading
        then f.account_id = actor and f.status = 'reserved' and f.expires_at > statement_timestamp()
        else f.status = 'ready' and f.attached and exists (
          select 1 from miyori_cloud.sealed_records r
          cross join lateral miyori_cloud.sealed_gate(r.couple_id, r.id) g
          where r.couple_id = f.couple_id and r.id = f.record_id and not r.deleted and g.released)
      end
  );
end;
$$;

create policy miyori_sealed_reserved_upload on storage.objects for insert to authenticated
with check (bucket_id = 'miyori-sealed-files'
  and storage.allow_any_operation(array['object.upload'])
  and miyori_cloud.sealed_file_access(name, true));
create policy miyori_sealed_released_read on storage.objects for select to authenticated
using (bucket_id = 'miyori-sealed-files'
  and storage.allow_any_operation(array['object.get_authenticated', 'object.get_authenticated_info'])
  and miyori_cloud.sealed_file_access(name, false));

create function public.miyori_v3_sealed_file_prepare(room uuid, record uuid, file uuid, declared_size bigint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); existing miyori_cloud.sealed_files; owner uuid;
begin
  perform miyori_cloud.assert_sealed_couple(room, actor);
  perform 1 from miyori_cloud.couples where id = room for update;
  perform miyori_cloud.assert_sealed_couple(room, actor);
  if record is null or file is null or declared_size is null or declared_size not between 1 and 42000000 then
    raise exception 'Invalid attachment' using errcode = '22023';
  end if;
  select * into existing from miyori_cloud.sealed_files where id = file;
  if found then
    if existing.couple_id <> room or existing.record_id <> record or existing.account_id is distinct from actor then
      raise exception 'Attachment ID already used' using errcode = '23505';
    end if;
    if existing.status = 'reserved' and existing.expires_at <= clock_timestamp() then
      return jsonb_build_object('status', 'expired');
    end if;
    return jsonb_build_object('status', existing.status, 'path', miyori_cloud.sealed_file_path(room, file));
  end if;
  select account_id into owner from miyori_cloud.sealed_records where couple_id = room and id = record;
  if owner is not null and owner <> actor then
    raise exception 'Only the author can attach files' using errcode = '42501';
  end if;
  if (select count(*) from miyori_cloud.sealed_files
      where couple_id = room and record_id = record and status in ('reserved','ready')) >= 24
     or (select count(*) from miyori_cloud.sealed_files
      where couple_id = room and (status = 'reserved' or (status = 'ready' and not attached))) >= 48 then
    raise exception 'Too many attachments' using errcode = '54000';
  end if;
  if miyori_cloud.sealed_quota_used(room) + declared_size > miyori_cloud.couple_storage_limit(room) then
    return jsonb_build_object('status', 'quota');
  end if;
  insert into miyori_cloud.sealed_files(id, couple_id, record_id, account_id, size_bytes)
    values (file, room, record, actor, declared_size);
  return jsonb_build_object('status', 'reserved', 'path', miyori_cloud.sealed_file_path(room, file));
end;
$$;

create function public.miyori_v3_sealed_file_finish(room uuid, file uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare actor uuid := miyori_cloud.account(); result miyori_cloud.sealed_files; stored bigint;
begin
  perform miyori_cloud.assert_sealed_couple(room, actor);
  perform 1 from miyori_cloud.couples where id = room for update;
  select * into result from miyori_cloud.sealed_files
    where id = file and couple_id = room and account_id = actor for update;
  if not found then
    raise exception 'Attachment is unavailable' using errcode = '42501';
  end if;
  if result.status = 'ready' then return jsonb_build_object('status', 'ready'); end if;
  if result.status <> 'reserved' or result.expires_at <= clock_timestamp() then
    return jsonb_build_object('status', 'expired');
  end if;
  select (o.metadata->>'size')::bigint into stored from storage.objects o
    where o.bucket_id = 'miyori-sealed-files' and o.name = miyori_cloud.sealed_file_path(room, file)
      and coalesce(o.metadata->>'size', '') ~ '^[0-9]{1,12}$';
  if stored is null then return jsonb_build_object('status', 'missing'); end if;
  if stored not between 1 and result.size_bytes then
    -- Larger than reserved: the object is discarded by the cleanup worker.
    update miyori_cloud.sealed_files set status = 'removed', size_bytes = least(stored, 42000000),
      purge_after = clock_timestamp() where id = file;
    return jsonb_build_object('status', 'size');
  end if;
  update miyori_cloud.sealed_files set status = 'ready', size_bytes = stored where id = file;
  return jsonb_build_object('status', 'ready');
end;
$$;

create function public.miyori_v3_sealed_file_cleanup_batch()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  update miyori_cloud.sealed_files set status = 'removed', purge_after = clock_timestamp() + interval '5 minutes'
    where status = 'reserved' and expires_at <= clock_timestamp();
  update miyori_cloud.sealed_files set status = 'removed', purge_after = clock_timestamp()
    where status = 'ready' and not attached and created_at <= clock_timestamp() - interval '1 day';
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'path', miyori_cloud.sealed_file_path(couple_id, id))), '[]'::jsonb)
    into result from (
      select id, couple_id from miyori_cloud.sealed_files where status = 'removed' and purge_after <= clock_timestamp()
      order by purge_after, id limit 32
    ) pending;
  return result;
end;
$$;

create function public.miyori_v3_sealed_file_cleanup_ack(file uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  update miyori_cloud.sealed_files f set status = 'purged', size_bytes = 0
    where f.id = file and f.status = 'removed'
      and not exists (select 1 from storage.objects o where o.bucket_id = 'miyori-sealed-files'
        and o.name = miyori_cloud.sealed_file_path(f.couple_id, f.id));
  return found;
end;
$$;

revoke all on function miyori_cloud.e2ee_bytes(text,integer,integer), miyori_cloud.e2ee_text(bytea),
  miyori_cloud.e2ee_uuid(jsonb), miyori_cloud.assert_sealed_couple(uuid,uuid),
  miyori_cloud.assert_own_device(uuid,uuid,text[]), miyori_cloud.sealed_gate(uuid,uuid),
  miyori_cloud.sealed_view(uuid,uuid,uuid,uuid), miyori_cloud.sealed_storage_used(uuid),
  miyori_cloud.sealed_quota_used(uuid), miyori_cloud.sealed_file_path(uuid,uuid),
  miyori_cloud.sealed_file_access(text,boolean) from public, anon, authenticated;
grant execute on function miyori_cloud.sealed_file_access(text,boolean) to authenticated;

revoke all on function public.miyori_v3_e2ee_device_register(uuid,text,text,text),
  public.miyori_v3_e2ee_identity_set(text,integer,jsonb),
  public.miyori_v3_e2ee_device_certify(uuid,text,integer),
  public.miyori_v3_e2ee_device_revoke(uuid), public.miyori_v3_e2ee_directory(uuid),
  public.miyori_v3_e2ee_enroll(uuid,uuid,text), public.miyori_v3_e2ee_enrollment(uuid),
  public.miyori_v3_e2ee_enrollment_clear(uuid),
  public.miyori_v3_e2ee_recovery_set(uuid,text,integer,integer,integer,text,integer),
  public.miyori_v3_e2ee_recovery_get(),
  public.miyori_v3_sealed_push(uuid,uuid,uuid,integer,text,uuid,timestamptz,text,uuid,text,jsonb,uuid[],boolean),
  public.miyori_v3_sealed_pull(uuid,uuid,bigint,integer), public.miyori_v3_sealed_open(uuid,uuid,uuid[]),
  public.miyori_v3_sealed_rewrap(uuid,uuid,jsonb),
  public.miyori_v3_sealed_file_prepare(uuid,uuid,uuid,bigint), public.miyori_v3_sealed_file_finish(uuid,uuid),
  public.miyori_v3_sealed_file_cleanup_batch(), public.miyori_v3_sealed_file_cleanup_ack(uuid)
  from public, anon, authenticated;
grant execute on function public.miyori_v3_e2ee_device_register(uuid,text,text,text),
  public.miyori_v3_e2ee_identity_set(text,integer,jsonb),
  public.miyori_v3_e2ee_device_certify(uuid,text,integer),
  public.miyori_v3_e2ee_device_revoke(uuid), public.miyori_v3_e2ee_directory(uuid),
  public.miyori_v3_e2ee_enroll(uuid,uuid,text), public.miyori_v3_e2ee_enrollment(uuid),
  public.miyori_v3_e2ee_enrollment_clear(uuid),
  public.miyori_v3_e2ee_recovery_set(uuid,text,integer,integer,integer,text,integer),
  public.miyori_v3_e2ee_recovery_get(),
  public.miyori_v3_sealed_push(uuid,uuid,uuid,integer,text,uuid,timestamptz,text,uuid,text,jsonb,uuid[],boolean),
  public.miyori_v3_sealed_pull(uuid,uuid,bigint,integer), public.miyori_v3_sealed_open(uuid,uuid,uuid[]),
  public.miyori_v3_sealed_rewrap(uuid,uuid,jsonb),
  public.miyori_v3_sealed_file_prepare(uuid,uuid,uuid,bigint), public.miyori_v3_sealed_file_finish(uuid,uuid)
  to authenticated;
grant execute on function public.miyori_v3_sealed_file_cleanup_batch(), public.miyori_v3_sealed_file_cleanup_ack(uuid)
  to service_role;
