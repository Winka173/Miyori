// Avatar, Galaxy and Tree records on a local Supabase stack (migration 0032).
// Enable with MIYORI_TEST_AVATAR_SKY=1.
export const flag = 'MIYORI_TEST_AVATAR_SKY';

export default async function ({ assert, rpc, randomUUID, first, linked, outsider, room }) {
  const push = (sdk, entity, base, kind, values, removed = false) => rpc(sdk, 'push_plan', {
    room, entity, op: randomUUID(), base, kind, values_json: values, removed,
  });
  const pull = async (sdk) => {
    const rows = [];
    let cursor = 0;
    for (;;) {
      const page = await rpc(sdk, 'pull_plans', { room, after_cursor: cursor, page_limit: 100 });
      rows.push(...page.records);
      cursor = page.cursor;
      if (!page.hasMore) return rows;
    }
  };

  // Owner-only avatars with a strict validator.
  const look = { title: 'Avatar', hair: 2, skin: 3, costume: 'aodai', wearHead: 'crown' };
  const mine = randomUUID();
  await assert.rejects(push(first, mine, 0, 'avatar', { ...look, costume: 'spacesuit' }), { code: '22023' });
  assert.equal((await push(first, mine, 0, 'avatar', look)).status, 'applied');
  await assert.rejects(push(linked, mine, 1, 'avatar', { ...look, skin: 0 }), { code: '42501' });
  await assert.rejects(push(outsider, randomUUID(), 0, 'avatar', look), { code: '42501' });
  const theirs = randomUUID();
  assert.equal((await push(linked, theirs, 0, 'avatar', { title: 'Avatar', skin: 1 })).status, 'applied');
  const avatars = (await pull(first)).filter((row) => row.kind === 'avatar' && !row.deleted);
  assert.equal(avatars.length, 2);

  // One moment per source, append-only.
  const source = randomUUID();
  const moment = { title: 'Sky moment', source, kind: 'memory', day: '2026-02-14', grow: true };
  const momentId = randomUUID();
  assert.equal((await push(first, momentId, 0, 'sky_moment', moment)).status, 'applied');
  assert.equal((await push(linked, momentId, 0, 'sky_moment', moment)).status, 'conflict');
  await assert.rejects(push(linked, randomUUID(), 0, 'sky_moment', moment), { code: '23505' });
  await assert.rejects(push(first, momentId, 1, 'sky_moment', moment, true), { code: '22023' });

  // Shared stars and galaxy: either partner edits, stale edits conflict.
  const starId = randomUUID();
  assert.equal((await push(first, starId, 0, 'sky_star', { title: 'Star', key: source, color: 'Pink' })).status,
    'applied');
  assert.equal((await push(linked, starId, 1, 'sky_star', { title: 'Star', key: source, style: 'Heart' })).status,
    'applied');
  assert.equal((await push(first, starId, 1, 'sky_star', { title: 'Star', key: source })).status, 'conflict');
  const galaxyId = randomUUID();
  assert.equal((await push(linked, galaxyId, 0, 'galaxy', { title: 'Our sky', sky: 'Aurora' })).status, 'applied');
  await assert.rejects(push(first, randomUUID(), 0, 'galaxy', { title: 'Our sky' }), { code: '23505' });
  const seen = await pull(linked);
  assert(seen.some((row) => row.kind === 'sky_moment' && row.payload.source === source));
  await assert.rejects(rpc(outsider, 'pull_plans', { room, after_cursor: 0 }), { code: '42501' });
  console.log('Avatars stayed owner-only; sky moments, stars and the galaxy synced without duplicates or deletes.');
}
