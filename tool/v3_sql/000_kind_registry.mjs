// Checks the record kind registry from migration 0026: registered kinds use
// their own validator, legacy kinds keep the old chain, unknown kinds fail.
export default async function ({ sql, assert, push, identity, key, pair }) {
  const { room, x } = await pair();
  await sql.exec('reset role');
  await sql.exec(`
    create function miyori_cloud.valid_registry_probe(payload jsonb) returns boolean
    language sql stable set search_path = '' as
    $$ select payload - 'title' = '{}'::jsonb and jsonb_typeof(payload->'title') = 'string' $$;
    insert into miyori_cloud.record_kinds(kind, validator)
      values ('registry_probe', 'miyori_cloud.valid_registry_probe(jsonb)');
  `);
  await identity(x);
  assert.equal((await push(room, 500, 501, 0, 'registry_probe', { title: 'ok' })).status, 'applied');
  await assert.rejects(push(room, 502, 503, 0, 'registry_probe', { title: 'ok', extra: 1 }), { code: '22023' });
  await assert.rejects(push(room, 504, 505, 0, 'not_registered', { title: 'no' }), { code: '22023' });
  const plan = { title: 'Legacy kinds still validate', date: '2026-12-11', repeat: 'None', endDays: '1' };
  assert.equal((await push(room, 506, 507, 0, 'event', plan)).status, 'applied');
  await sql.exec('reset role');
  await sql.exec(`
    delete from miyori_cloud.records where kind = 'registry_probe';
    delete from miyori_cloud.record_kinds where kind = 'registry_probe';
    drop function miyori_cloud.valid_registry_probe(jsonb);
  `);
  void key;
}
