// Migration 0028: end-to-end encrypted records. The server stores only
// ciphertext, public keys and per-device key envelopes, and it hands out
// ciphertext, envelopes and attachments only after the server release time.
import { randomBytes, randomUUID } from 'node:crypto';

const b64 = (length, fill) => (fill == null ? randomBytes(length)
  : Buffer.alloc(length, fill)).toString('base64');

export default async function ({ sql, assert, rpc, identity, pair, newUser, outsider }) {
  const { room, x, y } = await pair();
  const device = (role = 'device') => ({ id: randomUUID(), role, key: b64(32) });
  const register = (d, label = 'Phone') =>
    rpc('e2ee_device_register', [d.id, d.role, d.key, label]);
  const publish = (generation, devices) => rpc('e2ee_identity_set',
    [b64(32), generation, JSON.stringify(devices.map((d) => ({ device: d.id, certificate: b64(64) })))],
    ['text', 'int', 'jsonb']);
  const envelope = (d) => ({ device: d.id, data: b64(92) });
  const push = (args) => rpc('sealed_push', [room, args.id, args.op ?? randomUUID(), args.base ?? 0,
    args.kind ?? 'letter', args.parent ?? null, args.release ?? null, args.zone ?? null, args.sender.id,
    args.removed ? null : (args.body ?? b64(120)),
    JSON.stringify(args.removed ? [] : args.envelopes), args.files ?? null, args.removed ?? false],
  ['uuid', 'uuid', 'uuid', 'int', 'text', 'uuid', 'timestamptz', 'text', 'uuid', 'text', 'jsonb', 'uuid[]', 'bool']);
  const pull = (d, after = 0) => rpc('sealed_pull', [room, d.id, after, 50], ['uuid', 'uuid', 'bigint', 'int']);
  const open = (d, ids) => rpc('sealed_open', [room, d.id, `{${ids.join(',')}}`], ['uuid', 'uuid', 'uuid[]']);
  const job = async (id) => {
    await sql.exec('reset role');
    return (await sql.query(`select id, status, kind, payload, due_at, time_zone from miyori_cloud.scheduled_jobs
      where couple_id = $1 and kind = 'content_release' and dedupe = $2`, [room, id])).rows[0];
  };
  const setSync = async (enabled) => {
    await sql.exec('reset role');
    await sql.query("update miyori_cloud.feature_flags set enabled = $1 where key = 'e2ee_sync'", [enabled]);
  };

  // Migration 0047 defaults to off and rejects every write that adds sync data.
  await sql.exec('reset role');
  assert.deepEqual((await sql.query("select enabled from miyori_cloud.feature_flags where key = 'e2ee_sync'")).rows,
    [{ enabled: false }]);
  const dx = device(); const dy = device();
  const disabled = { code: '42501', message: 'Encrypted sync is disabled' };
  const blockedRecord = randomUUID();
  const blockedFile = randomUUID();
  await identity(x);
  await assert.rejects(register(dx), disabled);
  await assert.rejects(publish(1, [dx]), disabled);
  await assert.rejects(rpc('e2ee_device_certify', [dx.id, b64(64), 1]), disabled);
  await assert.rejects(rpc('e2ee_enroll', [dx.id, dy.id, b64(120)]), disabled);
  await assert.rejects(rpc('e2ee_recovery_set', [dx.id, b64(16), 19456, 2, 1, b64(120), 1]), disabled);
  await assert.rejects(push({ id: blockedRecord, sender: dx, envelopes: [envelope(dx)] }), disabled);
  await assert.rejects(rpc('sealed_rewrap', [room, dx.id, '[]'], ['uuid', 'uuid', 'jsonb']), disabled);
  await assert.rejects(rpc('sealed_file_prepare', [room, blockedRecord, blockedFile, 4096]), disabled);
  await assert.rejects(rpc('sealed_file_finish', [room, blockedFile]), disabled);

  await setSync(true);
  // Device key registration bounds and the rest of the enabled flow.
  await identity(x);
  await assert.rejects(rpc('e2ee_device_register', [randomUUID(), 'device', b64(31), 'Phone']), { code: '22023' });
  await assert.rejects(rpc('e2ee_device_register', [randomUUID(), 'device', 'not base64!', 'Phone']), { code: '22023' });
  await assert.rejects(rpc('e2ee_device_register', [randomUUID(), 'admin', b64(32), 'Phone']), { code: '22023' });
  await assert.rejects(rpc('e2ee_device_register', [randomUUID(), 'device', b64(32), 'x'.repeat(41)]), { code: '22023' });
  await assert.rejects(rpc('e2ee_device_register', [randomUUID(), 'device', b64(32), 'tab\there']), { code: '22023' });
  assert.equal((await register(dx)).status, 'pending');
  assert.equal((await register(dx)).status, 'pending');
  await assert.rejects(rpc('e2ee_device_register', [dx.id, 'device', b64(32), 'Phone']), { code: '23505' });
  // An unapproved device cannot read or write.
  await assert.rejects(pull(dx), { code: '42501' });
  assert.equal((await rpc('e2ee_identity_set', [b64(32), 2, JSON.stringify([{ device: dx.id, certificate: b64(64) }])],
    ['text', 'int', 'jsonb'])).status, 'stale');
  await assert.rejects(rpc('e2ee_identity_set', [b64(32), 1, JSON.stringify([{ device: dx.id, certificate: b64(63) }])],
    ['text', 'int', 'jsonb']), { code: '22023' });
  assert.equal((await publish(1, [dx])).status, 'applied');
  const spare = [];
  for (let i = 0; i < 7; i++) {
    const d = device();
    await register(d);
    spare.push(d);
  }
  await assert.rejects(register(device()), { code: '54000' });

  await identity(y);
  await register(dy);
  assert.equal((await publish(1, [dy])).status, 'applied');
  // Someone else's device ID cannot be claimed or used.
  await assert.rejects(rpc('e2ee_device_register', [dx.id, 'device', dx.key, 'Phone']), { code: '23505' });
  await assert.rejects(pull(dx), { code: '42501' });

  const directory = await rpc('e2ee_directory', [room]);
  assert.equal(directory.accounts.length, 2);
  const partnerView = directory.accounts.find((a) => !a.mine);
  assert.equal(partnerView.account, x);
  assert.deepEqual(partnerView.devices.map((d) => d.id), [dx.id]);
  assert.equal(partnerView.identity.generation, 1);

  // Outsider denial.
  await identity(outsider);
  await assert.rejects(rpc('e2ee_directory', [room]), { code: '42501' });
  await assert.rejects(rpc('sealed_pull', [room, dx.id, 0, 50], ['uuid', 'uuid', 'bigint', 'int']), { code: '42501' });
  const od = device();
  await register(od);
  await publish(1, [od]);
  await assert.rejects(rpc('sealed_pull', [room, od.id, 0, 50], ['uuid', 'uuid', 'bigint', 'int']), { code: '42501' });

  // Scheduled letter: hidden until the server release time.
  await identity(x);
  const letter = randomUUID();
  const future = new Date(Date.now() + 86400000).toISOString();
  await assert.rejects(push({ id: letter, sender: dx, release: future, envelopes: [envelope(dx), envelope(dy)] }),
    { code: '22023' }, 'a future release needs a time zone');
  await assert.rejects(push({ id: letter, sender: dx, envelopes: [envelope(dx), envelope(od)] }), { code: '22023' });
  await assert.rejects(push({ id: letter, sender: dx, envelopes: [envelope(dx), envelope(dx)] }), { code: '22023' });
  await assert.rejects(push({ id: letter, sender: dx, envelopes: [] }), { code: '22023' });
  await assert.rejects(push({ id: letter, sender: dx, envelopes: [{ device: dy.id, data: b64(91) }] }), { code: '22023' });
  await assert.rejects(push({ id: letter, sender: dx, body: b64(196609), envelopes: [envelope(dy)] }), { code: '22023' });
  await assert.rejects(push({ id: letter, sender: dy, envelopes: [envelope(dy)] }), { code: '42501' });
  await assert.rejects(push({ id: letter, kind: 'journal', sender: dx, release: future, zone: 'Asia/Ho_Chi_Minh',
    envelopes: [envelope(dy)] }), { code: '22023' });
  const first = randomUUID();
  const sent = await push({ id: letter, op: first, sender: dx, release: future, zone: 'Asia/Ho_Chi_Minh',
    envelopes: [envelope(dx), envelope(dy)] });
  assert.equal(sent.status, 'applied');
  assert.equal(sent.revision, 1);
  assert.deepEqual(sent.record.recipients, [dx.id, dy.id].sort());
  assert.equal((await push({ id: letter, op: first, sender: dx, release: future, zone: 'Asia/Ho_Chi_Minh',
    envelopes: [envelope(dx), envelope(dy)] })).status, 'duplicate');
  let queued = await job(letter);
  assert.equal(queued.status, 'pending');
  assert.deepEqual(queued.payload, { record: letter, kind: 'letter', revision: 1 });
  assert.equal(queued.time_zone, 'Asia/Ho_Chi_Minh');

  // The sender's own devices are gated too.
  await identity(x);
  let mine = (await pull(dx)).records.find((r) => r.id === letter);
  assert.equal(mine.released, false);
  assert.equal(mine.body, undefined);
  assert.equal(mine.envelope, undefined);

  await identity(y);
  let page = await pull(dy);
  let seen = page.records.find((r) => r.id === letter);
  assert.equal(seen.released, false);
  assert.equal(seen.body, undefined);
  assert.equal(seen.envelope, undefined);
  assert.equal(seen.recipients, undefined);
  assert.ok(page.now);
  assert.equal((await open(dy, [letter])).records[0].body, undefined);

  // Contributions follow their capsule's gate.
  await identity(x);
  const capsule = randomUUID();
  assert.equal((await push({ id: capsule, kind: 'capsule', sender: dx, release: future, zone: 'UTC',
    envelopes: [envelope(dx), envelope(dy)] })).status, 'applied');
  await identity(y);
  const part = randomUUID();
  await assert.rejects(push({ id: part, kind: 'contribution', parent: randomUUID(), sender: dy,
    envelopes: [envelope(dy)] }), { code: '22023' });
  assert.equal((await push({ id: part, kind: 'contribution', parent: capsule, sender: dy,
    envelopes: [envelope(dx), envelope(dy)] })).status, 'applied');
  assert.equal((await open(dy, [part])).records[0].released, false);

  // Moving the release time (as the clock would) releases content to the
  // addressed devices only.
  await sql.exec('reset role');
  await sql.query(`update miyori_cloud.sealed_records set release_at = now() - interval '1 minute'
    where couple_id = $1 and id = any($2::uuid[])`, [room, `{${letter},${capsule}}`]);
  await identity(y);
  seen = (await open(dy, [letter])).records[0];
  assert.equal(seen.released, true);
  assert.ok(seen.body.length > 100);
  assert.equal(Buffer.from(seen.envelope, 'base64').length, 92);
  assert.equal(seen.sender_device, dx.id);
  // The capsule moved earlier, but the contribution keeps the release its
  // author saw when writing it.
  assert.equal((await open(dy, [part])).records[0].released, false);
  await sql.exec('reset role');
  await sql.query(`update miyori_cloud.sealed_records set release_floor = now() - interval '1 minute'
    where couple_id = $1 and id = $2`, [room, part]);
  await identity(y);
  assert.equal((await open(dy, [part])).records[0].released, true);
  await assert.rejects(open(dx, [letter]), { code: '42501' });
  // Released content cannot be sealed again.
  await identity(x);
  await assert.rejects(push({ id: letter, base: 1, sender: dx, release: future, zone: 'UTC',
    envelopes: [envelope(dy)] }), { code: '22023' });

  // Edits move or cancel the release job.
  const later = randomUUID();
  await push({ id: later, sender: dx, release: future, zone: 'UTC', envelopes: [envelope(dy)] });
  const original = await job(later);
  assert.equal(original.status, 'pending');
  await sql.query(`update miyori_cloud.scheduled_jobs set due_at = now() - interval '1 minute' where id = $1`,
    [original.id]);
  const lease = (await sql.query('select * from miyori_cloud.claim_jobs(50)')).rows.find((item) => item.id === original.id);
  assert.ok(lease);
  const moved = new Date(Date.now() + 2 * 86400000).toISOString();
  await identity(x);
  await push({ id: later, base: 1, sender: dx, release: moved, zone: 'Europe/Paris', envelopes: [envelope(dy)] });
  queued = await job(later);
  assert.equal(queued.id, original.id);
  assert.equal(queued.status, 'pending');
  assert.equal(queued.time_zone, 'Europe/Paris');
  assert.deepEqual(queued.payload, { record: later, kind: 'letter', revision: 2 });
  assert.equal(queued.due_at.toISOString(), moved);
  assert.equal((await sql.query('select miyori_cloud.execute_job($1, $2) as outcome',
    [original.id, lease.lease_id])).rows[0].outcome, 'skipped');
  assert.deepEqual((await sql.query('select id from miyori_cloud.notifications where record_id = $1', [later])).rows, []);
  await identity(x);
  assert.equal((await push({ id: later, base: 1, sender: dx, envelopes: [envelope(dy)] })).status, 'conflict');
  await push({ id: later, base: 2, sender: dx, envelopes: [envelope(dy)] });
  assert.equal((await job(later)).status, 'cancelled');
  await identity(x);
  await assert.rejects(push({ id: later, base: 3, sender: dx, release: future, zone: 'UTC',
    envelopes: [envelope(dy)] }), { code: '22023' }, 'released content stays released');
  const removed = await push({ id: later, base: 3, sender: dx, removed: true });
  assert.equal(removed.record.deleted, true);
  assert.equal((await job(later)).status, 'cancelled');
  await sql.exec('reset role');
  assert.equal((await sql.query('select count(*)::int as n from miyori_cloud.sealed_envelopes where record_id = $1',
    [later])).rows[0].n, 0);

  // Re-wrapping: an author may address any approved device of the couple;
  // a partner only their own devices, after release; nothing is replaced.
  await identity(y);
  const journal = randomUUID();
  await push({ id: journal, kind: 'journal', sender: dy, envelopes: [envelope(dy)] });
  await identity(x);
  const fresh = spare[0];
  assert.equal(await rpc('e2ee_device_certify', [fresh.id, b64(64), 1]), true);
  await assert.rejects(rpc('e2ee_device_certify', [spare[1].id, b64(64), 7]), { code: '22023' });
  const rewrap = (sender, items) => rpc('sealed_rewrap', [room, sender.id, JSON.stringify(items)], ['uuid', 'uuid', 'jsonb']);
  assert.equal(await rewrap(dx, [{ record: journal, revision: 1, device: fresh.id, data: b64(92) }]), 1);
  assert.equal(await rewrap(dx, [{ record: journal, revision: 1, device: fresh.id, data: b64(92) }]), 0);
  assert.equal(await rewrap(dx, [{ record: journal, revision: 1, device: dy.id, data: b64(92) }]), 0);
  const gated = randomUUID();
  await identity(y);
  await push({ id: gated, sender: dy, release: future, zone: 'UTC', envelopes: [envelope(dy)] });
  await identity(x);
  assert.equal(await rewrap(dx, [{ record: gated, revision: 1, device: fresh.id, data: b64(92) }]), 0);
  await identity(y);
  assert.equal(await rewrap(dy, [{ record: gated, revision: 1, device: fresh.id, data: b64(92) }]), 1);
  await identity(x);
  const rewrapped = (await pull(fresh)).records.find((r) => r.id === journal);
  assert.equal(Buffer.from(rewrapped.envelope, 'base64').length, 92);
  assert.equal(rewrapped.sender_device, dx.id, 'the envelope names the device that wrapped it');

  // Enrollment of a new device from an approved one.
  const newcomer = spare[1];
  await assert.rejects(rpc('e2ee_enroll', [newcomer.id, newcomer.id, b64(96)]), { code: '42501' });
  assert.equal(await rpc('e2ee_enroll', [newcomer.id, dx.id, b64(96)]), true);
  const enrollment = await rpc('e2ee_enrollment', [newcomer.id]);
  assert.equal(enrollment.sender, dx.id);
  assert.equal(enrollment.sender_public, dx.key);
  await identity(y);
  assert.equal(await rpc('e2ee_enrollment', [newcomer.id]), null);
  await identity(x);
  assert.equal(await rpc('e2ee_enrollment_clear', [newcomer.id]), true);

  // Recovery backup: bounded Argon2id parameters, owner only.
  const recovery = device('recovery');
  await register(recovery, '');
  await assert.rejects(rpc('e2ee_recovery_set', [recovery.id, b64(16), 19456, 2, 1, b64(120), 1]), { code: '42501' });
  assert.equal(await rpc('e2ee_device_certify', [recovery.id, b64(64), 1]), true);
  await assert.rejects(rpc('e2ee_recovery_set', [recovery.id, b64(16), 64, 1, 1, b64(120), 1]), { code: '22023' });
  await assert.rejects(rpc('e2ee_recovery_set', [recovery.id, b64(8), 19456, 2, 1, b64(120), 1]), { code: '22023' });
  assert.equal(await rpc('e2ee_recovery_set', [recovery.id, b64(16), 19456, 2, 1, b64(120), 1]), true);
  const backup = await rpc('e2ee_recovery_get');
  assert.equal(backup.device, recovery.id);
  assert.equal(backup.memory, 19456);
  await identity(y);
  assert.equal(await rpc('e2ee_recovery_get'), null);

  // Encrypted attachments: reservation, upload policy, verified size and the
  // release gate on reads.
  await identity(x);
  const fileRecord = randomUUID();
  const oversized = randomUUID();
  const file = randomUUID();
  await assert.rejects(rpc('sealed_file_prepare', [room, fileRecord, file, 42000001]), { code: '22023' });
  const reservation = await rpc('sealed_file_prepare', [room, fileRecord, oversized, 4096]);
  assert.equal(reservation.status, 'reserved');
  assert.equal(reservation.path, `${room}/${oversized}.bin`);
  // Storage policies run with OIDs bound at creation, as on Supabase, so they
  // are exercised through storage.objects rather than by calling the helper.
  const upload = async (user, name, size = 9000) => {
    await identity(user);
    try {
      await sql.query(`insert into storage.objects(bucket_id, name, metadata, owner_id)
        values ('miyori-sealed-files', $1, $3::jsonb, $2)`, [name, user, JSON.stringify({ size: String(size) })]);
      return true;
    } catch (error) {
      if (error.code !== '42501') throw error;
      return false;
    } finally {
      await sql.exec('reset role');
    }
  };
  const access = async (user, name, uploading) => {
    if (uploading) {
      const allowed = await upload(user, name);
      if (allowed) await sql.query(`delete from storage.objects where bucket_id = 'miyori-sealed-files' and name = $1`, [name]);
      return allowed;
    }
    await identity(user);
    return (await sql.query(`select count(*)::int as n from storage.objects
      where bucket_id = 'miyori-sealed-files' and name = $1`, [name])).rows[0].n === 1;
  };
  assert.equal(await access(y, reservation.path, true), false);
  assert.equal(await access(outsider, reservation.path, true), false);
  assert.equal(await access(x, `${room}/${randomUUID()}.bin`, true), false);
  await setSync(false);
  assert.equal(await access(x, reservation.path, true), false);
  await setSync(true);
  assert.equal(await access(x, reservation.path, true), true);
  await identity(x);
  assert.equal((await rpc('sealed_file_finish', [room, oversized])).status, 'missing');
  assert.equal(await upload(x, reservation.path), true);
  await identity(x);
  // A blob larger than its reservation is discarded, never counted as ready.
  assert.equal((await rpc('sealed_file_finish', [room, oversized])).status, 'size');
  assert.equal((await rpc('sealed_file_finish', [room, oversized])).status, 'expired');
  const cleanup = async () => {
    await sql.exec('reset role');
    await sql.exec('set role service_role');
    try { return await sql.query('select public.miyori_v3_sealed_file_cleanup_batch() as r'); }
    finally { await sql.exec('reset role'); }
  };
  assert.ok((await cleanup()).rows[0].r.some((item) => item.id === oversized));
  await identity(x);
  const kept = await rpc('sealed_file_prepare', [room, fileRecord, file, 4096]);
  assert.equal(kept.status, 'reserved');
  assert.equal(await upload(x, kept.path, 4000), true);
  await identity(x);
  assert.equal((await rpc('sealed_file_finish', [room, file])).status, 'ready');
  await assert.rejects(push({ id: fileRecord, sender: dx, files: `{${randomUUID()}}`, envelopes: [envelope(dy)] }), { code: '22023' });
  await push({ id: fileRecord, sender: dx, release: future, zone: 'UTC', files: `{${file}}`, envelopes: [envelope(dy)] });
  assert.equal(await access(y, kept.path, false), false);
  await sql.exec('reset role');
  await sql.query(`update miyori_cloud.sealed_records set release_at = now() - interval '1 second' where id = $1`, [fileRecord]);
  await setSync(false);
  assert.equal(await access(y, kept.path, false), true);
  assert.ok((await open(dy, [fileRecord])).records.some((record) => record.id === fileRecord));
  await identity(x);
  assert.equal((await rpc('e2ee_recovery_get')).device, recovery.id);
  await setSync(true);
  assert.equal(await access(outsider, kept.path, false), false);
  await sql.exec('reset role');
  // The discarded blob counts until the worker deletes it.
  assert.equal((await sql.query('select miyori_cloud.sealed_storage_used($1)::int as n', [room])).rows[0].n, 13000);
  await sql.query(`delete from storage.objects where bucket_id = 'miyori-sealed-files' and name = $1`, [reservation.path]);
  await sql.exec('set role service_role');
  assert.equal((await sql.query('select public.miyori_v3_sealed_file_cleanup_ack($1) as ok', [oversized])).rows[0].ok, true);
  await sql.exec('reset role');
  assert.equal((await sql.query('select miyori_cloud.sealed_storage_used($1)::int as n', [room])).rows[0].n, 4000);
  assert.ok(Number((await sql.query('select miyori_cloud.sealed_quota_used($1) as n', [room])).rows[0].n) >= 4000);
  // Removing the attachment from the next revision queues it for cleanup.
  await identity(x);
  await push({ id: fileRecord, base: 1, sender: dx, envelopes: [envelope(dy)] });
  assert.equal(await access(y, kept.path, false), false);

  // Revocation stops future access for that device.
  await identity(x);
  assert.equal(await rpc('e2ee_device_revoke', [fresh.id]), true);
  await assert.rejects(pull(fresh), { code: '42501' });
  await sql.exec('reset role');
  assert.equal((await sql.query('select count(*)::int as n from miyori_cloud.sealed_envelopes where device_id = $1',
    [fresh.id])).rows[0].n, 0);

  // Rotation re-certifies listed devices and revokes the rest.
  await identity(x);
  assert.equal((await publish(2, [dx, recovery])).status, 'applied');
  await assert.rejects(pull(newcomer), { code: '42501' });
  assert.equal((await pull(dx)).records.length > 0, true);

  // Private tables stay closed to clients.
  await identity(x);
  await assert.rejects(sql.query('select * from miyori_cloud.sealed_records'), { code: '42501' });
  await assert.rejects(sql.query('select * from miyori_cloud.e2ee_recovery'), { code: '42501' });

  // An old client can still delete its existing record while sync is off.
  await setSync(false);
  await identity(x);
  assert.equal((await push({ id: fileRecord, base: 2, sender: dx, removed: true })).status, 'applied');
  assert.ok((await pull(dx)).records.some((record) => record.id === fileRecord && record.deleted));
  await setSync(true);

  // Unpairing revokes access to the couple's encrypted records.
  await identity(y);
  await rpc('leave_couple', [room]);
  await assert.rejects(pull(dy), { code: '42501' });
  await identity(x);
  await assert.rejects(pull(dx), { code: '42501' });
  await assert.rejects(push({ id: randomUUID(), kind: 'journal', sender: dx, envelopes: [envelope(dx)] }), { code: '42501' });
  assert.equal(await access(x, reservation.path, false), false);
  await setSync(false);
  void newUser;
}
