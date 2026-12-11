// Migration 0032: avatar, sky_moment, sky_star and galaxy records (V3 §12.7).
// Owner-only avatars, strict validators, append-only moments deduplicated by
// source, shared stars and galaxy without tombstones, outsider and unpair
// denial.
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

  // Sky moments: valid shapes, append-only, one per source.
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
    await assert.rejects(pushAt(sky('sky_moment', bad.source), 5101, 0, 'sky_moment', bad), { code: '22023' }, JSON.stringify(bad));
  }
  const momentId = sky('sky_moment', memory);
  // A record parked under any other id is refused.
  await assert.rejects(push(room, 5100, 5110, 0, 'sky_moment', moment), { code: '22023' });
  assert.equal((await pushAt(momentId, 5102, 0, 'sky_moment', moment)).status, 'applied');
  assert.equal((await pushAt(sky('sky_moment', 'anniversary/2025'), 5104, 0, 'sky_moment',
    { title: 'Sky moment', source: 'anniversary/2025', kind: 'anniversary', day: '2025-06-01', grow: true })).status,
    'applied');
  // The partner approving the same source: same record id is a conflict that
  // keeps the first approval, another record id is a duplicate.
  await identity(y);
  assert.equal((await pushAt(momentId, 5105, 0, 'sky_moment', { ...moment, day: '2026-02-15' })).status, 'conflict');
  await assert.rejects(push(room, 5106, 5107, 0, 'sky_moment', moment), { code: '23505' });
  // No rewrite, no delete (no decay).
  await assert.rejects(pushAt(momentId, 5108, 1, 'sky_moment', { ...moment, grow: false }), { code: '22023' });
  await assert.rejects(pushAt(momentId, 5109, 1, 'sky_moment', moment, true), { code: '22023' });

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
  assert.equal((await pushAt(starId, 5202, 0, 'sky_star', star)).status, 'applied');
  await identity(x);
  assert.equal((await pushAt(starId, 5203, 1, 'sky_star', { title: 'Star', key: memory, color: 'Mint' })).status,
    'applied');
  // A stale edit is a conflict for the merge to resolve, never an overwrite.
  assert.equal((await pushAt(starId, 5204, 1, 'sky_star', star)).status, 'conflict');
  await assert.rejects(pushAt(starId, 5205, 2, 'sky_star', star, true), { code: '22023' });
  // A star's key cannot move to another record or be parked elsewhere.
  await assert.rejects(pushAt(starId, 5210, 2, 'sky_star', { title: 'Star', key: key(78) }), { code: '22023' });
  await assert.rejects(push(room, 5206, 5207, 0, 'sky_star', { title: 'Star', key: memory }), { code: '23505' });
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
  assert.equal((await pushAt(sky('galaxy'), 5302, 0, 'galaxy', galaxy)).status, 'applied');
  await identity(y);
  assert.equal((await pushAt(sky('galaxy'), 5303, 1, 'galaxy', { ...galaxy, sky: 'Twilight' })).status, 'applied');
  await assert.rejects(push(room, 5304, 5305, 0, 'galaxy', { title: 'Our sky' }), { code: '23505' });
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
    { kind: 'avatar', n: 3 }, { kind: 'galaxy', n: 1 }, { kind: 'sky_moment', n: 2 }, { kind: 'sky_star', n: 2 },
  ]);
}
