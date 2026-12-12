// Checks migrations 0031 and 0043: factor-bound admin roles, append-only audit, aggregate-only
// overview, safe job actions, feature flags and guest migration status.
export default async function ({ sql, assert, rpc, push, identity, key, newUser, pair, outsider }) {
  const aal = async (level) => sql.query("select set_config('request.jwt.claim.aal', $1, false)", [level]);
  const amr = async (methods) => sql.query("select set_config('request.jwt.claim.amr', $1, false)",
    [JSON.stringify(methods)]);
  const now = () => Math.floor(Date.now() / 1000);
  await sql.exec('reset role');
  const previous = (await sql.query("select current_setting('request.jwt.claim.aal', true) as v")).rows[0].v ?? '';
  const previousAmr = (await sql.query("select current_setting('request.jwt.claim.amr', true) as v")).rows[0].v ?? '';
  const { room, x, y } = await pair();
  const viewer = await newUser();
  const operator = await newUser();
  const [viewerFactor, operatorFactor, otherFactor, phoneFactor, otherSession] = [4010, 4011, 4012, 4013, 4014].map(key);
  await sql.exec('reset role');
  await assert.rejects(sql.query("insert into miyori_cloud.admins(account_id, role) values ($1, 'operator')",
    [operator]), { code: '23514' });
  await sql.query(`insert into auth.mfa_factors(id, user_id, factor_type, status) values
    ($1, $5, 'totp', 'verified'), ($2, $6, 'totp', 'verified'),
    ($3, $5, 'totp', 'unverified'), ($4, $5, 'phone', 'verified')`,
  [viewerFactor, operatorFactor, otherFactor, phoneFactor, viewer, operator]);
  const provision = (account, role, factor) => sql.query(`insert into miyori_cloud.admins(account_id, role, totp_factor_id)
    values ($1, $2, $3)`, [account, role, factor]);
  for (const factor of [otherFactor, phoneFactor, operatorFactor]) {
    await assert.rejects(provision(viewer, 'viewer', factor), { code: '23514' });
  }
  await provision(viewer, 'viewer', viewerFactor);
  await provision(operator, 'operator', operatorFactor);
  await sql.query(`update auth.sessions set aal = 'aal2', factor_id = $2 where id = $1`, [viewer, viewerFactor]);
  await sql.query(`update auth.sessions set aal = 'aal2', factor_id = $2 where id = $1`, [operator, operatorFactor]);
  const grants = (await sql.query("select count(*)::int as n from miyori_cloud.admin_audit where action = 'grant_admin'")).rows[0].n;
  assert.ok(grants >= 2, 'admin grants are audited');

  // Content that must never appear in admin output.
  const secret = 'SECRET-ADMIN-PROBE-7f3a';
  await identity(x);
  await aal('');
  assert.equal((await push(room, 4000, 4001, 0, 'goal', { title: secret, body: secret })).status, 'applied');

  // Non-admins are denied, with or without aal2.
  for (const level of ['', 'aal1', 'aal2']) {
    await aal(level);
    await identity(y);
    await assert.rejects(rpc('admin_overview'), { code: '42501' });
    await assert.rejects(rpc('admin_whoami'), { code: '42501' });
  }
  await identity(null);
  await assert.rejects(rpc('admin_overview'), { code: '42501' });

  // Admins without aal2 are denied.
  for (const level of ['', 'aal1']) {
    await aal(level);
    await identity(viewer);
    await assert.rejects(rpc('admin_overview'), { code: '42501', message: 'Admin access denied' });
  }

  // aal2 without a recent authenticator step (an old app session) is denied.
  await aal('aal2');
  await identity(viewer);
  await amr([{ method: 'otp', timestamp: now() }]);
  await assert.rejects(rpc('admin_whoami'), { code: '42501' });
  await amr([{ method: 'totp', timestamp: now() - 13 * 3600 }]);
  await assert.rejects(rpc('admin_whoami'), { code: '42501' });

  // Admin with a fresh aal2 step is allowed; the overview carries no content.
  await amr([{ method: 'otp', timestamp: now() }, { method: 'totp', timestamp: now() }]);
  assert.deepEqual(await rpc('admin_whoami'), { role: 'viewer', aal: 'aal2' });
  const overview = await sql.transaction(async (tx) => {
    const { rows: [{ value }] } = await tx.query('select public.miyori_v3_admin_overview() as value');
    const { rows: [{ held }] } = await tx.query(`select exists (
      select 1 from pg_locks where locktype = 'advisory' and mode = 'ExclusiveLock'
        and pid = pg_backend_pid() and granted) as held`);
    assert.equal(held, true, 'overview holds the throttle lock until the audit commits');
    return value;
  });
  for (const section of ['accounts', 'couples', 'activity', 'premium', 'storage', 'records', 'jobs', 'push',
    'sync', 'deletions']) {
    assert.ok(overview[section], `overview has ${section}`);
  }
  assert.ok(overview.couples.paired >= 1);
  // Optional sections from other migrations must load, not fall back to errors.
  for (const optional of [overview.push.provider, overview.jobs.scheduler, overview.premium.store,
    overview.storage.media, overview.storage.sealed_files]) {
    if (optional !== undefined) assert.equal(optional.error, undefined);
  }
  assert.ok(overview.records.by_kind.goal >= 1);
  const text = JSON.stringify(overview);
  assert.ok(!text.includes(secret), 'overview leaks content');
  for (const id of [x, y, room, viewer]) assert.ok(!text.includes(id), 'overview leaks identifiers');
  const forbidden = new Set(['title', 'body', 'caption', 'payload', 'token', 'email', 'latitude', 'longitude',
    'location', 'answer', 'account_id', 'couple_id', 'key']);
  const walk = (value) => {
    if (value && typeof value === 'object') {
      for (const [name, inner] of Object.entries(value)) {
        assert.ok(!forbidden.has(name), `overview exposes ${name}`);
        walk(inner);
      }
    }
  };
  walk(overview);
  await assert.rejects(rpc('admin_overview'), { code: '54000' });

  // A newly verified factor cannot authorize this session, even with a fresh
  // aal2 token and another live session authenticated with the approved factor.
  await sql.exec('reset role');
  await sql.query("update auth.mfa_factors set status = 'verified' where id = $1", [otherFactor]);
  await sql.query("insert into auth.sessions(id, user_id, aal, factor_id) values ($1, $2, 'aal2', $3)",
    [otherSession, viewer, viewerFactor]);
  await sql.query('update auth.sessions set factor_id = $2 where id = $1', [viewer, otherFactor]);
  await identity(viewer);
  await assert.rejects(rpc('admin_whoami'), { code: '42501' });
  await sql.exec('reset role');
  await sql.query("update auth.sessions set factor_id = $2, aal = 'aal1' where id = $1", [viewer, viewerFactor]);
  await identity(viewer);
  await assert.rejects(rpc('admin_whoami'), { code: '42501' });
  await sql.exec('reset role');
  await sql.query("update auth.sessions set aal = 'aal2' where id = $1", [viewer]);
  await identity(viewer);
  assert.deepEqual(await rpc('admin_whoami'), { role: 'viewer', aal: 'aal2' });

  // Viewers cannot act or list single jobs; direct table access is denied.
  await assert.rejects(rpc('admin_jobs', ['failed', 50]), { code: '42501' });
  await assert.rejects(rpc('admin_set_flag', ['guest_migration', false]), { code: '42501' });
  await assert.rejects(sql.query('select * from miyori_cloud.admins'), { code: '42501' });
  await assert.rejects(sql.query('select * from miyori_cloud.admin_audit'), { code: '42501' });
  await assert.rejects(sql.query('select * from miyori_cloud.feature_flags'), { code: '42501' });

  // Jobs: retry a failed one, cancel a pending one; payloads stay hidden.
  await sql.exec('reset role');
  const failed = (await sql.query(`select miyori_cloud.schedule_job($1, null, 'admin_probe', 'a',
    now() - interval '1 hour', null, '{"probe":"${secret}"}'::jsonb) as id`, [room])).rows[0].id;
  await sql.query("update miyori_cloud.scheduled_jobs set status = 'failed', last_error = 'provider 500' where id = $1",
    [failed]);
  const release = (await sql.query(`select miyori_cloud.schedule_job($1, null, 'content_release', 'c',
    now() - interval '1 hour') as id`, [room])).rows[0].id;
  await sql.query("update miyori_cloud.scheduled_jobs set status = 'failed' where id = $1", [release]);
  const letter = key(4020);
  await sql.query(`insert into miyori_cloud.sealed_records(couple_id, id, kind, account_id, operation_id,
    revision, cursor, release_at, ciphertext)
    values ($1, $2, 'letter', $3, $2, 2, 1, now() + interval '1 day', decode(repeat('ab', 28), 'hex'))`,
  [room, letter, x]);
  const sealed = (await sql.query(`select miyori_cloud.schedule_job(couple_id, account_id,
    'content_release', id::text, release_at, time_zone, jsonb_build_object('record', id, 'kind', kind)) as id
    from miyori_cloud.sealed_records where couple_id = $1 and id = $2`, [room, letter])).rows[0].id;
  await sql.query(`update miyori_cloud.scheduled_jobs set status = 'failed', due_at = now() - interval '1 hour',
    payload = jsonb_set(payload, '{revision}', '1') where id = $1`, [sealed]);
  const pending = (await sql.query(`select miyori_cloud.schedule_job($1, null, 'admin_probe', 'b',
    now() - interval '1 hour') as id`, [room])).rows[0].id;
  const anniversary = (await sql.query(`select miyori_cloud.schedule_job($1, $2, 'anniversary', 'admin_probe',
    now() - interval '37 minutes', 'Asia/Bangkok') as id`, [room, y])).rows[0].id;
  await sql.query("update miyori_cloud.scheduled_jobs set status = 'failed' where id = $1", [anniversary]);
  await identity(operator);
  const failedList = await rpc('admin_jobs', ['failed', 50]);
  const listed = failedList.find((job) => job.id === failed);
  assert.equal(listed.error, 'provider 500');
  assert.equal(listed.due_at, undefined);
  assert.ok(listed.lag_minutes >= 45);
  for (const [id, kind, lag] of [[sealed, 'content_release', 60], [anniversary, 'anniversary', 30]]) {
    assert.deepEqual(failedList.find((job) => job.id === id),
      { id, kind, status: 'failed', attempts: 0, lag_minutes: lag, error: null });
  }
  assert.ok(!JSON.stringify(failedList).includes(secret));
  assert.ok(!JSON.stringify(failedList).includes(room));
  assert.ok((await rpc('admin_jobs', ['overdue', 50])).some((job) => job.id === pending));
  await assert.rejects(rpc('admin_jobs', ['done', 50]), { code: '22023' });
  assert.equal(await rpc('admin_retry_job', [failed]), true);
  assert.equal(await rpc('admin_retry_job', [failed]), false);
  assert.equal(await rpc('admin_retry_job', [release]), false);
  assert.equal(await rpc('admin_retry_job', [sealed]), false);
  await sql.exec('reset role');
  await sql.query("update miyori_cloud.scheduled_jobs set payload = jsonb_set(payload, '{revision}', '2') where id = $1",
    [sealed]);
  await identity(operator);
  assert.equal(await rpc('admin_retry_job', [sealed]), true);
  await sql.exec('reset role');
  const retriedRelease = (await sql.query(`select j.status, j.due_at = r.release_at and j.due_at > now() as waits
    from miyori_cloud.scheduled_jobs j join miyori_cloud.sealed_records r on r.couple_id = j.couple_id
      and r.id = $2 where j.id = $1`, [sealed, letter])).rows[0];
  assert.deepEqual(retriedRelease, { status: 'pending', waits: true });
  await sql.query('select miyori_cloud.run_due_jobs(50)');
  assert.deepEqual((await sql.query('select id from miyori_cloud.notifications where record_id = $1', [letter])).rows, []);
  // A failed current revision can be retried immediately once its gate opens.
  await sql.query("update miyori_cloud.sealed_records set release_at = now() - interval '1 minute' where id = $1",
    [letter]);
  await sql.query("update miyori_cloud.scheduled_jobs set status = 'failed' where id = $1", [sealed]);
  await identity(operator);
  assert.equal(await rpc('admin_retry_job', [sealed]), true);
  await sql.exec('reset role');
  await sql.query('select miyori_cloud.run_due_jobs(50)');
  assert.deepEqual((await sql.query('select account_id from miyori_cloud.notifications where record_id = $1',
    [letter])).rows, [{ account_id: y }]);
  await identity(operator);
  assert.equal(await rpc('admin_cancel_job', [pending]), true);
  assert.equal(await rpc('admin_cancel_job', [pending]), false);
  await sql.exec('reset role');
  const states = (await sql.query('select id, status, attempts from miyori_cloud.scheduled_jobs where id = any($1::uuid[])',
    [`{${failed},${pending}}`])).rows;
  assert.equal(states.find((job) => job.id === failed).status, 'pending');
  assert.equal(states.find((job) => job.id === pending).status, 'cancelled');

  // Flags: operators toggle existing flags only; apps see only visible flags.
  await sql.exec("insert into miyori_cloud.feature_flags(key, enabled, client_visible) values ('internal_probe', true, false)");
  await identity(operator);
  assert.equal(await rpc('admin_set_flag', ['maintenance_notice', true]), true);
  assert.equal(await rpc('admin_set_flag', ['e2ee_sync', true]), true);
  assert.equal(await rpc('admin_set_flag', ['e2ee_sync', false]), false);
  await assert.rejects(rpc('admin_set_flag', ['made_up_flag', true]), { code: '22023' });
  assert.ok((await rpc('admin_flags')).some((flag) => flag.key === 'internal_probe'));
  await aal('');
  await identity(x);
  const flags = await rpc('feature_flags');
  assert.deepEqual(Object.keys(flags).sort(), ['cloud_restore', 'guest_migration', 'maintenance_notice']);
  assert.equal(flags.maintenance_notice, true);
  await identity(null);
  await assert.rejects(rpc('feature_flags'), { code: '42501' });

  // Every admin action was audited, and the audit log is append-only.
  await aal('aal2');
  await identity(viewer);
  const audit = await rpc('admin_audit', [100, null], ['int', 'bigint']);
  assert.ok(audit.some((row) => row.action === 'view_overview' && row.self));
  assert.ok(!JSON.stringify(audit).includes(viewer));
  await sql.exec('reset role');
  const actions = (await sql.query('select actor, action, target from miyori_cloud.admin_audit where actor = any($1::uuid[])',
    [`{${viewer},${operator}}`])).rows;
  for (const action of ['sign_in', 'view_overview', 'view_jobs', 'retry_job', 'cancel_job', 'set_flag', 'view_flags',
    'view_audit']) {
    assert.ok(actions.some((row) => row.action === action), `audited ${action}`);
  }
  assert.ok(actions.some((row) => row.action === 'set_flag' && row.target === 'maintenance_notice'));
  await assert.rejects(sql.exec('update miyori_cloud.admin_audit set action = \'tampered\''), /append-only/);
  await assert.rejects(sql.exec('delete from miyori_cloud.admin_audit'), /append-only/);
  await assert.rejects(sql.exec('truncate miyori_cloud.admin_audit'), /append-only/);
  await sql.exec("update miyori_cloud.feature_flags set enabled = false where key = 'maintenance_notice'");
  await sql.exec("delete from miyori_cloud.feature_flags where key = 'internal_probe'");
  await sql.query("delete from miyori_cloud.scheduled_jobs where id = any($1::uuid[])",
    [`{${failed},${pending},${release},${anniversary}}`]);
  await sql.query('delete from auth.mfa_factors where id = $1', [viewerFactor]);
  await identity(viewer);
  await assert.rejects(rpc('admin_whoami'), { code: '42501' });

  // Guest migration status: members only, counts only, bounded ids.
  await aal('');
  await identity(x);
  const status = await rpc('migration_status', [room, `{${key(4000)},${key(4999)}}`], ['uuid', 'uuid[]']);
  assert.equal(status.confirmed, 1);
  assert.equal(status.recordLimit, 10000);
  assert.ok(status.records >= 1);
  const many = `{${Array.from({ length: 501 }, (_, i) => key(5000 + i)).join(',')}}`;
  await assert.rejects(rpc('migration_status', [room, many], ['uuid', 'uuid[]']), { code: '22023' });
  await identity(outsider);
  await assert.rejects(rpc('migration_status', [room, '{}'], ['uuid', 'uuid[]']), { code: '42501' });

  await sql.exec('reset role');
  await aal(previous);
  await amr(previousAmr ? JSON.parse(previousAmr) : []);
}
