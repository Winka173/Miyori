// Shared Memories, comments, reactions and the media pipeline (migrations
// 202612110029 and 202612120042): reservation bounds, quota, Storage policies,
// finalization, deduplication, the combined storage sum, shared memory and
// album validators, comment and reaction authorization, outsider denial,
// unpair revocation and cleanup.
const hex = (n) => n.toString(16).padStart(64, '0');

export default async function ({ sql, assert, rpc, push, identity, key, pair, outsider }) {
  const { room, x, y } = await pair();
  const reserve = (op, kind, bytes, digest, thumb = 0, thumbDigest = null, duration = null) =>
    rpc('media_reserve', [room, key(op), kind, bytes, digest, thumb, thumbDigest, duration],
      ['uuid', 'uuid', 'text', 'bigint', 'text', 'int', 'text', 'int']);
  const object = (name, mime, size, owner, sizeField = 'size') => sql.query(
    "insert into storage.objects(bucket_id,name,metadata,owner_id) values('miyori-media',$1,$2,$3)",
    [name, JSON.stringify({ mimetype: mime, [sizeField]: size }), owner]);
  const visible = async () => (await sql.query(
    "select name from storage.objects where bucket_id = 'miyori-media' order by name")).rows.map((r) => r.name);
  const finalize = (asset, actor, size, thumb, duration = null) => rpc('media_finalize',
    [room, asset, actor, size, thumb, duration], ['uuid', 'uuid', 'uuid', 'bigint', 'int', 'int']);
  const asService = () => sql.exec('reset role; set role service_role');

  // MIME, size, duration and thumbnail bounds.
  await identity(x);
  for (const args of [
    [9001, 'image', 6000001, hex(1)],
    [9001, 'gif', 100, hex(1)],
    [9001, 'image', 31, hex(1)],
    [9001, 'image', 1000, 'not-a-digest'],
    [9001, 'image', 1000, hex(1), 0, null, 1000],
    [9001, 'image', 1000, hex(1), 400001, hex(2)],
    [9001, 'image', 1000, hex(1), 400, null],
    [9001, 'audio', 1000, hex(1)],
    [9001, 'audio', 1000, hex(1), 0, null, 181001],
    [9001, 'audio', 6000001, hex(1), 0, null, 1000],
    [9001, 'audio', 1000, hex(1), 100, hex(2), 1000],
    [9001, 'video', 50000001, hex(1), 0, null, 1000],
    [9001, 'video', 1000, hex(1), 0, null, 61001],
  ]) {
    await assert.rejects(reserve(...args), { code: '22023' }, JSON.stringify(args));
  }

  const image = await reserve(9002, 'image', 5000, hex(3), 400, hex(4));
  assert.equal(image.status, 'reserved');
  assert.equal(image.path, `${room}/${image.id}.jpg`);
  assert.equal(image.thumb_path, `${room}/${image.id}.thumb.jpg`);
  assert.equal((await reserve(9002, 'image', 5000, hex(3), 400, hex(4))).id, image.id);
  await assert.rejects(reserve(9002, 'image', 5001, hex(3), 400, hex(4)), { code: '23505' });
  const voice = await reserve(9003, 'audio', 3000, hex(5), 0, null, 179500);
  assert.equal(voice.path, `${room}/${voice.id}.m4a`);
  assert.equal(voice.thumb_path, null);

  // Storage: only the uploader writes the generated paths of a live
  // reservation; nobody reads before finalization.
  await sql.exec("set storage.operation = 'storage.object.sign_upload_url'");
  await assert.rejects(object(image.path, 'image/jpeg', 5000, x, 'contentLength'), { code: '42501' });
  await sql.exec("set storage.operation = 'storage.tus.upload.create'");
  await assert.rejects(object(image.path, 'image/jpeg', 5001, x, 'contentLength'), { code: '42501' });
  // Storage rolls this preflight row back before it accepts bytes.
  await sql.exec('begin');
  await object(image.path, 'image/jpeg', 5000, x, 'contentLength');
  await sql.exec('rollback');
  await sql.exec("set storage.operation = 'storage.tus.upload.part'");
  await assert.rejects(object(image.path, 'image/jpeg', 5001, x), { code: '42501' });
  await assert.rejects(object(image.path, 'audio/mp4', 5000, x), { code: '42501' });
  await object(image.path, 'image/jpeg', 5000, x);
  await sql.exec("set storage.operation = 'storage.object.upload'");
  await assert.rejects(object(image.thumb_path, 'image/jpeg', 401, x, 'contentLength'), { code: '42501' });
  await assert.rejects(object(image.thumb_path, 'image/jpeg', 401, x), { code: '42501' });
  await assert.rejects(object(image.thumb_path, 'image/jpeg', undefined, x), { code: '42501' });
  await assert.rejects(object(image.thumb_path, 'image/jpeg', 'many', x), { code: '42501' });
  await sql.exec('begin');
  await object(image.thumb_path, 'image/jpeg', 400, x, 'contentLength');
  await sql.exec('rollback');
  await object(image.thumb_path, 'image/jpeg', 400, x);
  await assert.rejects(object(`${room}/${key(9100)}.jpg`, 'image/jpeg', 10, x), { code: '42501' });
  await assert.rejects(object(`${room}/${image.id}.mp4`, 'video/mp4', 10, x), { code: '42501' });
  await assert.rejects(object(`${room}/${image.id}.jpg/../x`, 'image/jpeg', 10, x), { code: '42501' });
  assert.deepEqual(await visible(), []);
  await identity(y);
  await assert.rejects(object(voice.path, 'audio/mp4', 3000, y), { code: '42501' });
  assert.deepEqual(await visible(), []);
  await assert.rejects(rpc('media_verification_claim', [room, image.id]), { code: '42501' });
  await identity(outsider);
  await assert.rejects(reserve(9004, 'image', 5000, hex(6)), { code: '42501' });
  await assert.rejects(rpc('media_quota', [room]), { code: '42501' });
  await assert.rejects(rpc('media_info', [room, [image.id]], ['uuid', 'uuid[]']), { code: '42501' });
  await assert.rejects(object(voice.path, 'audio/mp4', 3000, outsider), { code: '42501' });

  // Finalization is service-role only and checks the stored objects.
  await identity(x);
  const claim = await rpc('media_verification_claim', [room, image.id]);
  assert.equal(claim.sha256, hex(3));
  assert.equal(claim.mime, 'image/jpeg');
  // One verification at a time per upload.
  assert.equal((await rpc('media_verification_claim', [room, image.id])).status, 'busy');
  await sql.exec('reset role');
  await sql.query('update miyori_cloud.media_assets set verify_lease = null where id = $1', [image.id]);
  await identity(x);
  await assert.rejects(finalize(image.id, x, 5000, 400), { code: '42501' });
  await asService();
  assert.equal(await finalize(image.id, x, 4999, 400), false);
  assert.equal(await finalize(image.id, y, 5000, 400), false);
  assert.equal(await finalize(image.id, x, 5000, 400, 1000), false);
  assert.equal(await finalize(voice.id, x, 3000, 0, 179500), false, 'no object yet');
  assert.equal(await finalize(image.id, x, 5000, 400), true);
  assert.equal(await finalize(image.id, x, 5000, 400), true);
  assert.equal(await rpc('media_reject', [room, voice.id, y]), false);
  await identity(y);
  assert.deepEqual(await visible(), [image.path, image.thumb_path].sort());
  const info = await rpc('media_info', [room, [image.id, voice.id, key(9101)]], ['uuid', 'uuid[]']);
  assert.equal(info.length, 1);
  assert.equal(info[0].mine, false);
  assert.equal(info[0].thumb, true);
  // Deduplication stays inside the couple.
  assert.deepEqual(await reserve(9005, 'image', 5000, hex(3), 400, hex(4)), { status: 'ready', id: image.id });
  assert.equal((await reserve(9006, 'audio', 3000, hex(5), 0, null, 179500)).status, 'busy');
  assert.equal(await rpc('media_remove', [room, image.id, null], ['uuid', 'uuid', 'uuid']), false);
  await assert.rejects(rpc('media_remove', [room, null, null], ['uuid', 'uuid', 'uuid']), { code: '22023' });

  // couple_storage_used sums photos, media originals, thumbnails and pending
  // reservations (and sealed files when the E2EE migration provides them).
  await sql.exec('reset role');
  await sql.query(`insert into miyori_cloud.photos(couple_id,account_id,request_id,sha256,caption,status,size_bytes)
    values ($1,$2,$3,$4,'',$5,1234)`, [room, x, key(9102), hex(7), 'ready']);
  const sealed = (await sql.query(
    "select to_regprocedure('miyori_cloud.sealed_storage_used(uuid)') is not null as present")).rows[0].present
    ? Number((await sql.query('select miyori_cloud.sealed_storage_used($1) as v', [room])).rows[0].v) : 0;
  const used = Number((await sql.query('select miyori_cloud.couple_storage_used($1) as v', [room])).rows[0].v);
  assert.equal(used, 1234 + 5000 + 400 + 3000 + sealed);
  await identity(y);
  const quota = await rpc('media_quota', [room]);
  assert.equal(Number(quota.used), used);
  assert.ok(Number(quota.limit) > used);
  assert.ok(quota.plans.free > 0);

  // Two concurrent reservations that each fit but not together: the couple
  // lock lets exactly one through.
  await sql.exec('reset role');
  const limits = (await sql.query('select plan, byte_limit from miyori_cloud.storage_limits')).rows;
  await sql.query('update miyori_cloud.storage_limits set byte_limit = $1', [used + 10000]);
  try {
    await identity(x);
    const race = await Promise.all([
      reserve(9007, 'video', 8000, hex(8), 0, null, 30000),
      reserve(9008, 'video', 8000, hex(9), 0, null, 30000),
    ]);
    assert.deepEqual(race.map((r) => r.status).sort(), ['quota', 'reserved']);
    // Over quota the photo gallery is blocked too, while reads keep working.
    await sql.exec('reset role');
    await sql.query('update miyori_cloud.storage_limits set byte_limit = 1');
    await identity(x);
    assert.equal((await rpc('photo_prepare', [room, key(9009), hex(10), ''])).status, 'quota');
    assert.equal((await reserve(9010, 'image', 100, hex(11))).status, 'quota');
    assert.equal((await rpc('media_info', [room, [image.id]], ['uuid', 'uuid[]'])).length, 1);
    assert.equal(await rpc('media_remove', [room, null, key(9007)], ['uuid', 'uuid', 'uuid'])
      || await rpc('media_remove', [room, null, key(9008)], ['uuid', 'uuid', 'uuid']), true);
  } finally {
    await sql.exec('reset role');
    for (const row of limits) {
      await sql.query('update miyori_cloud.storage_limits set byte_limit = $2 where plan = $1', [row.plan, row.byte_limit]);
    }
  }

  // Shared memory and album records.
  await identity(x);
  const memory = key(9200);
  const story = { title: 'Picnic', date: '2026-12-10', body: 'Sun and strawberries', tags: 'picnic',
    assets: [image.id] };
  for (const bad of [
    { ...story, media: ['local.jpg'] },
    { ...story, date: '2026-02-31' },
    { ...story, assets: [image.id, image.id] },
    { ...story, assets: ['not-a-uuid'] },
    { ...story, title: ' ' },
    { ...story, body: 'x'.repeat(12001) },
    { ...story, boothSession: key(1) },
    { ...story, sealed: true },
  ]) {
    await assert.rejects(push(room, 9200, 9201, 0, 'memory', bad), { code: '22023' }, JSON.stringify(bad).slice(0, 80));
  }
  assert.equal((await push(room, 9200, 9202, 0, 'memory', story)).status, 'applied');
  const album = { title: 'Summer', members: [memory], coverMemory: memory };
  await assert.rejects(push(room, 9203, 9204, 0, 'album', { ...album, members: [memory, memory] }), { code: '22023' });
  await assert.rejects(push(room, 9203, 9204, 0, 'album', { ...album, private: true }), { code: '22023' });
  assert.equal((await push(room, 9203, 9205, 0, 'album', { ...album, coverMemory: null })).status, 'applied');

  // Comments: bounded, idempotent, author-only edits, both members read.
  await identity(y);
  const say = (op, text, target = memory) => rpc('memory_comment', [room, target, key(op), text]);
  await assert.rejects(say(9300, 'x'.repeat(501)), { code: '22023' });
  await assert.rejects(say(9300, ' padded '), { code: '22023' });
  await assert.rejects(say(9300, 'bidi \u202e trick'), { code: '22023' });
  await assert.rejects(say(9300, 'hello', key(9299)), { code: 'P0002' });
  const comment = await say(9300, 'Best day');
  assert.equal(comment.status, 'applied');
  assert.equal((await say(9300, 'Best day')).status, 'duplicate');
  assert.equal((await say(9301, 'Two\nlines')).status, 'applied');
  await identity(x);
  await assert.rejects(say(9300, 'Reused'), { code: '23505' });
  let feedback = await rpc('memory_feedback', [room, memory]);
  assert.deepEqual(feedback.comments.map((c) => [c.body, c.mine]), [['Best day', false], ['Two\nlines', false]]);
  assert.equal(await rpc('memory_comment_edit', [room, comment.id, 'Mine now']), false);
  assert.equal(await rpc('memory_comment_delete', [room, comment.id]), false);
  await identity(y);
  assert.equal(await rpc('memory_comment_edit', [room, comment.id, 'Best day ever']), true);
  await assert.rejects(rpc('memory_comment_edit', [room, comment.id, '']), { code: '22023' });

  // Reactions: fixed set, one per member, one notice per reaction choice.
  await identity(x);
  await assert.rejects(rpc('memory_react', [room, memory, 'angry']), { code: '22023' });
  assert.equal(await rpc('memory_react', [room, memory, 'heart']), 'applied');
  assert.equal(await rpc('memory_react', [room, memory, null], ['uuid', 'uuid', 'text']), 'cleared');
  assert.equal(await rpc('memory_react', [room, memory, 'heart']), 'applied');
  assert.equal(await rpc('memory_react', [room, memory, 'heart']), 'applied');
  await identity(y);
  assert.equal(await rpc('memory_react', [room, memory, 'hug']), 'applied');
  feedback = await rpc('memory_feedback', [room, memory]);
  assert.deepEqual(feedback.reactions, [{ reaction: 'hug', mine: true }, { reaction: 'heart', mine: false }]);
  assert.equal(feedback.comments[0].body, 'Best day ever');
  assert.ok(feedback.comments[0].edited_at);
  const notices = (await rpc('inbox', [room])).filter((n) => n.kind === 'memory_reaction');
  assert.equal(notices.length, 1);
  assert.equal(notices[0].record_id, memory);
  await identity(x);
  assert.equal((await rpc('inbox', [room])).filter((n) => n.kind === 'memory_comment').length, 2);
  // Realtime hints and inbox rows carry no comment text.
  await sql.exec('reset role');
  const hints = (await sql.query("select payload from realtime.messages where event in ('memories','media')")).rows;
  assert.ok(hints.length > 0);
  assert.ok(hints.every((h) => JSON.stringify(h.payload) === '{}'));
  await identity(y);
  assert.equal(await rpc('memory_comment_delete', [room, comment.id]), true);

  // Outsiders are denied everything.
  await identity(outsider);
  await assert.rejects(rpc('memory_feedback', [room, memory]), { code: '42501' });
  await assert.rejects(rpc('memory_react', [room, memory, 'heart']), { code: '42501' });
  await assert.rejects(rpc('memory_comment', [room, memory, key(9302), 'hi']), { code: '42501' });
  assert.deepEqual(await visible(), []);
  await assert.rejects(sql.query('select * from miyori_cloud.memory_comments'), { code: '42501' });
  await assert.rejects(sql.query('select * from miyori_cloud.media_assets'), { code: '42501' });

  // A deleted memory closes its feedback.
  await identity(x);
  const other = key(9210);
  assert.equal((await push(room, 9210, 9211, 0, 'memory', { title: 'Gone', date: '2026-12-01' })).status, 'applied');
  assert.equal((await push(room, 9210, 9212, 1, 'memory', { title: 'Gone', date: '2026-12-01' }, true)).status, 'applied');
  await assert.rejects(rpc('memory_feedback', [room, other]), { code: 'P0002' });

  // Account deletion waits for miyori-media objects of the account's rooms.
  await sql.exec('reset role');
  const pending = async () => (await sql.query('select path from miyori_cloud.account_deletion_objects($1)', [x]))
    .rows.map((r) => r.path);
  assert.ok((await pending()).includes(image.path));
  const removePaths = (paths) => sql.query(
    "delete from storage.objects where bucket_id = 'miyori-media' and name = any($1::text[])", [paths]);

  // Sweep a mismatched pre-existing upload even if its uploader never calls
  // the verifier. Preserve the ready image, and recognize a stray sharing its ID.
  await identity(x);
  const legacy = await reserve(9011, 'image', 5000, hex(12), 400, hex(13));
  const cancelled = await reserve(9012, 'image', 5000, hex(14));
  assert.equal(await rpc('media_remove', [room, null, key(9012)], ['uuid', 'uuid', 'uuid']), true);
  await assert.rejects(object(cancelled.path, 'image/jpeg', 5000, x), { code: '42501' });
  await sql.exec('reset role');
  const wrongPath = `${room}/${image.id}.mp4`;
  await object(wrongPath, 'video/mp4', 5000, x);
  await object(legacy.path, 'image/jpeg', 5000, x);
  await object(legacy.thumb_path, 'image/jpeg', 401, x);
  await object(voice.path, 'audio/mp4', 3000, x);
  await asService();
  assert.equal(await finalize(legacy.id, x, 5000, 400), false);
  assert.equal(await rpc('media_reject', [room, voice.id, x]), true);
  const invalidBatch = await rpc('media_cleanup_batch');
  assert.ok(invalidBatch.strays.includes(wrongPath));
  assert.ok(!invalidBatch.strays.includes(image.path));
  assert.deepEqual(invalidBatch.assets.find((item) => item.id === legacy.id).paths, [legacy.path, legacy.thumb_path]);
  assert.deepEqual(invalidBatch.assets.find((item) => item.id === voice.id).paths, [voice.path]);
  assert.equal(await rpc('media_cleanup_ack', [legacy.id]), false);
  await sql.exec('reset role');
  await removePaths([wrongPath, legacy.path, legacy.thumb_path, voice.path]);
  await sql.query("update miyori_cloud.media_assets set purge_after = now() where id = $1", [cancelled.id]);
  await asService();
  assert.equal(await rpc('media_cleanup_ack', [legacy.id]), true);
  assert.equal(await rpc('media_cleanup_ack', [voice.id]), true);
  assert.equal(await rpc('media_cleanup_ack', [cancelled.id]), true);

  // Unpair revokes reads, comments and reactions at once and schedules
  // retained media for deletion after 30 days.
  await identity(x);
  await rpc('leave_couple', [room]);
  await identity(y);
  await assert.rejects(rpc('memory_feedback', [room, memory]), { code: '42501' });
  await assert.rejects(rpc('memory_comment', [room, memory, key(9303), 'still here?']), { code: '42501' });
  await assert.rejects(rpc('memory_react', [room, memory, 'wow']), { code: '42501' });
  await assert.rejects(rpc('media_info', [room, [image.id]], ['uuid', 'uuid[]']), { code: '42501' });
  assert.deepEqual(await visible(), []);
  await sql.exec('reset role');
  const states = (await sql.query(`select id, status, purge_after > now() + interval '29 days' as retained
    from miyori_cloud.media_assets where couple_id = $1 order by created_at`, [room])).rows;
  assert.ok(states.every((s) => s.status === 'removed' || s.status === 'purged'));
  assert.equal(states.find((s) => s.id === image.id).retained, true);

  // Cleanup returns object paths, then acknowledges only once they are gone.
  await sql.query("update miyori_cloud.media_assets set purge_after = now() - interval '1 minute' where id = $1", [image.id]);
  const strayPath = `${room}/${key(9400)}.jpg`;
  // A late object from a cancelled upload and a path with no reservation.
  await object(cancelled.path, 'image/jpeg', 5000, x);
  await object(strayPath, 'image/jpeg', 5000, x);
  await asService();
  const batch = await rpc('media_cleanup_batch');
  assert.ok(batch.strays.includes(strayPath));
  assert.ok(batch.strays.includes(cancelled.path));
  assert.ok(!batch.strays.includes(image.path));
  const item = batch.assets.find((b) => b.id === image.id);
  assert.deepEqual(item.paths.sort(), [image.path, image.thumb_path].sort());
  assert.equal(await rpc('media_cleanup_ack', [image.id]), false);
  await sql.exec('reset role');
  await removePaths([...item.paths, ...batch.strays]);
  await asService();
  assert.equal(await rpc('media_cleanup_ack', [image.id]), true);
  await sql.exec('reset role');
  const purged = (await sql.query('select status, size_bytes, thumb_bytes from miyori_cloud.media_assets where id = $1',
    [image.id])).rows[0];
  assert.deepEqual([purged.status, Number(purged.size_bytes), Number(purged.thumb_bytes)], ['purged', 0, 0]);

  // A late write after unpair and acknowledgement still shows up for erasure.
  await object(image.thumb_path, 'image/jpeg', 400, x);
  assert.ok((await pending()).includes(image.thumb_path));
  await asService();
  const lateBatch = await rpc('media_cleanup_batch');
  assert.ok(lateBatch.strays.includes(image.thumb_path));
  await sql.exec('reset role');
  await removePaths(lateBatch.strays);
  assert.ok(!(await pending()).some((path) => [image.path, image.thumb_path, cancelled.path, strayPath].includes(path)));
}
