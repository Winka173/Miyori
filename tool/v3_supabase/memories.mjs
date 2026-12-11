// Shared memories, comments, reactions and the media pipeline on a local
// Supabase stack (migration 0029). Enable with MIYORI_TEST_MEMORIES=1.
// The byte verification step needs the miyori-media Edge Function served
// locally: set MIYORI_TEST_MEDIA_EDGE_URL (loopback only) to run it.
import { createHash } from 'node:crypto';

export const flag = 'MIYORI_TEST_MEMORIES';

export default async function ({ assert, rpc, randomUUID, broadcast, first, linked, outsider, room, endpoint, key }) {
  const me = (await first.auth.getUser()).data.user.id;
  const digest = (data) => createHash('sha256').update(data).digest('hex');
  const bucket = (sdk) => sdk.storage.from('miyori-media');

  // A shared memory is an ordinary couple record with a validated payload.
  const memory = randomUUID();
  const secret = `Picnic ${randomUUID()}`;
  const push = (values, extra = {}) => rpc(first, 'push_plan', {
    room, entity: memory, op: randomUUID(), base: 0, kind: 'memory', values_json: values, removed: false, ...extra,
  });
  await assert.rejects(push({ title: secret, date: '2026-02-30' }), { code: '22023' });
  await assert.rejects(push({ title: secret, date: '2026-12-10', media: ['local.jpg'] }), { code: '22023' });
  assert.equal((await push({ title: secret, date: '2026-12-10', body: 'Strawberries' })).status, 'applied');
  const pulled = (await rpc(linked, 'pull_plans', { room, after_cursor: 0 })).records.find((r) => r.id === memory);
  assert.equal(pulled.kind, 'memory');
  assert.equal(pulled.payload.title, secret);

  // Comments and reactions: either member reads, only the author edits.
  const hint = broadcast(first, me, 'memories');
  assert.equal(await hint.status, 'SUBSCRIBED');
  const operation = randomUUID();
  const said = await rpc(linked, 'memory_comment', { room, memory, operation, message: 'Best day' });
  assert.equal(said.status, 'applied');
  assert.deepEqual(await hint.event, {});
  await hint.stop();
  assert.equal((await rpc(linked, 'memory_comment', { room, memory, operation, message: 'Best day' })).status, 'duplicate');
  await assert.rejects(rpc(linked, 'memory_comment', {
    room, memory, operation: randomUUID(), message: 'x'.repeat(501),
  }), { code: '22023' });
  await assert.rejects(rpc(outsider, 'memory_comment', {
    room, memory, operation: randomUUID(), message: 'hi',
  }), { code: '42501' });
  assert.equal(await rpc(first, 'memory_comment_edit', { room, comment: said.id, message: 'Not mine' }), false);
  assert.equal(await rpc(linked, 'memory_comment_edit', { room, comment: said.id, message: 'Best day ever' }), true);
  await assert.rejects(rpc(first, 'memory_react', { room, memory, reaction: 'angry' }), { code: '22023' });
  assert.equal(await rpc(first, 'memory_react', { room, memory, reaction: 'hug' }), 'applied');
  const feedback = await rpc(first, 'memory_feedback', { room, memory });
  assert.equal(feedback.comments.length, 1);
  assert.equal(feedback.comments[0].body, 'Best day ever');
  assert.equal(feedback.comments[0].mine, false);
  assert.deepEqual(feedback.reactions.map((r) => [r.reaction, r.mine]), [['hug', true]]);
  await assert.rejects(rpc(outsider, 'memory_feedback', { room, memory }), { code: '42501' });
  const inbox = await rpc(first, 'inbox', { room });
  assert.ok(inbox.some((n) => n.kind === 'memory_comment' && n.record_id === memory));
  assert.ok(!JSON.stringify(inbox).includes('Best day'));
  assert.ok((await rpc(linked, 'inbox', { room })).some((n) => n.kind === 'memory_reaction'));
  assert.equal(await rpc(linked, 'memory_comment_delete', { room, comment: said.id }), true);

  // Media: reserve within quota, upload only to the reserved path, nothing
  // is readable before verification and the server alone finalizes.
  const quota = await rpc(first, 'media_quota', { room });
  assert.ok(quota.limit > 0 && quota.used >= 0);
  await assert.rejects(rpc(outsider, 'media_quota', { room }), { code: '42501' });
  const voice = Buffer.alloc(3000, 7);
  const reserve = (sdk, op, extra = {}) => rpc(sdk, 'media_reserve', {
    room, operation: op, media_kind: 'audio', bytes: voice.length, digest: digest(voice),
    thumb: 0, thumb_digest: null, duration: 4000, ...extra,
  });
  await assert.rejects(reserve(first, randomUUID(), { duration: 181001 }), { code: '22023' });
  await assert.rejects(reserve(first, randomUUID(), { media_kind: 'video', bytes: 50_000_001, duration: 1000 }), { code: '22023' });
  await assert.rejects(reserve(outsider, randomUUID()), { code: '42501' });
  const op = randomUUID();
  const reserved = await reserve(first, op);
  assert.equal(reserved.status, 'reserved');
  assert.deepEqual(await reserve(first, op), reserved);
  assert.equal((await reserve(linked, randomUUID())).status, 'busy');
  const upload = (sdk, path, data, contentType = 'audio/mp4') =>
    bucket(sdk).upload(path, data, { contentType, upsert: false });
  assert((await upload(linked, reserved.path, voice)).error);
  assert((await upload(first, `${room}/${randomUUID()}.m4a`, voice)).error);
  assert((await upload(first, reserved.path, voice, 'text/html')).error);
  assert((await bucket(first).createSignedUploadUrl(reserved.path)).error);
  const tus = new URL('/storage/v1/upload/resumable', endpoint);
  const tusHeaders = {
    apikey: key,
    authorization: `Bearer ${(await first.auth.getSession()).data.session.access_token}`,
    'tus-resumable': '1.0.0',
  };
  const start = (size) => fetch(tus, {
    method: 'POST',
    headers: {
      ...tusHeaders,
      'upload-length': String(size),
      'upload-metadata': Object.entries({ bucketName: 'miyori-media', objectName: reserved.path, contentType: 'audio/mp4' })
        .map(([name, value]) => `${name} ${Buffer.from(value).toString('base64')}`).join(','),
    },
  });
  assert.equal((await start(voice.length + 1)).ok, false);
  const started = await start(voice.length);
  assert.equal(started.status, 201);
  const location = new URL(started.headers.get('location'), tus);
  assert.equal(location.origin, tus.origin);
  assert.equal((await fetch(location, {
    method: 'PATCH',
    headers: { ...tusHeaders, 'upload-offset': '0', 'content-type': 'application/offset+octet-stream' },
    body: voice,
  })).status, 204);
  assert((await upload(first, reserved.path, voice)).error);
  assert((await bucket(linked).download(reserved.path)).error);
  assert.deepEqual(await rpc(linked, 'media_info', { room, assets: [reserved.id] }), []);
  await assert.rejects(rpc(first, 'media_finalize', {
    room, asset: reserved.id, actor: me, verified_size: voice.length, verified_thumb: 0, verified_duration: 4000,
  }), { code: '42501' });
  await assert.rejects(rpc(first, 'media_cleanup_batch', {}), { code: '42501' });

  const thumb = Buffer.alloc(400, 5);
  const thumbOp = randomUUID();
  const image = await reserve(first, thumbOp, {
    media_kind: 'image', duration: null, thumb: thumb.length, thumb_digest: digest(thumb),
  });
  assert((await upload(first, image.thumb_path, Buffer.alloc(401), 'image/jpeg')).error);
  assert.equal((await upload(first, image.thumb_path, thumb, 'image/jpeg')).error, null);
  assert.equal(await rpc(first, 'media_remove', { room, operation: thumbOp }), true);

  const edge = process.env.MIYORI_TEST_MEDIA_EDGE_URL;
  if (edge) {
    const url = new URL(edge);
    assert(url.protocol === 'http:' && ['127.0.0.1', 'localhost'].includes(url.hostname),
      'Media Edge verification requires an isolated local function');
    const verify = async (sdk, asset) => fetch(url, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${(await sdk.auth.getSession()).data.session.access_token}`,
        'content-type': 'application/json',
      },
      body: JSON.stringify({ room, asset }),
    });
    assert.equal((await verify(linked, reserved.id)).status, 403);
    // These bytes are not an MPEG-4 file, so the server rejects and releases them.
    assert.equal((await verify(first, reserved.id)).status, 422);
    assert.deepEqual(await rpc(first, 'media_info', { room, assets: [reserved.id] }), []);
  } else {
    assert.equal(await rpc(first, 'media_remove', { room, operation: op }), true);
  }
  assert((await bucket(outsider).download(reserved.path)).error);

  // Deleting the memory removes its feedback; reads then report it missing.
  assert.equal((await rpc(first, 'push_plan', {
    room, entity: memory, op: randomUUID(), base: 1, kind: 'memory',
    values_json: { title: secret, date: '2026-12-10' }, removed: true,
  })).status, 'applied');
  await assert.rejects(rpc(linked, 'memory_feedback', { room, memory }), { code: 'P0002' });
}
