import { randomUUID } from 'node:crypto';

export default async function ({ sql, assert, rpc, identity, pair }) {
  const { room, x } = await pair();
  const [expired, abandoned, attached] = Array.from({ length: 3 }, () => randomUUID());
  const path = (file) => `${room}/${file}.bin`;
  const due = async () => (await sql.query('select miyori_cloud.sealed_file_cleanup_due() as due')).rows[0].due;
  const usage = async () => (await sql.query('select miyori_cloud.sealed_storage_used($1)::int as used', [room])).rows[0].used;
  const asWorker = async (action) => {
    await sql.exec('set role service_role');
    try { return await action(); }
    finally { await sql.exec('reset role'); }
  };
  const batch = () => asWorker(() => rpc('sealed_file_cleanup_batch'));
  const ack = (file) => asWorker(() => rpc('sealed_file_cleanup_ack', [file]));

  await identity(x);
  await assert.rejects(rpc('sealed_file_cleanup_batch'), { code: '42501' });
  await assert.rejects(rpc('sealed_file_cleanup_ack', [expired]), { code: '42501' });
  await sql.exec('reset role');
  await sql.query(`insert into miyori_cloud.sealed_files
    (id, couple_id, record_id, account_id, size_bytes, status, attached, created_at)
    values ($1, $4, $5, $6, 10, 'reserved', false, now()),
           ($2, $4, $5, $6, 20, 'ready', false, now()),
           ($3, $4, $5, $6, 30, 'ready', true, now() - interval '2 days')`,
  [expired, abandoned, attached, room, randomUUID(), x]);
  assert.equal(await due(), false);
  await sql.query(`update miyori_cloud.sealed_files set expires_at = now() - interval '1 minute' where id = $1`, [expired]);
  assert.equal(await due(), true);
  assert.deepEqual(await batch(), []);
  assert.equal(await due(), false);
  assert.equal(await ack(expired), false);

  await sql.query(`update miyori_cloud.sealed_files set created_at = now() - interval '2 days' where id = $1`, [abandoned]);
  await sql.query(`insert into storage.objects(bucket_id, name) values ('miyori-sealed-files', $1)`, [path(abandoned)]);
  assert.equal(await due(), true);
  assert.deepEqual(await batch(), [{ id: abandoned, path: path(abandoned) }]);
  assert.equal(await ack(abandoned), false);
  assert.equal(await usage(), 60);

  await sql.query(`update miyori_cloud.sealed_files set purge_after = now() - interval '1 minute' where id = $1`, [expired]);
  assert.deepEqual(await batch(), [expired, abandoned].map((id) => ({ id, path: path(id) })));
  await sql.query(`delete from storage.objects where bucket_id = 'miyori-sealed-files' and name = $1`, [path(abandoned)]);
  assert.equal(await ack(abandoned), true);
  assert.equal(await ack(abandoned), true);
  assert.equal(await ack(expired), true);
  assert.equal(await ack(attached), false);
  assert.equal(await usage(), 30);
  assert.equal(await due(), false);
  assert.deepEqual(await batch(), []);
}
