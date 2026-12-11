// Migration 0034: account deletion lists sealed attachments of the account's
// couples, and only those.
import { randomUUID } from 'node:crypto';

export default async function ({ sql, assert, pair }) {
  const { room, x } = await pair();
  const other = (await pair()).room;
  const mine = `${room}/${randomUUID()}.bin`;
  const theirs = `${other}/${randomUUID()}.bin`;
  await sql.exec('reset role');
  for (const name of [mine, theirs]) {
    await sql.query(`insert into storage.objects(bucket_id, name, metadata)
      values ('miyori-sealed-files', $1, '{"size":"10"}'::jsonb)`, [name]);
  }
  const listed = (await sql.query('select path from miyori_cloud.account_deletion_objects($1)', [x]))
    .rows.map((row) => row.path);
  assert.ok(listed.includes(mine));
  assert.ok(!listed.includes(theirs));
  await sql.query(`delete from storage.objects where bucket_id = 'miyori-sealed-files' and name = any($1)`,
    [[mine, theirs]]);
}
