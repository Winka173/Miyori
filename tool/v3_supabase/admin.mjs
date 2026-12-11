// Admin RPCs on a local Supabase stack (migration 0031). Enable with
// MIYORI_TEST_ADMIN=1. Granting the admin role needs the database owner, so
// set MIYORI_TEST_ADMIN_DB_CONTAINER to the local Postgres container name
// (supabase_db_<project>); the test only inserts and removes its own admin row.
import { createHmac } from 'node:crypto';
import { execFileSync } from 'node:child_process';

export const flag = 'MIYORI_TEST_ADMIN';

function totp(secret) {
  const digits = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const bits = [...secret].map((char) => digits.indexOf(char).toString(2).padStart(5, '0')).join('');
  const bytes = Buffer.from((bits.match(/.{8}/g) ?? []).map((byte) => parseInt(byte, 2)));
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30_000)));
  const digest = createHmac('sha1', bytes).update(counter).digest();
  return String((digest.readUInt32BE(digest.at(-1) & 15) & 0x7fffffff) % 1000000).padStart(6, '0');
}

export default async function ({ assert, rpc, client, otp, first, room }) {
  const db = process.env.MIYORI_TEST_ADMIN_DB_CONTAINER;
  assert.match(db ?? '', /^supabase_db_[a-z0-9_-]+$/, 'Set MIYORI_TEST_ADMIN_DB_CONTAINER to the local DB container');
  const owner = (statement) => execFileSync('docker', [
    'exec', db, 'psql', '-U', 'postgres', '-d', 'postgres', '-At', '-v', 'ON_ERROR_STOP=1', '-c', statement,
  ], { encoding: 'utf8' }).trim();

  // A normal partner account is denied.
  await assert.rejects(rpc(first, 'admin_overview'), { code: '42501' });
  const flags = await rpc(first, 'feature_flags');
  assert.equal(typeof flags.guest_migration, 'boolean');
  const status = await rpc(first, 'migration_status', { room, ids: [] });
  assert.equal(status.recordLimit, 10000);

  const admin = client();
  const id = await otp(admin);
  assert.match(id, /^[0-9a-f-]{36}$/);
  // Not granted yet: denied. The owner grants admin only after the account's
  // authenticator is enrolled and verified.
  await assert.rejects(rpc(admin, 'admin_overview'), { code: '42501' });
  const factor = await admin.auth.mfa.enroll({ factorType: 'totp', issuer: 'Miyori QA' });
  assert.equal(factor.error, null);
  assert.equal((await admin.auth.mfa.challengeAndVerify({
    factorId: factor.data.id, code: totp(factor.data.totp.secret),
  })).error, null);
  await assert.rejects(rpc(admin, 'admin_overview'), { code: '42501' });
  owner(`insert into miyori_cloud.admins(account_id, role) values ('${id}', 'operator')`);
  try {
    assert.equal((await rpc(admin, 'admin_whoami')).role, 'operator');
    const overview = await rpc(admin, 'admin_overview');
    assert.ok(overview.accounts.total >= 2);
    assert.ok(!JSON.stringify(overview).includes(room));
    assert.ok(Array.isArray(await rpc(admin, 'admin_jobs', { status_filter: 'failed', page_limit: 10 })));
    assert.equal(await rpc(admin, 'admin_set_flag', { flag: 'maintenance_notice', value: false }), false);
    const audit = await rpc(admin, 'admin_audit', { page_limit: 20 });
    assert.ok(audit.some((row) => row.action === 'set_flag' && row.self));
    assert.ok(Number(owner(`select count(*) from miyori_cloud.admin_audit where actor = '${id}'`)) >= 5);
  } finally {
    owner(`delete from miyori_cloud.admins where account_id = '${id}'`);
  }
  await assert.rejects(rpc(admin, 'admin_overview'), { code: '42501' });
}
