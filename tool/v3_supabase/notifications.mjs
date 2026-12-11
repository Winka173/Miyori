// Notification settings, synced read state and badges on a local Supabase
// stack (migration 0030). Enable with MIYORI_TEST_NOTIFICATIONS=1. The job
// runner check needs the database owner: set MIYORI_TEST_NOTIFICATIONS_DB_CONTAINER
// to the local Postgres container (supabase_db_<project>) to run it.
import { execFileSync } from 'node:child_process';

export const flag = 'MIYORI_TEST_NOTIFICATIONS';

export default async function ({ assert, rpc, randomUUID, first, linked, outsider, room, broadcast, delay }) {
  // Settings: generic previews by default, security cannot be muted.
  const defaults = await rpc(linked, 'notification_settings');
  assert.equal(defaults.preview, 'generic');
  assert.ok(defaults.categories.some((item) => item.category === 'security' && item.optional === false));
  await assert.rejects(rpc(linked, 'set_notification_settings', {
    muted_categories: ['security'], preview_mode: 'generic',
  }), { code: '22023' });
  const saved = await rpc(linked, 'set_notification_settings', {
    muted_categories: ['love'], preview_mode: 'safe', start_at: '22:00', end_at: '07:00', zone: 'Asia/Ho_Chi_Minh',
  });
  assert.deepEqual([saved.muted, saved.preview, saved.quiet_zone], [['love'], 'safe', 'Asia/Ho_Chi_Minh']);

  // A partner edit creates a content-free notice with an event key.
  const secret = `Private plan ${randomUUID()}`;
  const operation = randomUUID();
  assert.equal((await rpc(first, 'push_plan', {
    room, entity: randomUUID(), op: operation, base: 0, kind: 'event',
    values_json: { title: secret, date: '2026-12-24', endDays: '0' }, removed: false,
  })).status, 'applied');
  const notices = await rpc(linked, 'notices', { room });
  const notice = notices.find((item) => item.event_key === operation);
  assert.deepEqual([notice.kind, notice.category, notice.record_kind], ['plan_added', 'plans', 'event']);
  assert.ok(!JSON.stringify(notices).includes(secret));

  // Read on one device: the summary every device reads drops, and a hint arrives.
  const summary = await rpc(linked, 'notice_summary', { room });
  assert.ok(summary.unread >= 1 && summary.events.includes(operation));
  const me = (await linked.auth.getUser()).data.user.id;
  const hint = broadcast(linked, me, 'inbox');
  assert.equal(await hint.status, 'SUBSCRIBED');
  assert.equal(await rpc(linked, 'read_notices', { room, notices: [notice.id] }), 1);
  const signalled = await Promise.race([hint.event, delay(10_000, null, { ref: false })]);
  assert.ok(signalled, 'other devices receive an inbox hint');
  await hint.stop();
  assert.equal((await rpc(linked, 'notice_summary', { room })).unread, summary.unread - 1);
  assert.equal(await rpc(first, 'read_notices', { room, notices: [notice.id] }), 0);
  await assert.rejects(rpc(outsider, 'notices', { room }), { code: '42501' });
  await assert.rejects(rpc(outsider, 'notice_summary', { room }), { code: '42501' });
  await assert.rejects(rpc(linked, 'claim_push', {}), { code: '42501' });
  await rpc(linked, 'read_notices', { room, up_to: new Date().toISOString() });
  assert.equal((await rpc(linked, 'notice_summary', { room })).unread, 0);

  const container = process.env.MIYORI_TEST_NOTIFICATIONS_DB_CONTAINER;
  if (container) {
    assert.match(container, /^supabase_db_[a-z0-9_-]+$/);
    const owner = (statement) => execFileSync('docker', [
      'exec', container, 'psql', '-U', 'postgres', '-d', 'postgres', '-At', '-v', 'ON_ERROR_STOP=1', '-c', statement,
    ], { encoding: 'utf8' }).trim();
    const record = randomUUID();
    owner(`select id from miyori_cloud.couples where id = '${room}' for update;
      with head as (
        insert into miyori_cloud.sealed_heads(couple_id, head) values ('${room}', 1)
        on conflict (couple_id) do update set head = miyori_cloud.sealed_heads.head + 1 returning head
      ) insert into miyori_cloud.sealed_records(couple_id, id, kind, account_id, operation_id,
        revision, cursor, release_at, ciphertext)
      select '${room}', '${record}', 'capsule', '${me}', '${record}', 1, head,
        now() - interval '1 minute', decode(repeat('ab', 28), 'hex') from head;
      select miyori_cloud.schedule_job(couple_id, account_id, 'content_release', id::text,
        release_at, time_zone, jsonb_build_object('record', id, 'kind', kind))
      from miyori_cloud.sealed_records where couple_id = '${room}' and id = '${record}'`);
    owner('select miyori_cloud.run_due_jobs(50)');
    owner('select miyori_cloud.run_due_jobs(50)');
    const released = (await rpc(linked, 'notices', { room })).filter((item) => item.record_id === record);
    assert.deepEqual(released.map((item) => [item.kind, item.record_kind]), [['content_released', 'capsule']]);
    const health = JSON.parse(owner('select miyori_cloud.job_health()'));
    assert.equal(typeof health.lag_seconds, 'number');
    owner(`delete from miyori_cloud.scheduled_jobs where couple_id = '${room}' and dedupe = '${record}';
      delete from miyori_cloud.sealed_records where couple_id = '${room}' and id = '${record}'`);
  }
  await rpc(linked, 'set_notification_settings', { muted_categories: [], preview_mode: 'generic' });
}
