// Couple Premium against a local stack (migration 0027). Real store purchases
// need Play/App Store sandboxes, so this checks only what runs without them:
// the entitlement RPC for both partners and an outsider, that clients cannot
// reach service-only billing RPCs, and that both Edge Functions refuse
// unauthenticated or unsigned calls.
export const flag = 'MIYORI_TEST_BILLING';

export default async function ({ assert, rpc, first, linked, outsider, endpoint, key }) {
  const free = await rpc(first, 'billing_entitlement');
  assert.equal(free.plan, 'free');
  assert.equal(free.source, null);
  assert.equal(free.storage.plan, 'free');
  assert.equal(typeof free.limits.monthly, 'number');
  assert.equal((await rpc(linked, 'billing_entitlement')).plan, 'free');
  assert.equal((await rpc(outsider, 'billing_entitlement')).storage.used, 0);

  const actor = (await first.auth.getUser()).data.user.id;
  for (const [name, params] of [
    ['billing_claim', { actor, store: 'google', key_hex: '0'.repeat(64), product: 'p', purchase_plan: 'lifetime',
      purchase_state: 'active', env: 'production', expiry: null, renewing: false, is_bound: true,
      sealed: 'x'.repeat(32), observed: new Date().toISOString() }],
    ['billing_update', { store: 'google', key_hex: '0'.repeat(64), product: 'p', purchase_plan: 'lifetime',
      purchase_state: 'active', env: 'production', expiry: null, renewing: false,
      observed: new Date().toISOString() }],
    ['billing_due', { quantity: 5 }],
    ['billing_notification_begin', { store: 'apple', notification: 'n1' }],
  ]) {
    await assert.rejects(rpc(first, name, params), (error) => error.code === '42501');
  }
  assert.equal(await rpc(first, 'billing_verify_begin'), actor);

  const functions = new URL('/functions/v1/', endpoint);
  const call = (path, init) => fetch(new URL(path, functions), { method: 'POST', ...init });
  const anonymous = await call('verify-miyori-purchase', {
    headers: { apikey: key, 'content-type': 'application/json' },
    body: JSON.stringify({ platform: 'google', product: 'p', token: 'x'.repeat(20) }),
  });
  assert([401, 503].includes(anonymous.status), `verify without a user: ${anonymous.status}`);
  const token = (await first.auth.getSession()).data.session.access_token;
  const forged = await call('verify-miyori-purchase', {
    headers: { apikey: key, authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({ platform: 'apple', transaction: 'a.b.c' }),
  });
  // 503 when store secrets are not set locally; 422 when they are.
  assert([422, 503].includes(forged.status), `forged transaction: ${forged.status}`);
  assert.equal((await rpc(first, 'billing_entitlement')).plan, 'free');
  for (const path of ['miyori-store-notifications/google', 'miyori-store-notifications/apple',
    'miyori-store-notifications/reconcile']) {
    const response = await call(path, {
      headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: JSON.stringify({ signedPayload: 'a.b.c', message: { data: 'e30', messageId: '1' } }),
    });
    assert([401, 403, 503].includes(response.status), `${path}: ${response.status}`);
  }
}
