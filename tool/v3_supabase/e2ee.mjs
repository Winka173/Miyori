// Migration 0028 against a real local Supabase stack: device keys, encrypted
// records, the server release gate, re-wrapping and private attachment
// storage. Key material here is random bytes; the server never sees or
// checks plaintext. Enable with MIYORI_TEST_E2EE=1.
import { randomBytes } from 'node:crypto';

export const flag = 'MIYORI_TEST_E2EE';

const b64 = (length) => randomBytes(length).toString('base64');

export default async function ({ assert, rpc, randomUUID, first, linked, outsider, room }) {
  const device = (role = 'device') => ({ id: randomUUID(), role, key: b64(32) });
  const register = (sdk, d) => rpc(sdk, 'e2ee_device_register',
    { device: d.id, device_role: d.role, enc_public: d.key, label: 'Test' });
  const publish = (sdk, generation, devices) => rpc(sdk, 'e2ee_identity_set', {
    sign_public: b64(32), next_generation: generation,
    certificates: devices.map((d) => ({ device: d.id, certificate: b64(64) })),
  });
  const push = (sdk, args) => rpc(sdk, 'sealed_push', {
    room, record: args.id, operation: randomUUID(), base: args.base ?? 0,
    record_kind: args.kind ?? 'letter', parent: null, release_time: args.release ?? null,
    zone: args.release ? 'Asia/Ho_Chi_Minh' : null, sender: args.sender.id,
    body: args.removed ? null : b64(256),
    envelopes: args.removed ? [] : args.to.map((d) => ({ device: d.id, data: b64(92) })),
    files: args.files ?? null, removed: args.removed ?? false,
  });

  // The stack is shared with other suites; an identity may already exist.
  const setUp = async (sdk) => {
    const d = device();
    await register(sdk, d);
    const mine = (await rpc(sdk, 'e2ee_directory', { room: null })).accounts[0];
    const generation = (mine.identity?.generation ?? 0) + 1;
    assert.equal((await publish(sdk, generation, [d])).status, 'applied');
    return d;
  };
  const a = await setUp(first);
  const b = await setUp(linked);

  await assert.rejects(rpc(outsider, 'e2ee_directory', { room }), { code: '42501' });
  await assert.rejects(rpc(outsider, 'sealed_pull', { room, device: a.id, after_cursor: 0 }), { code: '42501' });
  await assert.rejects(rpc(linked, 'sealed_pull', { room, device: a.id, after_cursor: 0 }), { code: '42501' });

  // A scheduled letter stays sealed for everyone until the server clock passes.
  const letter = randomUUID();
  const release = new Date(Date.now() + 8000).toISOString();
  assert.equal((await push(first, { id: letter, sender: a, to: [a, b], release })).status, 'applied');
  const before = (await rpc(linked, 'sealed_open', { room, device: b.id, records: [letter] })).records[0];
  assert.equal(before.released, false);
  assert.equal(before.body, undefined);
  assert.equal(before.envelope, undefined);
  await new Promise((resolve) => setTimeout(resolve, 9000));
  const after = (await rpc(linked, 'sealed_open', { room, device: b.id, records: [letter] })).records[0];
  assert.equal(after.released, true);
  assert.equal(Buffer.from(after.envelope, 'base64').length, 92);
  assert.equal(after.sender_device, a.id);

  // Encrypted attachments: reserved upload, verified size, gated read.
  const record = randomUUID();
  const file = randomUUID();
  const reservation = await rpc(first, 'sealed_file_prepare', { room, record, file, declared_size: 2048 });
  assert.equal(reservation.status, 'reserved');
  const blob = new Blob([randomBytes(2000)], { type: 'application/octet-stream' });
  assert.ok((await linked.storage.from('miyori-sealed-files').upload(reservation.path, blob)).error);
  assert.equal((await first.storage.from('miyori-sealed-files').upload(reservation.path, blob,
    { contentType: 'application/octet-stream' })).error, null);
  assert.equal((await rpc(first, 'sealed_file_finish', { room, file })).status, 'ready');
  const far = new Date(Date.now() + 86400000).toISOString();
  await push(first, { id: record, sender: a, to: [a, b], release: far, files: [file] });
  assert.ok((await linked.storage.from('miyori-sealed-files').download(reservation.path)).error);
  await push(first, { id: record, base: 1, sender: a, to: [a, b], removed: true });
  assert.ok((await outsider.storage.from('miyori-sealed-files').download(reservation.path)).error);

  // Re-wrapping for a second device of the partner, then revocation.
  const b2 = device();
  await register(linked, b2);
  const mine = (await rpc(linked, 'e2ee_directory', { room: null })).accounts[0];
  assert.equal(await rpc(linked, 'e2ee_device_certify',
    { device: b2.id, certificate: b64(64), identity_generation: mine.identity.generation }), true);
  assert.equal(await rpc(linked, 'sealed_rewrap', { room, sender: b.id,
    envelopes: [{ record: letter, revision: 1, device: b2.id, data: b64(92) }] }), 1);
  assert.equal((await rpc(linked, 'sealed_open', { room, device: b2.id, records: [letter] })).records[0].sender_device, b.id);
  assert.equal(await rpc(linked, 'e2ee_device_revoke', { device: b2.id }), true);
  await assert.rejects(rpc(linked, 'sealed_open', { room, device: b2.id, records: [letter] }), { code: '42501' });

  await push(first, { id: letter, base: 1, sender: a, removed: true });
  console.log('Encrypted records stayed sealed until server release, envelopes reached only addressed devices and attachments stayed private.');
}
