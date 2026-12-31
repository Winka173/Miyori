// Notification categories, previews, quiet hours, read state and badges,
// delivery tracking, and the server job scheduler from migration 0030.
export default async function ({ sql, assert, rpc, push, identity, key, newUser, pair }) {
  const db = async (text, params = []) => {
    await sql.exec('reset role');
    return (await sql.query(text, params)).rows;
  };
  const run = async (text) => {
    await sql.exec('reset role');
    await sql.exec(text);
  };
  const service = async (name, args = [], cast = []) => {
    await sql.exec('reset role');
    await sql.exec('set role service_role');
    return rpc(name, args, cast);
  };
  const uuidPattern = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/;
  const clock = (date) => date.toISOString().slice(11, 16);
  // Other suites may leave queued pushes; this suite counts only its own.
  await db("update miyori_cloud.notification_outbox set state = 'cancelled', finished_at = now() where state = 'queued'");

  const { room, x, y } = await pair();
  for (const account of [x, y]) {
    await identity(account);
    await rpc('set_push', [true], ['bool']);
    await rpc('register_push', [`notification-test-token-${account}`, 'en']);
  }
  const [deviceX] = (await db('select id from miyori_cloud.notification_devices where account_id = $1', [x]));

  // Settings: generic previews by default, security is not optional.
  await identity(x);
  const defaults = await rpc('notification_settings');
  assert.equal(defaults.preview, 'generic');
  assert.deepEqual(defaults.muted, []);
  assert.equal(defaults.push, true);
  assert.equal(defaults.categories.find((item) => item.category === 'security').optional, false);
  assert.equal(defaults.categories.length, 9);
  const settings = (muted, preview, start = null, end = null, zone = 'UTC') =>
    rpc('set_notification_settings', [muted, preview, start, end, zone], ['text[]', 'text', 'time', 'time', 'text']);
  await assert.rejects(settings('{security}', 'generic'), { code: '22023' });
  await assert.rejects(settings('{made_up}', 'generic'), { code: '22023' });
  await assert.rejects(settings('{}', 'full_text'), { code: '22023' });
  await assert.rejects(settings('{}', 'generic', '22:00', null), { code: '22023' });
  await assert.rejects(settings('{}', 'generic', null, null, 'Mars/Base'), { code: '22023' });
  await assert.rejects(db("update miyori_cloud.notification_preferences set muted = '{security}' where account_id = $1",
    [x]), { code: '23514' });
  const saved = await settings('{plans,love,plans}', 'safe');
  assert.deepEqual(saved.muted, ['love', 'plans']);
  assert.equal(saved.preview, 'safe');

  // Category off: the plan notice is kept in the inbox, its push is cancelled.
  const secret = 'Anniversary dinner at our secret place';
  await identity(y);
  assert.equal((await push(room, 3001, 3002, 0, 'event', { title: secret, date: '2026-12-24' })).status, 'applied');
  const mutedNotice = (await db("select id, category, record_kind from miyori_cloud.notifications where account_id = $1 and kind = 'plan_added'", [x]))[0];
  assert.deepEqual([mutedNotice.category, mutedNotice.record_kind], ['plans', 'event']);
  assert.deepEqual(await service('claim_push', [32], ['int']), []);
  assert.equal((await db('select state from miyori_cloud.notification_outbox where notification_id = $1',
    [mutedNotice.id]))[0].state, 'cancelled');

  // Quiet hours in the recipient's zone move the push to the end of the window.
  const now = Date.now();
  await identity(x);
  await settings('{}', 'safe', clock(new Date(now - 3600_000)), clock(new Date(now + 3600_000)), 'UTC');
  await identity(y);
  assert.equal((await push(room, 3003, 3004, 0, 'goal', { title: 'Picnic', date: '' })).status, 'applied');
  const quietNotice = (await db("select id, category from miyori_cloud.notifications where account_id = $1 and record_id = $2",
    [x, key(3003)]))[0];
  assert.deepEqual(await service('claim_push', [32], ['int']), []);
  const deferred = (await db('select state, next_attempt, attempts from miyori_cloud.notification_outbox where notification_id = $1',
    [quietNotice.id]))[0];
  assert.equal(deferred.state, 'queued');
  assert.equal(deferred.attempts, 0);
  assert.ok(deferred.next_attempt.getTime() > now + 30 * 60_000, 'deferred past quiet hours');

  // Quiet hours that change release what waits; the gate decides again.
  const waiting = async (id) => (await db(
    'select state, next_attempt from miyori_cloud.notification_outbox where notification_id = $1', [id]))[0];
  await identity(x);
  await settings('{}', 'safe', clock(new Date(now - 3600_000)), clock(new Date(now + 7200_000)), 'UTC');
  assert.ok((await waiting(quietNotice.id)).next_attempt.getTime() <= Date.now() + 1000, 'claimable at once');
  assert.deepEqual(await service('claim_push', [32], ['int']), []);
  assert.ok((await waiting(quietNotice.id)).next_attempt.getTime() > now + 90 * 60_000, 'deferred to the new end');
  // A notice read in the meantime no longer rings when quiet hours end.
  await identity(y);
  assert.equal((await push(room, 3005, 3006, 0, 'goal', { title: 'Read already', date: '' })).status, 'applied');
  const readNotice = (await db('select id from miyori_cloud.notifications where account_id = $1 and record_id = $2',
    [x, key(3005)]))[0];
  assert.deepEqual(await service('claim_push', [32], ['int']), []);
  assert.equal((await waiting(readNotice.id)).state, 'queued');
  await identity(x);
  await rpc('read_notices', [room, [readNotice.id], null]);
  assert.equal((await waiting(readNotice.id)).state, 'cancelled');
  assert.equal((await waiting(quietNotice.id)).state, 'queued', 'only the notice that was read');

  // Security notices bypass ordinary job backlog, push throttling, quiet hours and dedupe.
  await db(`with ordinary as (
      insert into miyori_cloud.notifications(account_id, couple_id, kind, event_key)
      select $1, $2, 'question_answered', gen_random_uuid() from generate_series(1, 6)
      returning id
    ) insert into miyori_cloud.notification_outbox(notification_id, device_id, state, accepted_at, finished_at)
      select id, $3, 'provider_accepted', now(), now() from ordinary`, [x, room, deviceX.id]);
  await identity(x);
  await settings('{}', 'safe');
  assert.equal((await db(`select miyori_cloud.push_gate($1, $2, 'questions', now(), $3, now()) > now() as delayed`,
    [x, room, deviceX.id]))[0].delayed, true);
  await identity(x);
  await settings('{questions}', 'safe', clock(new Date(now - 3600_000)), clock(new Date(now + 3600_000)), 'UTC');
  const olderJob = (await db(`select miyori_cloud.schedule_job($1, $2, 'content_release', 'push-test:older',
    now() - interval '1 minute') as id`, [room, y]))[0].id;
  await identity(x);
  await assert.rejects(settings('{security}', 'safe'), { code: '22023' });
  const secondSession = key(3999);
  const duplicateEvent = (await db(`select miyori_cloud.add_notice($1, $2, 'question_answered', null,
    md5('miyori-sign-in:sign-in:' || $3::text)::uuid) as id`, [room, x, secondSession]))[0].id;
  await db('insert into auth.sessions(id, user_id) values ($1, $2)', [secondSession, x]);
  assert.equal((await db("select count(*)::int as n from miyori_cloud.notifications where kind = 'security_sign_in' and account_id = $1", [x]))[0].n, 0);
  const [prioritized] = await db('select * from miyori_cloud.claim_jobs(1)');
  assert.equal(prioritized.kind, 'security_sign_in');
  assert.equal((await db('select status from miyori_cloud.scheduled_jobs where id = $1', [olderJob]))[0].status, 'pending');
  assert.equal((await db('select miyori_cloud.execute_job($1, $2) as outcome',
    [prioritized.id, prioritized.lease_id]))[0].outcome, 'done');
  await run('call miyori_cloud.run_jobs(50)');
  const securityJobs = await service('claim_push', [1], ['int']);
  assert.equal(securityJobs.length, 1);
  assert.deepEqual(Object.keys(securityJobs[0]).sort(), ['badge', 'category', 'device_id', 'kind', 'lease_id', 'locale',
    'notification_id', 'preview', 'record_kind', 'token'].sort());
  assert.equal(securityJobs[0].kind, 'security_sign_in');
  assert.equal(securityJobs[0].category, 'security');
  assert.equal(securityJobs[0].preview, 'safe');
  assert.equal(securityJobs[0].device_id, deviceX.id);
  assert.ok(securityJobs[0].badge >= 3);
  assert.equal((await db('select state, lease_id from miyori_cloud.notification_outbox where notification_id = $1',
    [duplicateEvent]))[0].lease_id, null);
  const ids = (job) => [job.notification_id, job.device_id, job.lease_id];
  assert.equal(await service('authorize_push', ids(securityJobs[0])), true);
  // The final check re-reads preferences: a preview changed after the claim applies.
  await identity(x);
  await settings('{}', 'generic', clock(new Date(now - 3600_000)), clock(new Date(now + 3600_000)), 'UTC');
  const fresh = await service('authorize_push_payload', ids(securityJobs[0]));
  assert.deepEqual([fresh.kind, fresh.preview], ['security_sign_in', 'generic']);
  await db("update miyori_cloud.notification_outbox set leased_until = now() - interval '1 second' where notification_id = $1",
    [securityJobs[0].notification_id]);
  assert.equal(await service('authorize_push_payload', ids(securityJobs[0])), null);
  assert.equal(await service('finish_push', [...ids(securityJobs[0]), 'invalid_token']), false);
  assert.equal((await db('select id from miyori_cloud.notification_devices where id = $1', [deviceX.id])).length, 1);
  const [reclaimed] = await service('claim_push', [1], ['int']);
  assert.equal(reclaimed.notification_id, securityJobs[0].notification_id);
  assert.notEqual(reclaimed.lease_id, securityJobs[0].lease_id);
  assert.equal(await service('finish_push', [...ids(securityJobs[0]), 'provider_accepted']), false);
  // Retries are bounded: an exhausted retry becomes a dead letter.
  await db('update miyori_cloud.notification_outbox set attempts = 5 where notification_id = $1',
    [reclaimed.notification_id]);
  assert.equal(await service('finish_push', [...ids(reclaimed), 'retry']), true);
  const dead = (await db('select state, last_outcome, finished_at from miyori_cloud.notification_outbox where notification_id = $1',
    [securityJobs[0].notification_id]))[0];
  assert.deepEqual([dead.state, dead.last_outcome], ['dead_letter', 'attempts_exhausted']);
  const health = (await db('select miyori_cloud.notification_health() as h'))[0].h;
  assert.ok(health.dead_letter >= 1);
  assert.ok(!uuidPattern.test(JSON.stringify(health)));
  const allPushes = JSON.stringify(await db('select * from miyori_cloud.notification_outbox'));
  assert.ok(!allPushes.includes(secret));
  assert.ok(!JSON.stringify(await db('select * from miyori_cloud.notifications')).includes(secret));

  // Letter and capsule pushes render from the final device, preview and badge settings.
  await db(`update miyori_cloud.notification_outbox set accepted_at = now() - interval '11 minutes'
    where device_id = $1 and state = 'provider_accepted'`, [deviceX.id]);
  await identity(x);
  await settings('{}', 'safe');
  await db(`select miyori_cloud.add_notice($1, $2, 'content_released', $3, $3, 'letter'),
    miyori_cloud.add_notice($1, $2, 'content_released', $4, $4, 'capsule')`, [room, x, key(3011), key(3012)]);
  const releases = (await service('claim_push', [32], ['int'])).filter((job) => job.kind === 'content_released');
  assert.deepEqual(releases.map((job) => job.record_kind).sort(), ['capsule', 'letter']);
  await identity(x);
  await settings('{}', 'generic');
  await rpc('register_push', [releases[0].token, 'vi']);
  await rpc('read_notices', [room, `{${releases[0].notification_id}}`, null], ['uuid', 'uuid[]', 'timestamptz']);
  await assert.rejects(rpc('authorize_push_payload', ids(releases[0])), { code: '42501' });
  for (const job of releases) {
    assert.equal(job.preview, 'safe');
    assert.deepEqual(await service('authorize_push_payload', ids(job)), {
      notification_id: job.notification_id, token: job.token, locale: 'vi', kind: job.kind, category: 'gifts',
      record_kind: job.record_kind, preview: 'generic', badge: job.badge - 1,
    });
  }
  await identity(x);
  await settings('{gifts}', 'safe');
  assert.equal(await service('authorize_push_payload', ids(releases[0])), null);
  await identity(x);
  await settings('{}', 'safe', clock(new Date(now - 3600_000)), clock(new Date(now + 3600_000)), 'UTC');
  assert.equal(await service('authorize_push_payload', ids(releases[0])), null);
  await identity(x);
  await settings('{}', 'generic');
  await db("update auth.sessions set not_after = now() - interval '1 second' where id = $1", [x]);
  assert.equal(await service('authorize_push_payload', ids(releases[0])), null);
  await db('update auth.sessions set not_after = null where id = $1', [x]);
  await db("update miyori_cloud.notifications set created_at = now() - interval '25 hours' where id = $1",
    [releases[0].notification_id]);
  assert.equal(await service('authorize_push_payload', ids(releases[0])), null, 'an aged notice cannot be submitted');
  await identity(x);
  await rpc('set_push', [false], ['bool']);
  assert.equal(await service('authorize_push_payload', ids(releases[1])), null);
  assert.equal(await service('finish_push', [...ids(releases[1]), 'provider_accepted']), false);
  assert.deepEqual((await db(`select state, lease_id from miyori_cloud.notification_outbox where notification_id = $1`,
    [releases[1].notification_id]))[0], { state: 'cancelled', lease_id: null });
  await identity(x);
  await rpc('set_push', [true], ['bool']);

  // Unread count and read state are shared by every device of the account.
  await db('delete from realtime.messages');
  await identity(x);
  const listed = await rpc('notices', [room]);
  const summary = await rpc('notice_summary', [room]);
  assert.equal(summary.unread, listed.filter((item) => !item.read_at).length);
  assert.ok(summary.unread >= 4);
  assert.ok(summary.events.includes(key(3002)), 'plan notices carry the operation as event key');
  assert.ok(!summary.events.includes(secondSession), 'event keys do not reveal Auth session ids');
  const security = listed.find((item) => item.kind === 'security_sign_in');
  assert.equal(security.category, 'security');
  assert.deepEqual((await rpc('notices', [null])).map((item) => item.id), [security.id]);
  assert.ok(!(await rpc('inbox', [room])).some((item) => item.id === security.id));
  await identity(y);
  assert.equal(await rpc('read_notices', [room, `{${security.id}}`, null], ['uuid', 'uuid[]', 'timestamptz']), 0);
  await identity(x);
  await assert.rejects(rpc('read_notices', [room, null, null], ['uuid', 'uuid[]', 'timestamptz']), { code: '22023' });
  assert.equal(await rpc('read_notices', [room, `{${security.id}}`, null], ['uuid', 'uuid[]', 'timestamptz']), 1);
  assert.equal((await rpc('notice_summary', [room])).unread, summary.unread - 1);
  assert.equal(await rpc('read_notices', [room, null, new Date().toISOString()], ['uuid', 'uuid[]', 'timestamptz']),
    summary.unread - 1);
  const after = await rpc('notice_summary', [room]);
  assert.deepEqual([after.unread, after.events], [0, []]);
  const hints = await db("select payload, event, topic from realtime.messages where topic = $1", [`miyori-v3:${x}`]);
  assert.ok(hints.length >= 2);
  for (const hint of hints) assert.deepEqual([hint.payload, hint.event], [{}, 'inbox']);
  await identity(await newUser());
  await assert.rejects(rpc('notices', [room]), { code: '42501' });
  await assert.rejects(rpc('notice_summary', [room]), { code: '42501' });
  assert.deepEqual(await rpc('notices', [null]), []);

  // Scheduler: two claimers, lease expiry, stale lease rejected, idempotent run.
  const schedule = async (kind, dedupe, account, payload, room_ = room) => (await db(
    `select miyori_cloud.schedule_job($1, $2, $3, $4, now() - interval '1 minute', null, $5::jsonb) as id`,
    [room_, account, kind, dedupe, JSON.stringify(payload)]))[0].id;
  const claim = async () => (await db('select * from miyori_cloud.claim_jobs(50)'));
  const execute = async (job, lease) => (await db('select miyori_cloud.execute_job($1, $2) as outcome', [job, lease]))[0].outcome;
  const letter = key(3101);
  await db(`insert into miyori_cloud.sealed_records(couple_id, id, kind, account_id, operation_id,
    revision, cursor, release_at, ciphertext)
    values ($1, $2, 'letter', $3, $2, 1, 1, now() - interval '1 minute', decode(repeat('ab', 28), 'hex'))`,
  [room, letter, y]);
  const scheduleRelease = async (record) => (await db(`select miyori_cloud.schedule_job(couple_id, account_id,
    'content_release', id::text, release_at, time_zone, jsonb_build_object('record', id, 'kind', kind)) as id
    from miyori_cloud.sealed_records where couple_id = $1 and id = $2`, [room, record]))[0].id;
  const release = await scheduleRelease(letter);
  const firstClaim = (await claim()).find((job) => job.id === release);
  assert.ok(firstClaim, 'first claimer leases the job');
  assert.ok(!(await claim()).some((job) => job.id === release), 'second claimer skips a live lease');
  await db("update miyori_cloud.scheduled_jobs set lease_until = now() - interval '1 second' where id = $1", [release]);
  const retaken = (await claim()).find((job) => job.id === release);
  assert.ok(retaken && retaken.lease_id !== firstClaim.lease_id, 'an expired lease is claimed again');
  assert.equal(await execute(release, firstClaim.lease_id), 'skipped');
  // A lease that ran out is not executed, even by its holder.
  await db("update miyori_cloud.scheduled_jobs set lease_until = now() - interval '1 second' where id = $1", [release]);
  assert.equal(await execute(release, retaken.lease_id), 'skipped');
  await db("update miyori_cloud.scheduled_jobs set lease_until = now() + interval '1 minute' where id = $1", [release]);
  assert.equal(await execute(release, retaken.lease_id), 'done');
  assert.equal(await execute(release, retaken.lease_id), 'skipped');
  const releaseRow = (await db('select status, attempts from miyori_cloud.scheduled_jobs where id = $1', [release]))[0];
  assert.deepEqual([releaseRow.status, releaseRow.attempts], ['done', 2]);
  // The job's account is the author: a letter notifies only the partner.
  const released = await db(`select account_id, kind, record_id, record_kind, category from miyori_cloud.notifications
    where record_id = $1`, [letter]);
  assert.deepEqual(released, [{ account_id: x, kind: 'content_released', record_id: letter, record_kind: 'letter',
    category: 'gifts' }]);
  await db("select miyori_cloud.job_content_release(j) from miyori_cloud.scheduled_jobs j where j.id = $1", [release]);
  assert.equal((await db('select count(*)::int as n from miyori_cloud.notifications where record_id = $1', [letter]))[0].n, 1);
  // Re-enqueueing under the same key revives the job but cannot repeat the notice for that revision.
  const revived = await scheduleRelease(letter);
  assert.equal(revived, release);
  assert.deepEqual(Object.values((await db('select status, attempts from miyori_cloud.scheduled_jobs where id = $1',
    [release]))[0]), ['pending', 0]);
  await run('call miyori_cloud.run_jobs(50)');
  assert.equal((await db('select count(*)::int as n from miyori_cloud.notifications where record_id = $1', [letter]))[0].n, 1);
  await assert.rejects(db(`select miyori_cloud.schedule_job($1, null, 'content_release', 'big', now(), null, $2::jsonb)`,
    [room, JSON.stringify({ record: letter, pad: 'x'.repeat(3000) })]), { code: '22023' });

  // A lease for an obsolete revision cannot notify even when the current revision is open.
  const regated = key(3104);
  await db(`insert into miyori_cloud.sealed_records(couple_id, id, kind, account_id, operation_id,
    revision, cursor, release_at, ciphertext)
    values ($1, $2, 'capsule', $3, $2, 2, 2, now() - interval '1 minute', decode(repeat('ab', 28), 'hex'))`,
  [room, regated, y]);
  const regatedJob = await scheduleRelease(regated);
  await db("update miyori_cloud.scheduled_jobs set payload = jsonb_set(payload, '{revision}', '1') where id = $1",
    [regatedJob]);
  const runRelease = async () => execute(regatedJob, (await claim()).find((job) => job.id === regatedJob).lease_id);
  const capsuleRecipients = async () => (await db(`select account_id from miyori_cloud.notifications
    where record_id = $1 and kind = 'content_released' order by account_id`, [regated])).map((row) => row.account_id);
  assert.equal(await runRelease(), 'cancelled');
  assert.deepEqual(await capsuleRecipients(), []);

  // Reopen the job for the current revision, then move its gate independently.
  assert.equal(await scheduleRelease(regated), regatedJob);
  const [futureGate] = await db(`update miyori_cloud.sealed_records set release_at = now() + interval '1 day'
    where couple_id = $1 and id = $2 returning release_at`, [room, regated]);
  assert.equal(await runRelease(), 'rescheduled');
  assert.deepEqual(await capsuleRecipients(), []);
  const [postponed] = await db('select status, due_at from miyori_cloud.scheduled_jobs where id = $1', [regatedJob]);
  assert.deepEqual(postponed, { status: 'pending', due_at: futureGate.release_at });
  // Simulate the release time passing.
  await db(`with opened as (
    update miyori_cloud.sealed_records set release_at = now() - interval '1 minute'
    where couple_id = $1 and id = $2 returning release_at
  ) update miyori_cloud.scheduled_jobs set due_at = opened.release_at from opened where id = $3`,
  [room, regated, regatedJob]);
  assert.equal(await runRelease(), 'done');
  assert.deepEqual(await capsuleRecipients(), [x, y].sort());

  // Cancellation reaches a leased job before it runs.
  const capsule = await schedule('content_release', 'release:cancelled', y, { record: key(3102), kind: 'capsule' });
  const leased = (await claim()).find((job) => job.id === capsule);
  await db(`select miyori_cloud.cancel_job($1, 'content_release', 'release:cancelled')`, [room]);
  assert.equal(await execute(capsule, leased.lease_id), 'skipped');
  assert.equal((await db('select status from miyori_cloud.scheduled_jobs where id = $1', [capsule]))[0].status, 'cancelled');
  assert.equal((await db('select count(*)::int as n from miyori_cloud.notifications where record_id = $1', [key(3102)]))[0].n, 0);

  // A lease that expires inside a handler rolls back the handler and leaves the job reclaimable.
  await run(`create sequence miyori_cloud.expiry_probe_runs;
    create function miyori_cloud.job_probe_expiry(job miyori_cloud.scheduled_jobs) returns jsonb
    language plpgsql set search_path = '' as $$ begin
      perform nextval('miyori_cloud.expiry_probe_runs');
      perform miyori_cloud.add_notice(job.couple_id, job.account_id, 'question_answered', null, job.id);
      if job.attempts = 1 then perform pg_sleep_until(job.lease_until); end if;
      return '{"status":"done"}'::jsonb;
    end; $$;
    insert into miyori_cloud.job_handlers(kind, handler)
      values ('probe_expiry', 'miyori_cloud.job_probe_expiry(miyori_cloud.scheduled_jobs)');`);
  const expiring = await schedule('probe_expiry', 'expiry-probe', x, {});
  const expiringLease = (await claim()).find((job) => job.id === expiring).lease_id;
  await db("update miyori_cloud.scheduled_jobs set lease_until = clock_timestamp() + interval '1 second' where id = $1",
    [expiring]);
  const probeNotices = async () => (await db('select count(*)::int as n from miyori_cloud.notifications where event_key = $1',
    [expiring]))[0].n;
  assert.equal(await execute(expiring, expiringLease), 'skipped');
  assert.equal((await db('select is_called from miyori_cloud.expiry_probe_runs'))[0].is_called, true);
  assert.equal(await probeNotices(), 0);
  const newLease = (await claim()).find((job) => job.id === expiring).lease_id;
  assert.notEqual(newLease, expiringLease);
  assert.equal(await execute(expiring, expiringLease), 'skipped');
  assert.equal(await execute(expiring, newLease), 'done');
  assert.equal(await probeNotices(), 1);

  // Invalid payloads are cancelled, failures retry with backoff and stop.
  const invalid = await schedule('content_release', 'release:invalid', y, { record: 'not-a-uuid', kind: 'letter' });
  await run(`create function miyori_cloud.job_probe_failure(job miyori_cloud.scheduled_jobs) returns jsonb
    language plpgsql set search_path = '' as $$ begin raise exception 'probe'; end; $$;
    insert into miyori_cloud.job_handlers(kind, handler, max_attempts)
      values ('probe_failure', 'miyori_cloud.job_probe_failure(miyori_cloud.scheduled_jobs)', 2);`);
  const failing = await schedule('probe_failure', 'probe', null, {});
  const firstRun = (await db('select miyori_cloud.run_due_jobs(50) as counts'))[0].counts;
  assert.ok(firstRun.retry >= 1 && firstRun.cancelled >= 1);
  assert.equal((await db('select status, last_error from miyori_cloud.scheduled_jobs where id = $1', [invalid]))[0].status,
    'cancelled');
  const retried = (await db('select status, last_error, due_at from miyori_cloud.scheduled_jobs where id = $1', [failing]))[0];
  assert.deepEqual([retried.status, retried.last_error], ['pending', 'sqlstate P0001']);
  assert.ok(retried.due_at.getTime() > Date.now());
  await db("update miyori_cloud.scheduled_jobs set due_at = now() - interval '10 minutes' where id = $1", [failing]);
  const jobHealth = (await db('select miyori_cloud.job_health() as h'))[0].h;
  assert.ok(jobHealth.lag_seconds >= 600 && jobHealth.by_kind.probe_failure === 1);
  assert.ok(!uuidPattern.test(JSON.stringify(jobHealth)));
  await db('select miyori_cloud.run_due_jobs(50)');
  assert.equal((await db('select status from miyori_cloud.scheduled_jobs where id = $1', [failing]))[0].status, 'failed');
  await run(`delete from miyori_cloud.scheduled_jobs where kind = 'probe_failure';
    delete from miyori_cloud.job_handlers where kind = 'probe_failure';
    drop function miyori_cloud.job_probe_failure(miyori_cloud.scheduled_jobs);`);

  // Membership is checked again at execution after unpairing.
  const other = await pair();
  const orphan = await schedule('content_release', 'release:orphan', other.y, { record: key(3103), kind: 'letter' },
    other.room);
  await identity(other.x);
  await rpc('leave_couple', [other.room]);
  assert.equal((await db('select status from miyori_cloud.scheduled_jobs where id = $1', [orphan]))[0].status, 'cancelled');
  await db("update miyori_cloud.scheduled_jobs set status = 'pending', finished_at = null where id = $1", [orphan]);
  await db('select miyori_cloud.run_due_jobs(50)');
  const orphanRow = (await db('select status, last_error from miyori_cloud.scheduled_jobs where id = $1', [orphan]))[0];
  assert.deepEqual([orphanRow.status, orphanRow.last_error], ['cancelled', 'membership_ended']);
  assert.equal((await db('select count(*)::int as n from miyori_cloud.notifications where record_id = $1', [key(3103)]))[0].n, 0);
  await identity(other.y);
  const closed = await rpc('notices', [null]);
  assert.deepEqual(closed.map((item) => [item.kind, item.category, item.record_id]),
    [['security_couple_closed', 'security', null]]);
  await identity(other.x);
  assert.deepEqual(await rpc('notices', [null]), [], 'the account that left gets no notice');

  // Anniversaries: Feb 29 falls on Feb 28 in other years, 09:00 local across DST.
  const day = async (text, params) => (await db(text, params))[0].d;
  assert.equal(await day("select miyori_cloud.anniversary_in('2024-02-29', 2027)::text as d"), '2027-02-28');
  assert.equal(await day("select miyori_cloud.anniversary_in('2024-02-29', 2028)::text as d"), '2028-02-29');
  assert.equal(await day("select miyori_cloud.next_anniversary('2024-02-29', 'UTC', '2027-03-01')::text as d"), '2028-02-29');
  assert.equal(await day("select miyori_cloud.next_anniversary('2026-12-11', 'UTC', '2026-12-20')::text as d"), '2027-12-11');
  await db("set timezone = 'UTC'");
  assert.equal(await day("select miyori_cloud.anniversary_at('2027-03-13', 'America/New_York')::text as d"),
    '2027-03-13 14:00:00+00');
  assert.equal(await day("select miyori_cloud.anniversary_at('2027-03-14', 'America/New_York')::text as d"),
    '2027-03-14 13:00:00+00');
  const couple = await pair();
  await identity(couple.y);
  assert.equal((await rpc('push_plan', [couple.room, couple.room, key(3201), 0, 'counter',
    JSON.stringify({ title: 'Relationship start date', date: '2024-02-29' }), false],
  ['uuid', 'uuid', 'uuid', 'int', 'text', 'jsonb', 'bool'])).status, 'applied');
  const anniversaries = async () => db(`select account_id, due_at, time_zone, payload, status from miyori_cloud.scheduled_jobs
    where couple_id = $1 and kind = 'anniversary' order by account_id`, [couple.room]);
  const scheduled = await anniversaries();
  assert.equal(scheduled.length, 2);
  for (const job of scheduled) {
    assert.equal(job.payload.day, '2027-02-28');
    assert.equal(job.due_at.toISOString(), '2027-02-28T09:00:00.000Z');
  }
  await identity(couple.x);
  await settings('{}', 'generic', null, null, 'Asia/Ho_Chi_Minh');
  const moved = (await anniversaries()).find((job) => job.account_id === couple.x);
  assert.equal(moved.due_at.toISOString(), '2027-02-28T02:00:00.000Z');
  assert.equal(moved.time_zone, 'Asia/Ho_Chi_Minh');
  await db(`update miyori_cloud.scheduled_jobs set due_at = now() - interval '1 minute'
    where couple_id = $1 and kind = 'anniversary' and account_id = $2`, [couple.room, couple.x]);
  await run('call miyori_cloud.run_jobs(50)');
  await run('call miyori_cloud.run_jobs(50)');
  const rescheduled = (await anniversaries()).find((job) => job.account_id === couple.x);
  assert.deepEqual([rescheduled.status, rescheduled.payload.day], ['pending', '2028-02-29']);
  assert.equal(rescheduled.due_at.toISOString(), '2028-02-29T02:00:00.000Z');
  await identity(couple.x);
  const celebrated = (await rpc('notices', [couple.room])).filter((item) => item.kind === 'anniversary');
  assert.deepEqual(celebrated.map((item) => [item.category, item.record_id]), [['anniversaries', null]]);
  await identity(couple.x);
  await rpc('leave_couple', [couple.room]);
  assert.deepEqual((await anniversaries()).map((job) => job.status), ['cancelled', 'cancelled']);
}
