// Couple Premium (migration 0027): plan resolution with the partner grant and
// unpair, double-claim and cross-account rejection, notification replay
// protection, couple_storage_plan and service-only access.
const hex = (n) => n.toString(16).padStart(64, '0');
const sealed = 'c2VhbGVkLXJlZmVyZW5jZS1mb3ItdGVzdHM';

export default async function ({ sql, assert, rpc, identity, newUser, pair }) {
  const service = async () => {
    await sql.exec('reset role');
    await sql.exec('set role service_role');
  };
  const observed = (offset = 0) => new Date(Date.now() + offset).toISOString();
  const claim = (actor, key, plan = 'monthly', state = 'active', expiry = 'tomorrow', bound = true,
    product = plan === 'monthly' ? 'test.premium.monthly' : 'test.premium.lifetime', store = 'google',
    linked = null) =>
    rpc('billing_claim', [actor, store, hex(key), product, plan, state, 'sandbox',
      plan === 'lifetime' ? null : expiry === 'tomorrow' ? new Date(Date.now() + 86_400_000).toISOString() : expiry,
      plan === 'monthly', bound, sealed, observed(), linked === null ? null : hex(linked)],
    ['uuid', 'text', 'text', 'text', 'text', 'text', 'text', 'timestamptz', 'bool', 'bool', 'text',
      'timestamptz', 'text']);
  const update = (key, plan, state, expiry, owner = null, product = `test.premium.${plan}`, at = observed(),
    linked = null) =>
    rpc('billing_update', [store(), hex(key), product, plan, state, 'sandbox', expiry, false, at, owner,
      sealed, linked === null ? null : hex(linked)],
    ['text', 'text', 'text', 'text', 'text', 'text', 'timestamptz', 'bool', 'timestamptz', 'uuid', 'text',
      'text']);
  const store = () => 'google';
  const storagePlan = async (room) => {
    await sql.exec('reset role');
    return (await sql.query('select miyori_cloud.couple_storage_plan($1) as plan', [room])).rows[0].plan;
  };
  const entitlement = async (user) => {
    await identity(user);
    return rpc('billing_entitlement');
  };
  const purchase = async (key) => {
    await sql.exec('reset role');
    return (await sql.query(`select account_id, state, auto_renewing from miyori_cloud.store_purchases
      where platform = 'google' and purchase_key = decode($1, 'hex')`, [hex(key)])).rows[0];
  };

  const { room, x, y } = await pair();
  const solo = await newUser();

  // Clients cannot reach any server-only billing function or table.
  await identity(x);
  await assert.rejects(claim(x, 1), { code: '42501' });
  await assert.rejects(rpc('billing_due', [5]), { code: '42501' });
  await assert.rejects(rpc('billing_notification_begin', ['apple', 'n-1']), { code: '42501' });
  await assert.rejects(sql.query('select * from miyori_cloud.store_purchases'), { code: '42501' });
  await identity(null);
  await assert.rejects(rpc('billing_entitlement'), { code: '42501' });
  await assert.rejects(rpc('billing_verify_begin'), { code: '42501' });

  // Free by default, with the storage table exposed for the paywall.
  let free = await entitlement(x);
  assert.equal(free.plan, 'free');
  assert.equal(free.source, null);
  assert.equal(free.state, 'none');
  assert.deepEqual(free.limits, { free: 100000000, monthly: 5000000000, lifetime: 5000000000 });
  assert.equal(free.storage.plan, 'free');
  assert.equal(await storagePlan(room), 'free');

  // The verify throttle counts per account.
  await identity(solo);
  for (let i = 0; i < 20; i++) assert.equal(await rpc('billing_verify_begin'), solo);
  assert.equal(await rpc('billing_verify_begin'), null);

  // X buys Monthly: X has it, Y gets it through the couple, storage is Monthly.
  await service();
  assert.equal((await claim(x, 1)).status, 'recorded');
  const mine = await entitlement(x);
  assert.deepEqual([mine.plan, mine.source, mine.state, mine.renewing], ['monthly', 'mine', 'active', true]);
  assert(mine.expires_at);
  const theirs = await entitlement(y);
  assert.deepEqual([theirs.plan, theirs.source, theirs.state], ['monthly', 'partner', 'active']);
  assert.equal(theirs.expires_at, null);
  assert.equal(theirs.storage.plan, 'monthly');
  assert.equal(theirs.storage.limit, 5000000000);
  assert.equal(await storagePlan(room), 'monthly');

  // A repeat claim by the owner is idempotent; another account is rejected,
  // whether or not it is the partner (double claim / cross-account theft).
  await service();
  assert.equal((await claim(x, 1)).status, 'recorded');
  assert.equal((await claim(y, 1)).status, 'owned_elsewhere');
  assert.equal((await claim(solo, 1, 'monthly', 'active', 'tomorrow', false)).status, 'owned_elsewhere');
  await sql.exec('reset role');
  assert.equal((await sql.query('select count(*)::int as n from miyori_cloud.store_purchases')).rows[0].n, 1);
  await assert.rejects(claim(x, 2, 'lifetime', 'active', null, true, 'bad product id!'), { code: '22023' });
  await service();
  await assert.rejects(rpc('billing_claim', [x, 'google', 'zz', 'p', 'monthly', 'active', 'sandbox', null,
    true, true, sealed, observed()], ['uuid', 'text', 'text', 'text', 'text', 'text', 'text', 'timestamptz',
    'bool', 'bool', 'text', 'timestamptz']), { code: '22023' });
  // A store lookup dated in the future (or long ago) is refused.
  await assert.rejects(update(1, 'monthly', 'active', null, null, undefined, observed(3_600_000)),
    { code: '22023' });
  await assert.rejects(claim(x, 3, 'lifetime', 'active', null, true, 'test.premium.lifetime', 'amazon'),
    { code: '22023' });

  // Y also buys Lifetime: Y's own purchase wins for Y; the couple keeps the
  // larger allowance (Monthly 5 GB over Lifetime 1 GB).
  await service();
  assert.equal((await claim(y, 4, 'lifetime')).status, 'recorded');
  const both = await entitlement(y);
  assert.deepEqual([both.plan, both.source], ['lifetime', 'mine']);
  assert.equal(await storagePlan(room), 'monthly');

  // Store state changes: grace keeps Premium, on hold ends it.
  await service();
  const soon = new Date(Date.now() + 3_600_000).toISOString();
  assert.equal(await update(1, 'monthly', 'grace', soon), 'recorded');
  assert.deepEqual([(await entitlement(x)).state, (await entitlement(x)).source], ['grace', 'mine']);
  await service();
  assert.equal(await update(1, 'monthly', 'on_hold', soon), 'recorded');
  const held = await entitlement(x);
  assert.deepEqual([held.plan, held.source, held.own_state], ['lifetime', 'partner', 'on_hold']);
  assert.equal(await storagePlan(room), 'lifetime');
  // An active subscription past its end no longer grants.
  await service();
  assert.equal(await update(1, 'monthly', 'active', new Date(Date.now() - 1000).toISOString()), 'recorded');
  assert.equal((await entitlement(x)).source, 'partner');
  // Refund/revocation of Y's Lifetime ends the couple grant.
  await service();
  assert.equal(await update(4, 'lifetime', 'revoked', null), 'recorded');
  assert.equal((await entitlement(x)).plan, 'free');
  assert.equal((await entitlement(y)).state, 'revoked');
  assert.equal(await storagePlan(room), 'free');
  // Renewal restores it.
  await service();
  assert.equal(await update(1, 'monthly', 'active', soon), 'recorded');
  assert.equal((await entitlement(y)).source, 'partner');

  // Notifications for purchases nobody claimed: created only for an existing
  // account named by the store, never moved by a later notification.
  await service();
  assert.equal(await update(5, 'monthly', 'active', soon), 'unknown');
  assert.equal(await update(5, 'monthly', 'active', soon, '30000000-0000-4000-8000-00000000ffff'), 'unknown');
  assert.equal(await update(5, 'monthly', 'active', soon, solo), 'recorded');
  assert.equal(await update(5, 'monthly', 'active', soon, x), 'recorded');
  assert.equal((await entitlement(solo)).source, 'mine');
  await service();
  assert.equal((await claim(x, 5)).status, 'owned_elsewhere');
  assert.equal(await rpc('billing_product', ['google', hex(5)]), 'test.premium.monthly');

  // An older store lookup cannot undo a newer answer.
  await service();
  const before = observed(-60_000);
  assert.equal(await update(1, 'monthly', 'expired', soon), 'recorded');
  assert.equal(await update(1, 'monthly', 'active', soon, null, undefined, before), 'stale');
  assert.equal((await entitlement(x)).own_state, 'expired');
  await service();
  assert.equal(await update(1, 'monthly', 'active', soon), 'recorded');
  // A refunded Lifetime stays revoked even if a later lookup says active.
  await service();
  assert.equal(await update(4, 'lifetime', 'active', null), 'recorded');
  assert.equal((await entitlement(y)).own_state, 'revoked');
  await service();
  assert.equal((await claim(y, 4, 'lifetime')).entitlement.own_state, 'revoked');

  // Play upgrade/resubscribe: the replacement supersedes the old token for the
  // same owner, and nobody can take over another account's purchase by
  // presenting its replacement.
  await service();
  assert.equal((await claim(solo, 6, 'monthly', 'pending', null, true, undefined, 'google', 5)).status,
    'recorded');
  assert.equal((await purchase(5)).state, 'active');
  await service();
  assert.equal((await claim(solo, 6, 'monthly', 'active', 'tomorrow', true, undefined, 'google', 5)).status,
    'recorded');
  assert.deepEqual(await purchase(5), { account_id: solo, state: 'expired', auto_renewing: false });
  assert.equal((await purchase(6)).state, 'active');
  await service();
  assert.equal((await claim(x, 7, 'monthly', 'active', 'tomorrow', true, undefined, 'google', 6)).status,
    'owned_elsewhere');
  assert.equal(await purchase(7), undefined);
  await service();
  // A replacement recorded before its link was known must still check both owners.
  assert.equal((await claim(x, 9, 'monthly', 'pending', null)).status, 'recorded');
  assert.equal((await claim(x, 9, 'monthly', 'active', 'tomorrow', true, undefined, 'google', 6)).status,
    'owned_elsewhere');
  assert.equal(await update(9, 'monthly', 'active', soon, x, undefined, observed(), 6), 'unknown');
  assert.equal((await purchase(9)).state, 'pending');
  assert.equal((await purchase(6)).state, 'active');
  await service();
  assert.equal(await update(9, 'monthly', 'expired', soon), 'recorded');
  assert.equal(await update(7, 'monthly', 'active', soon, x, undefined, observed(), 6), 'unknown');
  // Without a store account id, the replacement goes to the replaced purchase's owner.
  assert.equal(await update(7, 'monthly', 'active', soon, null, undefined, observed(), 6), 'recorded');
  assert.equal(await update(8, 'monthly', 'active', soon, solo, undefined, observed(), 6), 'recorded');
  assert.equal((await entitlement(solo)).source, 'mine');

  // An older lookup already in flight, or a fresh lookup of the old token,
  // cannot restore access after either a claim or a notification replaces it.
  await service();
  for (const key of [5, 6]) {
    assert.equal(await update(key, 'monthly', 'active', soon, solo, undefined, observed(-30_000)), 'unknown');
    assert.equal(await update(key, 'monthly', 'active', soon, solo), 'unknown');
    const old = await claim(solo, key);
    assert.equal(old.status, 'superseded');
    assert.equal(old.entitlement.source, 'mine');
  }
  assert.equal((await purchase(5)).state, 'expired');
  assert.equal((await purchase(6)).state, 'expired');

  // A null owner (for example after account deletion) and an absent row both
  // allow replacement. A later write cannot resurrect or insert the old token.
  await service();
  assert.equal((await claim(x, 10)).status, 'recorded');
  await sql.exec('reset role');
  await sql.query(`update miyori_cloud.store_purchases set account_id = null
    where platform = 'google' and purchase_key = decode($1, 'hex')`, [hex(10)]);
  await service();
  assert.equal((await claim(solo, 11, 'monthly', 'active', 'tomorrow', true, undefined, 'google', 10)).status,
    'recorded');
  assert.equal((await claim(solo, 12, 'monthly', 'active', 'tomorrow', true, undefined, 'google', 13)).status,
    'recorded');
  assert.equal((await claim(solo, 12, 'monthly', 'active', 'tomorrow', true, undefined, 'google', 13)).status,
    'recorded');
  assert.equal((await claim(x, 13)).status, 'superseded');
  assert.equal(await update(13, 'monthly', 'active', soon, x), 'unknown');
  assert.deepEqual(await purchase(10), { account_id: null, state: 'expired', auto_renewing: false });
  assert.equal(await purchase(13), undefined);
  await service();
  for (const key of [11, 12]) assert.equal(await update(key, 'monthly', 'expired', soon), 'recorded');

  // Replay protection: a finished notification is never processed again; one
  // in progress is reported busy so the store retries; a failed one may be
  // retried; only the current attempt can finish it.
  await service();
  const begin = (store, id) => rpc('billing_notification_begin', [store, id]);
  const finish = (store, id, lease, ok) =>
    rpc('billing_notification_finish', [store, id, lease, ok], ['text', 'text', 'uuid', 'bool']);
  const first = await begin('apple', 'uuid-1');
  assert.equal(first.state, 'claimed');
  assert.deepEqual(await begin('apple', 'uuid-1'), { state: 'busy' });
  assert.equal(await finish('apple', 'uuid-1', '30000000-0000-4000-8000-0000000000aa', true), false);
  assert.equal(await finish('apple', 'uuid-1', first.lease, true), true);
  assert.deepEqual(await begin('apple', 'uuid-1'), { state: 'done' });
  const failed = await begin('google', 'uuid-1');
  assert.equal(failed.state, 'claimed');
  assert.equal(await finish('google', 'uuid-1', failed.lease, false), true);
  const retry = await begin('google', 'uuid-1');
  assert.equal(retry.state, 'claimed');
  assert.notEqual(retry.lease, failed.lease);
  assert.equal(await finish('google', 'uuid-1', failed.lease, true), false);
  await assert.rejects(rpc('billing_notification_begin', ['apple', 'bad id with spaces']), { code: '22023' });

  // Reconciliation picks stale subscriptions once (leased) and never returns
  // tokens in plain text.
  await sql.exec('reset role');
  await sql.exec("update miyori_cloud.store_purchases set verified_at = now() - interval '13 hours'");
  await service();
  const due = await rpc('billing_due', [10]);
  assert(due.length >= 2);
  assert(due.every((item) => item.reference_sealed === sealed && /^[0-9a-f]{64}$/.test(item.key_hex)));
  assert(!due.some((item) => item.plan === 'lifetime'));
  assert.deepEqual(await rpc('billing_due', [10]), []);
  // A store failure defers the purchase for an hour instead of retrying it first.
  await rpc('billing_release', ['google', hex(1)]);
  assert.deepEqual(await rpc('billing_due', [10]), []);
  await sql.exec('reset role');
  await sql.exec("update miyori_cloud.store_purchases set reconcile_lease = now() - interval '1 second'");
  await service();
  assert.equal((await rpc('billing_due', [10])).length, 3);
  await assert.rejects(rpc('billing_due', [500]), { code: '22023' });

  // Unpair ends the partner grant at once; the purchase stays with X.
  await identity(x);
  await rpc('leave_couple', [room]);
  assert.equal((await entitlement(y)).plan, 'free');
  const kept = await entitlement(x);
  assert.deepEqual([kept.plan, kept.source], ['monthly', 'mine']);
  assert.equal(await storagePlan(room), 'free');
  await sql.exec('reset role');
  assert(Number((await sql.query("select count(*) as n from realtime.messages where topic = $1",
    [`miyori-v3:${y}`])).rows[0].n) > 0);

  // The Microsoft Store sells Lifetime only; it opens Plus like the others,
  // is never reconciled without a key from the PC, and a refund closes it.
  await service();
  const pc = (state, plan = 'lifetime', actor = y) =>
    claim(actor, 90, plan, state, null, true, '9NBLGGH5WVP6', 'microsoft');
  await assert.rejects(pc('active', 'monthly'), { code: '22023' });
  assert.equal((await pc('active')).entitlement.plan, 'lifetime');
  assert.equal((await pc('active', 'lifetime', x)).status, 'owned_elsewhere');
  await sql.exec('reset role');
  await sql.exec("update miyori_cloud.store_purchases set verified_at = now() - interval '8 days', reconcile_lease = null");
  await service();
  assert(!(await rpc('billing_due', [50])).some((item) => item.platform === 'microsoft'));
  await pc('revoked');
  await identity(y);
  assert.notEqual((await entitlement(y)).own_state, 'active');
}
