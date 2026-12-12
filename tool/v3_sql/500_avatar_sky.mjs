// Avatar and Sky (0032, 0048): source eligibility, author reservations,
// canonical IDs, append-only moments and paired access.
import { createHash } from 'node:crypto';

// Name-based id (RFC 4122 v5, URL namespace), as skyRecordId in the app.
function uuid5(name) {
  const hash = createHash('sha1')
    .update(Buffer.from('6ba7b8119dad11d180b400c04fd430c8', 'hex'))
    .update(Buffer.from(name, 'utf8')).digest().subarray(0, 16);
  hash[6] = (hash[6] & 0x0f) | 0x50;
  hash[8] = (hash[8] & 0x3f) | 0x80;
  const hex = hash.toString('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

export default async function ({ sql, assert, rpc, push, identity, key, pair, outsider }) {
  const { room, x, y } = await pair();
  const sky = (kind, part = '') => uuid5(`miyori:cloud:${room}:${kind}:${part}`);
  const approval = (actor, source) => sky('sky_moment', `${actor}:${source}`);
  const pushAt = (entity, op, base, kind, payload, deleted = false) => rpc('push_plan',
    [room, entity, key(op), base, kind, JSON.stringify(payload), deleted],
    ['uuid', 'uuid', 'uuid', 'int', 'text', 'jsonb', 'bool']);
  const avatar = { title: 'Avatar', hair: 2, skin: 4, clothes: 23, pattern: 'hearts',
    patternInk: 7, costume: 'aodai', wearHead: 'crown', wearFace: 'roundglasses', wearNeck: 'scarf' };

  // Avatar: strict validator.
  await identity(x);
  for (const bad of [
    { ...avatar, title: 'Profile' },
    { ...avatar, costume: 'spacesuit' },
    { ...avatar, wearHead: 'roundglasses' },
    { ...avatar, wearFace: 'crown' },
    { ...avatar, skin: 6 },
    { ...avatar, clothes: 24 },
    { ...avatar, hair: 1.5 },
    { ...avatar, skin: '2' },
    { ...avatar, pattern: 'none' },
    { ...avatar, face: 1 },
    { ...avatar, birthday: '2000-01-01' },
  ]) {
    await assert.rejects(push(room, 5000, 5001, 0, 'avatar', bad), { code: '22023' }, JSON.stringify(bad));
  }
  assert.equal((await push(room, 5000, 5002, 0, 'avatar', { title: 'Avatar' })).status, 'applied');
  assert.equal((await push(room, 5000, 5003, 1, 'avatar', avatar)).status, 'applied');

  // Owner-only: the partner cannot change or withdraw it, nor add a second one
  // for the owner, and may publish exactly one of their own.
  await identity(y);
  await assert.rejects(push(room, 5000, 5004, 2, 'avatar', { title: 'Avatar', skin: 0 }), { code: '42501' });
  await assert.rejects(push(room, 5000, 5005, 2, 'avatar', avatar, true), { code: '42501' });
  assert.equal((await push(room, 5010, 5011, 0, 'avatar', { title: 'Avatar', skin: 1 })).status, 'applied');
  await assert.rejects(push(room, 5012, 5013, 0, 'avatar', { title: 'Avatar' }), { code: '23505' });
  const seen = await rpc('pull_plans', [room, 0, 100], ['uuid', 'bigint', 'int']);
  const avatars = seen.records.filter((r) => r.kind === 'avatar');
  assert.equal(avatars.length, 2);
  assert.deepEqual(avatars.find((r) => r.account_id === x).payload, avatar);

  // The owner withdraws and shares again under a fresh record id.
  await identity(x);
  assert.equal((await push(room, 5000, 5006, 2, 'avatar', avatar, true)).status, 'applied');
  assert.equal((await push(room, 5000, 5007, 3, 'avatar', avatar)).status, 'conflict');
  assert.equal((await push(room, 5020, 5021, 0, 'avatar', avatar)).status, 'applied');

  // Sky moments: valid shapes, an eligible source, and one approval per member.
  const memory = key(77);
  const moment = { title: 'Sky moment', source: memory, kind: 'memory', day: '2026-02-14', grow: true };
  for (const bad of [
    { ...moment, grow: 'yes' },
    { ...moment, kind: 'score' },
    { ...moment, day: '2026-02-30' },
    { ...moment, day: '1800-01-01' },
    { ...moment, source: 'not-a-record' },
    { ...moment, source: 'ABCDEF00-0000-4000-8000-000000000077' },
    { ...moment, kind: 'capsule', grow: true },
    { ...moment, kind: 'anniversary', source: memory },
    { ...moment, kind: 'anniversary', source: 'anniversary/2025', grow: false },
    { ...moment, points: 10 },
    { title: 'Sky moment', source: memory, kind: 'memory', day: '2026-02-14' },
  ]) {
    await assert.rejects(pushAt(approval(x, bad.source), 5101, 0, 'sky_moment', bad), { code: '22023' }, JSON.stringify(bad));
  }
  const momentId = approval(x, memory);
  await assert.rejects(pushAt(momentId, 5102, 0, 'sky_moment', moment),
    { code: '22023', message: 'Shared sky source is unavailable' });
  // A pre-0048 approval by y reserved this source before the memory existed.
  // Its old ID is still readable and x can approve at their canonical ID.
  await sql.exec('reset role');
  await sql.exec('alter table miyori_cloud.records disable trigger miyori_sky_history_kept');
  await sql.query(`
    with cursor as (update miyori_cloud.couples set revision_cursor = revision_cursor + 1
      where id = $1 returning revision_cursor)
    insert into miyori_cloud.records (couple_id,id,kind,account_id,operation_id,revision,cursor,payload)
    select $1,$2,'sky_moment',$3,$4,1,revision_cursor,$5 from cursor
  `, [room, sky('sky_moment', memory), y, key(5100), { ...moment, grow: false }]);
  await sql.exec('alter table miyori_cloud.records enable trigger miyori_sky_history_kept');
  await identity(x);
  assert.equal((await push(room, 77, 5111, 0, 'memory', { title: 'Trip', date: moment.day })).status, 'applied');
  await assert.rejects(push(room, 5100, 5110, 0, 'sky_moment', moment), { code: '22023' });
  const first = await pushAt(momentId, 5102, 0, 'sky_moment', moment);
  assert.equal(first.status, 'applied');
  assert.equal((await pushAt(momentId, 5102, 0, 'sky_moment', moment)).status, 'duplicate');
  assert.deepEqual(await pushAt(momentId, 5103, 0, 'sky_moment', { ...moment, grow: false }),
    { status: 'conflict', record: first.record });

  const anniversary = { ...moment, kind: 'anniversary', source: 'anniversary/2025', day: '2025-02-28' };
  const anniversaryId = approval(x, anniversary.source);
  await assert.rejects(pushAt(anniversaryId, 5104, 0, 'sky_moment', anniversary), { code: '22023' });
  await pushAt(room, 5112, 0, 'counter', { title: 'Relationship start date', date: '2020-02-29' });
  await assert.rejects(pushAt(anniversaryId, 5104, 0, 'sky_moment', { ...anniversary, day: '2025-03-01' }),
    { code: '22023' });
  assert.equal((await pushAt(anniversaryId, 5104, 0, 'sky_moment', anniversary)).status, 'applied');

  await identity(y);
  await assert.rejects(pushAt(momentId, 5105, 0, 'sky_moment', moment), { code: '22023' });
  assert.equal((await pushAt(approval(y, memory), 5105, 0, 'sky_moment', moment)).status, 'applied');
  await identity(x);
  await assert.rejects(pushAt(momentId, 5108, 1, 'sky_moment', { ...moment, grow: false }), { code: '22023' });
  await assert.rejects(pushAt(momentId, 5109, 1, 'sky_moment', moment, true), { code: '22023' });
  await assert.rejects(pushAt(momentId, 5113, 0, 'sky_moment', { ...moment, source: key(78) }),
    { code: '22023', message: 'Invalid shared sky record ID' });
  await assert.rejects(pushAt(momentId, 5113, 1, 'sky_moment', { ...moment, kind: 'goal' }), { code: '22023' });

  const goal = { ...moment, kind: 'goal', source: key(79) };
  const goalId = approval(x, goal.source);
  await push(room, 79, 5114, 0, 'goal', { title: 'Walk', status: 'planned', done: true });
  await assert.rejects(pushAt(goalId, 5115, 0, 'sky_moment', goal), { code: '22023' });
  await push(room, 79, 5116, 1, 'goal', { title: 'Walk', status: 'completed' });
  assert.equal((await pushAt(goalId, 5115, 0, 'sky_moment', goal)).status, 'applied');
  const milestone = { ...moment, kind: 'milestone', source: key(80) };
  const milestoneId = approval(x, milestone.source);
  await push(room, 80, 5117, 0, 'milestone', { title: 'First trip', date: '2199-01-01' });
  await assert.rejects(pushAt(milestoneId, 5118, 0, 'sky_moment', { ...milestone, day: '2199-01-01' }),
    { code: '22023' });
  await assert.rejects(pushAt(milestoneId, 5118, 0, 'sky_moment', milestone), { code: '22023' });
  await push(room, 80, 5119, 1, 'milestone', { title: 'First trip', date: moment.day }, true);
  await assert.rejects(pushAt(milestoneId, 5118, 0, 'sky_moment', milestone), { code: '22023' });

  const otherCouple = await pair();
  await push(otherCouple.room, 81, 5120, 0, 'memory', { title: 'Another couple', date: moment.day });
  await identity(x);
  await assert.rejects(pushAt(approval(x, key(81)), 5121, 0, 'sky_moment', { ...moment, source: key(81) }),
    { code: '22023', message: 'Shared sky source is unavailable' });

  const capsule = { ...moment, kind: 'capsule', source: key(82), grow: false };
  await sql.exec('reset role');
  await sql.query(`
    insert into miyori_cloud.sealed_records
      (couple_id,id,kind,account_id,operation_id,revision,cursor,release_at,ciphertext)
    values ($1,$2,'capsule',$3,$4,1,1,now() + interval '1 day',decode(repeat('aa',28),'hex'))
  `, [room, capsule.source, x, key(5122)]);
  await identity(x);
  await assert.rejects(pushAt(approval(x, capsule.source), 5123, 0, 'sky_moment', capsule), { code: '22023' });
  await sql.exec('reset role');
  await sql.query("update miyori_cloud.sealed_records set release_at = now() - interval '1 second' where couple_id = $1", [room]);
  await identity(y);
  await assert.rejects(pushAt(approval(y, capsule.source), 5123, 0, 'sky_moment', capsule), { code: '22023' });
  await identity(x);
  assert.equal((await pushAt(approval(x, capsule.source), 5123, 0, 'sky_moment', capsule)).status, 'applied');

  // Stars: both partners edit, bounded fields, no tombstone.
  const star = { title: 'Star', key: memory, color: 'Pink', style: 'Heart', pinned: true,
    note: 'Our first trip', date: '2026-02-14', name: 'Da Lat' };
  for (const bad of [
    { ...star, color: 'Ultraviolet' },
    { ...star, pinned: false },
    { ...star, note: 'x'.repeat(2001) },
    { ...star, name: '   ' },
    { ...star, key: 'anniversary/2025' },
    { ...star, score: 3 },
  ]) {
    await assert.rejects(pushAt(sky('sky_star', memory), 5201, 0, 'sky_star', bad), { code: '22023' }, JSON.stringify(bad));
  }
  const starId = sky('sky_star', memory);
  await assert.rejects(push(room, 5206, 5207, 0, 'sky_star', star), { code: '22023' });
  assert.equal((await pushAt(starId, 5202, 0, 'sky_star', star)).status, 'applied');
  await identity(x);
  const existingStar = await pushAt(starId, 5211, 0, 'sky_star', { title: 'Star', key: memory });
  assert.equal(existingStar.status, 'conflict');
  assert.deepEqual(existingStar.record.payload, star);
  assert.equal((await pushAt(starId, 5203, 1, 'sky_star', { title: 'Star', key: memory, color: 'Mint' })).status,
    'applied');
  // A stale edit is a conflict for the merge to resolve, never an overwrite.
  assert.equal((await pushAt(starId, 5204, 1, 'sky_star', star)).status, 'conflict');
  await assert.rejects(pushAt(starId, 5205, 2, 'sky_star', star, true), { code: '22023' });
  // A star's key cannot move to another record or be parked elsewhere.
  await assert.rejects(pushAt(starId, 5210, 2, 'sky_star', { title: 'Star', key: key(78) }), { code: '22023' });
  await assert.rejects(push(room, 5206, 5207, 0, 'sky_star', { title: 'Star', key: memory }), { code: '22023' });
  assert.equal((await pushAt(sky('sky_star', 'anniversary-2025'), 5209, 0, 'sky_star',
    { title: 'Star', key: 'anniversary-2025' })).status, 'applied');

  // Galaxy: one per couple, bounded links and names.
  const [a, b] = [key(77), key(78)].sort();
  const galaxy = { title: 'Our sky', sky: 'Aurora', color: 'Gold', edges: [`${a}/${b}`, `start/${a}`.split('/').sort().join('/')],
    constellations: { [a]: { name: 'Summer', description: 'Beach days' } } };
  for (const bad of [
    { ...galaxy, edges: [`${b}/${a}`] },
    { ...galaxy, edges: [`${a}/${b}`, `${a}/${b}`] },
    { ...galaxy, edges: Array.from({ length: 301 }, (_, i) => `anniversary-${String(1000 + i)}/start`) },
    { ...galaxy, constellations: { [a]: {} } },
    { ...galaxy, constellations: { [a]: { name: 'x'.repeat(61) } } },
    { ...galaxy, constellations: { bogus: { name: 'Nope' } } },
    { ...galaxy, sky: 'Paid nebula' },
    { ...galaxy, accepted: [a] },
  ]) {
    await assert.rejects(pushAt(sky('galaxy'), 5301, 0, 'galaxy', bad), { code: '22023' }, JSON.stringify(bad).slice(0, 80));
  }
  await assert.rejects(push(room, 5304, 5305, 0, 'galaxy', galaxy), { code: '22023' });
  const createdGalaxy = await pushAt(sky('galaxy'), 5302, 0, 'galaxy', galaxy);
  assert.equal(createdGalaxy.status, 'applied');
  await identity(y);
  assert.deepEqual(await pushAt(sky('galaxy'), 5310, 0, 'galaxy', { title: 'Our sky' }),
    { status: 'conflict', record: createdGalaxy.record });
  assert.equal((await pushAt(sky('galaxy'), 5303, 1, 'galaxy', { ...galaxy, sky: 'Twilight' })).status, 'applied');
  await assert.rejects(push(room, 5304, 5305, 0, 'galaxy', { title: 'Our sky' }), { code: '22023' });
  await assert.rejects(pushAt(sky('galaxy'), 5306, 2, 'galaxy', galaxy, true), { code: '22023' });
  // Oversized payloads are refused by the validator, before the table check.
  await assert.rejects(pushAt(sky('galaxy'), 5308, 2, 'galaxy',
    { ...galaxy, constellations: Object.fromEntries(Array.from({ length: 60 }, (_, i) =>
      [`anniversary-${2000 + i}`, { name: '愛'.repeat(60), description: '愛'.repeat(280) }])) }), { code: '22023' });
  await assert.rejects(pushAt(sky('sky_star', memory), 5309, 2, 'sky_star',
    { title: 'Star', key: memory, name: ' \t\n ' }), { code: '22023' });

  // Outsiders see and write nothing.
  await identity(outsider);
  await assert.rejects(rpc('pull_plans', [room, 0, 100], ['uuid', 'bigint', 'int']), { code: '42501' });
  await assert.rejects(pushAt(sky('sky_moment', key(79)), 5401, 0, 'sky_moment',
    { ...moment, source: key(79) }), { code: '42501' });
  await assert.rejects(push(room, 5402, 5403, 0, 'avatar', { title: 'Avatar' }), { code: '42501' });

  // After unpairing neither partner can read or write the couple's records.
  await identity(x);
  await rpc('leave_couple', [room], ['uuid']);
  await assert.rejects(push(room, 5020, 5022, 1, 'avatar', avatar), { code: '42501' });
  await identity(y);
  await assert.rejects(rpc('pull_plans', [room, 0, 100], ['uuid', 'bigint', 'int']), { code: '42501' });
  await assert.rejects(pushAt(sky('galaxy'), 5307, 2, 'galaxy', galaxy), { code: '42501' });

  // Records kept after unpair stay unchanged (no silent erasure).
  await sql.exec('reset role');
  const kept = await sql.query(
    "select kind, count(*)::int as n from miyori_cloud.records where couple_id = $1 group by kind order by kind", [room]);
  assert.deepEqual(kept.rows, [
    { kind: 'avatar', n: 3 }, { kind: 'counter', n: 1 }, { kind: 'galaxy', n: 1 },
    { kind: 'goal', n: 1 }, { kind: 'memory', n: 1 }, { kind: 'milestone', n: 1 },
    { kind: 'sky_moment', n: 6 }, { kind: 'sky_star', n: 2 },
  ]);

  for (const [kind, limit, recent] of [
    ['sky_moment', 100, true], ['sky_moment', 750, false],
    ['sky_star', 100, true], ['sky_star', 250, false],
  ]) {
    const pairForLimit = await pair();
    const { room, x, y } = pairForLimit;
    const input = (source) => kind === 'sky_moment'
      ? { ...moment, source }
      : { title: 'Star', key: source };
    const write = (actor, source, op, base = 0) => rpc('push_plan', [
      room, uuid5(`miyori:cloud:${room}:${kind}:${kind === 'sky_moment' ? actor + ':' : ''}${source}`),
      key(op), base, kind, input(source), false,
    ], ['uuid', 'uuid', 'uuid', 'int', 'text', 'jsonb', 'bool']);

    // Set up an existing member's history near the boundary. Use fresh
    // insert times only for the rolling-window case.
    await sql.exec('reset role');
    await sql.exec('alter table miyori_cloud.records disable trigger miyori_sky_history_kept');
    await sql.query(`
      insert into miyori_cloud.records
        (couple_id,id,kind,account_id,operation_id,revision,cursor,payload,sky_created_at)
      select $1,miyori_cloud.sky_record_id($1,$2,$3,payload),$3,$2,gen_random_uuid(),1,n,payload,
        case when $5 then now() else now() - interval '25 hours' end
      from generate_series(1, $4::int) n
      cross join lateral (select $6::jsonb || jsonb_build_object(
        case when $3 = 'sky_moment' then 'source' else 'key' end,
        miyori_cloud.uuid5('quota source ' || n)::text) as payload) p
    `, [room, x, kind, limit - 1, recent, input(memory)]);
    await sql.query('update miyori_cloud.couples set revision_cursor = $2 where id = $1', [room, limit - 1]);
    await sql.exec('alter table miyori_cloud.records enable trigger miyori_sky_history_kept');

    await identity(x);
    for (const id of [77, 78]) {
      await push(room, id, 5450 + id, 0, 'memory', { title: 'Source', date: moment.day });
    }
    assert.equal((await write(x, key(77), 5600)).status, 'applied');
    await assert.rejects(write(x, key(78), 5601), { code: '54000' });
    assert.equal((await write(x, key(77), 5600)).status, 'duplicate');
    await identity(y);
    if (kind === 'sky_star') {
      assert.equal((await write(y, key(77), 5602, 1)).record.account_id, x);
    }
    assert.equal((await write(y, key(78), 5603)).status, 'applied');
  }
}
