import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { createHash, createHmac, randomUUID } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { readdir } from 'node:fs/promises';
import { setTimeout as delay } from 'node:timers/promises';

const input = process.env;
const endpoint = new URL(input.MIYORI_TEST_SUPABASE_URL ?? 'http://127.0.0.1:54321');
const mail = new URL(input.MIYORI_TEST_MAIL_URL ?? 'http://127.0.0.1:54324');
const safe = (url) => url.protocol === 'http:' && ['127.0.0.1', 'localhost'].includes(url.hostname);
assert(safe(endpoint) && safe(mail), 'This test only creates synthetic accounts on a local stack');
const key = input.MIYORI_TEST_SUPABASE_KEY;
assert(key, 'Set MIYORI_TEST_SUPABASE_KEY to the local publishable key');
const root = input.MIYORI_TEST_NODE_ROOT;
const require = root ? createRequire(resolve(root, 'package.json')) : createRequire(import.meta.url);
const { createClient } = require('@supabase/supabase-js');
const clients = [];
const client = () => {
  const sdk = createClient(endpoint.origin, key, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  clients.push(sdk);
  return sdk;
};

async function otp(sdk, email = `qa-${randomUUID()}@example.com`) {
  assert.equal((await sdk.auth.signInWithOtp({ email })).error, null);
  let code;
  for (let attempt = 0; attempt < 20 && !code; attempt++) {
    const list = await (await fetch(new URL('/api/v1/messages', mail))).json();
    const matching = list.messages.find((message) =>
      message.To.some((recipient) => recipient.Address === email)
    );
    if (matching) {
      const record = await (await fetch(new URL(`/api/v1/message/${matching.ID}`, mail))).json();
      code = record.HTML?.match(/<strong>(\d{6})<\/strong>/)?.[1];
    }
    if (!code) await delay(200);
  }
  assert(code, 'Mailpit did not receive the verification email');
  const verified = await sdk.auth.verifyOtp({ email, token: code, type: 'email' });
  assert.equal(verified.error, null);
  assert(verified.data.session?.access_token);
  await sdk.realtime.setAuth(verified.data.session.access_token);
  return verified.data.user.id;
}

async function rpc(sdk, name, params) {
  const { data, error } = await sdk.rpc(`miyori_v3_${name}`, params);
  if (error) throw Object.assign(new Error(error.message), { code: error.code });
  return data;
}

function broadcast(sdk, account, eventName = 'changed') {
  let changed;
  const event = new Promise((resolve) => { changed = resolve; });
  const channel = sdk.channel(`miyori-v3:${account}`, { config: { private: true } })
    .on('broadcast', { event: eventName }, ({ payload }) => changed(payload));
  const status = new Promise((resolve) => {
    channel.subscribe((state) => resolve(state), 8000);
  });
  return {
    status: Promise.race([status, delay(10_000, 'CLIENT_TIMEOUT', { ref: false })]),
    event,
    stop: () => sdk.removeChannel(channel),
  };
}

function totp(secret) {
  const digits = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const bits = [...secret].map((char) => digits.indexOf(char).toString(2).padStart(5, '0')).join('');
  const secretBytes = Buffer.from((bits.match(/.{8}/g) ?? []).map((byte) => parseInt(byte, 2)));
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30_000)));
  const digest = createHmac('sha1', secretBytes).update(counter).digest();
  return String((digest.readUInt32BE(digest.at(-1) & 15) & 0x7fffffff) % 1000000).padStart(6, '0');
}

async function accountDeletionScenario() {
  const worker = new URL(input.MIYORI_TEST_DELETION_EDGE_URL);
  const cronSecret = input.MIYORI_TEST_DELETION_CRON_SECRET;
  const db = input.MIYORI_TEST_PHOTO_DB_CONTAINER;
  assert(safe(worker) && cronSecret?.length >= 32 && /^supabase_db_miyori-v3-[a-z-]+$/.test(db),
    'Account deletion QA needs a dedicated local Edge and PostgreSQL fixture');
  const fixture = (sql) => execFileSync('docker', [
    'exec', db, 'psql', '-U', 'postgres', '-d', 'postgres', '-At', '-v', 'ON_ERROR_STOP=1', '-c', sql,
  ], { encoding: 'utf8' }).trim();
  const owner = client();
  const partner = client();
  const anonymous = client();
  const ownerId = await otp(owner);
  await otp(partner);
  const room = (await rpc(owner, 'create_couple')).id;
  const invitation = await rpc(owner, 'create_invite', { room });
  assert.equal((await rpc(partner,'join_couple',{code:invitation.code})).status,'paired');
  const { encode } = require('jpeg-js');
  const bytes = encode({ data: new Uint8Array(32 * 24 * 4).fill(150), width: 32, height: 24 }, 78).data;
  const image = await rpc(partner,'photo_prepare',{
    room, operation:randomUUID(), digest:createHash('sha256').update(bytes).digest('hex'), description:'Deletion fixture',
  });
  assert.equal((await partner.storage.from('miyori-shared-photos').upload(image.path,bytes,{
    contentType:'image/jpeg',
  })).error,null);
  const receipt = randomUUID();
  const access = (await owner.auth.getSession()).data.session.access_token;
  const claims = JSON.parse(Buffer.from(access.split('.')[1],'base64url').toString());
  fixture(`update auth.sessions set created_at=now()-interval '1 hour' where id='${claims.session_id}'`);
  await assert.rejects(rpc(owner,'request_account_deletion',{receipt}),
    {code:'42501',message:'Verify a new email code first'});
  fixture(`update auth.sessions set created_at=now() where id='${claims.session_id}'`);
  const factor = await owner.auth.mfa.enroll({ factorType:'totp', issuer:'Miyori QA' });
  assert.equal(factor.error,null);
  assert.equal((await owner.auth.mfa.challengeAndVerify({
    factorId:factor.data.id, code:totp(factor.data.totp.secret),
  })).error,null);
  const firstFactor = createClient(endpoint.origin,key,{
    auth:{persistSession:false,autoRefreshToken:false},
    global:{headers:{Authorization:`Bearer ${access}`}},
  });
  await assert.rejects(rpc(firstFactor,'request_account_deletion',{receipt}),
    {code:'42501',message:'Second factor required'});
  await assert.rejects(rpc(anonymous,'request_account_deletion',{receipt}),{code:'42501'});
  assert.equal(await rpc(owner,'request_account_deletion',{receipt}),'queued');
  assert.equal(await rpc(owner,'request_account_deletion',{receipt}),'queued');
  assert.equal(await rpc(anonymous,'account_deletion_status',{receipt}),'queued');
  assert.equal(await rpc(anonymous,'account_deletion_status',{receipt:randomUUID()}),'unknown');
  assert.equal(await rpc(owner,'session_active'),false);
  assert.equal(await rpc(partner,'membership'),null);
  await assert.rejects(rpc(partner,'photo_list',{room}),{code:'42501'});
  assert.equal((await fetch(worker,{method:'POST'})).status,403);
  const runWorker = () => fetch(worker,{method:'POST',headers:{'x-miyori-cron':cronSecret}});
  assert.equal((await (await runWorker()).json()).status,'idle');
  fixture(`update miyori_cloud.account_deletions set requested_at=now()-interval '6 minutes',
    next_attempt_at=now() where account_id='${ownerId}'`);
  const run = await runWorker();
  assert.equal(run.status,200);
  assert.equal((await run.json()).status,'completed');
  assert.equal(await rpc(anonymous,'account_deletion_status',{receipt}),'completed');
  assert.equal(fixture(`select count(*) from auth.users where id='${ownerId}'`),'0');
  assert.equal(fixture(`select count(*) from miyori_cloud.members where couple_id='${room}'`),'0');
  assert.equal(fixture(`select count(*) from storage.objects where name='${image.path}'`),'0');
  assert.equal(fixture(`select count(*) from miyori_cloud.account_deletions where account_id='${ownerId}'`),'0');
  assert.equal((await (await runWorker()).json()).status,'idle');
  assert((await partner.auth.getUser()).data.user);
  console.log('Account deletion passed real OTP, MFA, revoked sessions, private receipt, Storage removal and Auth erasure.');
}

async function sharedPhotoScenario(owner, partner, outsider, room) {
  const photoEdge = new URL(input.MIYORI_TEST_PHOTO_EDGE_URL);
  assert(safe(photoEdge), 'Photo Edge verification requires an isolated local function');
  const { encode } = require('jpeg-js');
  const image = new Uint8Array(32 * 24 * 4).fill(210);
  const bytes = encode({ data: image, width: 32, height: 24 }, 78).data;
  const digest = (data) => createHash('sha256').update(data).digest('hex');
  const bucket = (sdk) => sdk.storage.from('miyori-shared-photos');
  const prepare = (sdk, hash, operation = randomUUID()) =>
    rpc(sdk, 'photo_prepare', { room, operation, digest: hash, description: 'A shared moment' });
  const verify = async (sdk, photo) => {
    const token = (await sdk.auth.getSession()).data.session.access_token;
    return fetch(photoEdge, {
      method: 'POST', headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
      body: JSON.stringify({ room, photo }),
    });
  };
  const upload = (sdk, path, data) => bucket(sdk).upload(path, data, { contentType: 'image/jpeg', upsert: false });
  const operation = randomUUID();
  const reserved = await prepare(owner, digest(bytes), operation);
  assert.equal(reserved.status, 'reserved');
  assert.deepEqual(await prepare(owner, digest(bytes), operation), reserved);
  assert.equal((await prepare(partner, digest(bytes))).status, 'busy');
  await assert.rejects(prepare(outsider, digest(bytes)), { code: '42501' });
  await assert.rejects(rpc(owner, 'photo_publish', {
    room, photo: reserved.id, actor: (await owner.auth.getUser()).data.user.id, verified_size: bytes.length,
  }), { code: '42501' });
  assert.equal((await verify(owner, reserved.id)).status, 409);
  assert.equal((await verify(partner, reserved.id)).status, 403);
  assert((await bucket(owner).createSignedUploadUrl(reserved.path)).error);
  assert((await upload(partner, reserved.path, bytes)).error);
  assert((await upload(owner, `${room}/${randomUUID()}.jpg`, bytes)).error);
  assert.equal((await rpc(owner, 'photo_list', { room })).used, 6000000);
  const stored = await upload(owner, reserved.path, bytes);
  assert.equal(stored.error, null);
  assert((await upload(owner, reserved.path, bytes)).error);
  assert((await bucket(owner).download(reserved.path)).error);
  assert((await bucket(partner).download(reserved.path)).error);
  assert.equal((await rpc(partner, 'photo_list', { room })).photos.length, 0);
  assert.equal((await verify(owner, reserved.id)).status, 200);
  assert.equal((await verify(owner, reserved.id)).status, 200);
  const gallery = await rpc(partner, 'photo_list', { room });
  assert.equal(gallery.used, bytes.length);
  assert.equal(gallery.photos[0].mine, false);
  const downloaded = await bucket(partner).download(reserved.path);
  assert.equal(downloaded.error, null);
  assert.deepEqual(Buffer.from(await downloaded.data.arrayBuffer()), bytes);
  if (input.MIYORI_TEST_DEVICE_SESSIONS === '1') {
    const extraSession = client();
    const email = (await partner.auth.getUser()).data.user.email;
    await otp(extraSession, email);
    assert.equal((await bucket(extraSession).download(reserved.path)).error,null);
    assert.equal((await partner.auth.signOut({scope:'others'})).error,null);
    assert((await bucket(extraSession).download(reserved.path)).error);
    assert.equal((await bucket(partner).download(reserved.path)).error,null);
  }
  assert((await bucket(partner).createSignedUrl(reserved.path, 60)).error);
  assert((await bucket(outsider).download(reserved.path)).error);
  assert.equal((await prepare(partner, digest(bytes))).id, reserved.id);
  assert.equal(await rpc(partner, 'photo_remove', { room, photo: reserved.id }), false);

  // Reservations serialize across both accounts; a 100 MB cap allows sixteen
  // full reservations beside this small verified photo, even with concurrent requests.
  const attempts = await Promise.all(Array.from({ length: 17 }, (_, index) =>
    prepare(index % 2 ? owner : partner, digest(Buffer.from(randomUUID())))
  ));
  assert.equal(attempts.filter((attempt) => attempt.status === 'reserved').length, 16);
  assert.equal(attempts.filter((attempt) => attempt.status === 'quota').length, 1);
  assert((await rpc(owner, 'photo_list', { room })).used <= 100000000);

  // The local SQL role is used only to advance the synthetic reservations and
  // cleanup clock. All object operations still go through the real Storage API.
  const db = input.MIYORI_TEST_PHOTO_DB_CONTAINER;
  if (db) {
    assert.match(db, /^supabase_db_miyori-v3-(?:photos|love)(?:-[a-z0-9-]+)?$/);
    assert.match(room, /^[0-9a-f-]{36}$/);
    const sql = (statement) => execFileSync('docker',
      ['exec', db, 'psql', '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', 'postgres', '-c', statement],
      { stdio: 'pipe' });
    const cleanup = () => fetch(photoEdge, {
      method: 'POST', headers: { 'x-miyori-cron': input.MIYORI_TEST_PHOTO_CRON_SECRET },
    });
    assert.equal((await fetch(photoEdge, { method: 'POST', headers: { 'x-miyori-cron': 'incorrect' } })).status, 403);
    sql(`update miyori_cloud.photos set expires_at = now() - interval '1 minute' where couple_id = '${room}' and status = 'reserved'`);
    assert.equal((await cleanup()).status, 200);
    sql(`update miyori_cloud.photos set purge_after = now() - interval '1 minute' where couple_id = '${room}' and status = 'removed'`);
    assert.equal((await cleanup()).status, 200);
    assert.equal((await rpc(owner, 'photo_list', { room })).used, bytes.length);

    const unsafe = Buffer.concat([bytes.subarray(0, 2), Buffer.from([255, 225, 0, 8, 69, 120, 105, 102, 0, 0]), bytes.subarray(2)]);
    const bad = await prepare(owner, digest(unsafe));
    assert.equal((await upload(owner, bad.path, unsafe)).error, null);
    assert.equal((await verify(owner, bad.id)).status, 422);
    assert((await bucket(partner).download(bad.path)).error);
    assert.equal(await rpc(owner, 'photo_remove', { room, photo: reserved.id }), true);
    assert((await bucket(partner).download(reserved.path)).error);
    sql(`update miyori_cloud.photos set purge_after = now() - interval '1 minute' where id = '${reserved.id}'`);
    assert.equal((await cleanup()).status, 200);
    assert.equal((await rpc(owner, 'photo_list', { room })).used, 6000000);
  }
  return reserved.path;
}

async function sealedCleanupScenario(owner, room) {
  const worker = new URL(input.MIYORI_TEST_SEALED_CLEANUP_EDGE_URL);
  const cronSecret = input.MIYORI_TEST_SEALED_CLEANUP_CRON_SECRET;
  const db = input.MIYORI_TEST_PHOTO_DB_CONTAINER;
  assert(safe(worker) && cronSecret?.length >= 32 && /^supabase_db_miyori-v3-[a-z0-9-]+$/.test(db),
    'Sealed cleanup QA needs a dedicated local Edge and PostgreSQL fixture');
  const fixture = (sql) => execFileSync('docker', [
    'exec', db, 'psql', '-U', 'postgres', '-d', 'postgres', '-At', '-v', 'ON_ERROR_STOP=1', '-c', sql,
  ], { encoding: 'utf8' }).trim();
  const run = () => fetch(worker, { method: 'POST', headers: { 'x-miyori-cron': cronSecret } });
  const record = randomUUID();
  const uploaded = randomUUID();
  const missing = randomUUID();
  const files = `'${uploaded}', '${missing}'`;
  const reserve = (file) => rpc(owner, 'sealed_file_prepare', { room, record, file, declared_size: 32 });
  const reservation = await reserve(uploaded);
  assert.equal(reservation.status, 'reserved');
  assert.equal(reservation.path, `${room}/${uploaded}.bin`);
  assert.equal((await reserve(missing)).status, 'reserved');
  assert.equal((await owner.storage.from('miyori-sealed-files').upload(reservation.path, new Uint8Array(32), {
    contentType: 'application/octet-stream',
  })).error, null);
  const objectCount = () => fixture(`select count(*) from storage.objects
    where bucket_id = 'miyori-sealed-files' and name = '${reservation.path}'`);
  const countWithStatus = (status) => fixture(`select count(*) from miyori_cloud.sealed_files
    where id in (${files}) and status = '${status}'`);

  assert.equal((await fetch(worker, { method: 'POST' })).status, 403);
  assert.equal(objectCount(), '1');
  fixture(`update miyori_cloud.sealed_files set expires_at = now() - interval '1 minute' where id in (${files})`);
  assert.equal((await run()).status, 200);
  assert.equal(countWithStatus('removed'), '2');
  assert.equal(objectCount(), '1');
  fixture(`update miyori_cloud.sealed_files set purge_after = now() - interval '1 minute' where id in (${files})`);
  const cleaned = await run();
  assert.equal(cleaned.status, 200);
  assert((await cleaned.json()).deleted >= 2);
  assert.equal(objectCount(), '0');
  assert.equal(countWithStatus('purged'), '2');
  console.log('Sealed file cleanup passed cron authorization, upload grace, Storage removal and acknowledgement.');
}

async function sharedQuestionScenario(owner, partner, outsider, room) {
  await rpc(owner, 'question_timezone', { room, zone: 'Asia/Ho_Chi_Minh' });
  const assignment = await rpc(owner, 'question_list', { room });
  assert.equal(assignment.timezone, 'Asia/Ho_Chi_Minh');
  const reply = { room, answer_day: assignment.today, operation: randomUUID(), response: 'A sealed answer until both reply' };
  const peerId = (await partner.auth.getUser()).data.user.id;
  const hint = broadcast(partner, peerId, 'questions');
  assert.equal(await hint.status, 'SUBSCRIBED');
  assert.equal((await rpc(owner, 'question_submit', reply)).status, 'submitted');
  const signaled = await Promise.race([hint.event, delay(10_000, null, { ref: false })]);
  assert(signaled && Object.keys(signaled).every((name) => name === 'id'),
    'The private question signal carries only optional Realtime transport metadata');
  assert.equal((await rpc(owner, 'question_submit', reply)).status, 'submitted');
  assert((await partner.schema('miyori_cloud').from('question_answers').select()).error);
  await assert.rejects(rpc(outsider, 'question_list', { room }), { code: '42501' });
  await assert.rejects(rpc(partner, 'question_submit', reply), { code: '23505' });
  const waiting = (await rpc(partner, 'question_list', { room })).days[0];
  assert.equal(waiting.partner_submitted, true);
  assert.equal(waiting.partner_answer, null);
  assert.equal(waiting.my_answer, null);
  const update = (await rpc(partner, 'inbox', { room })).find((event) => event.kind === 'question_answered');
  assert(update);
  assert(!JSON.stringify(update).includes(reply.response));
  assert.equal((await rpc(partner, 'question_submit', {
    ...reply, operation: randomUUID(), response: 'My reply',
  })).status, 'submitted');
  assert.equal((await rpc(partner, 'question_list', { room })).days[0].partner_answer, reply.response);
  assert.equal((await rpc(owner, 'question_list', { room })).days[0].partner_answer, 'My reply');
  // Catalog version 2 (the bilingual bank) works beside version 1 clients that omit catalog.
  assert.equal(assignment.catalog_version, 1);
  const bank = await rpc(owner, 'question_list', { room, catalog: 2 });
  assert.equal(bank.catalog_version, 2);
  assert(Number.isInteger(bank.prompt_id) && bank.prompt_id >= 0 && bank.prompt_id <= 1070);
  assert.equal(bank.days[0].catalog_version, 1, 'The first answer fixed the day to the catalog it used');
  assert.equal(bank.days[0].partner_answer, 'My reply');
  await assert.rejects(rpc(owner, 'question_list', { room, catalog: 7 }), { code: '22023' });
  await assert.rejects(rpc(outsider, 'question_list', { room, catalog: 2 }), { code: '42501' });
  assert.equal((await rpc(owner, 'question_submit', { ...reply, catalog: 2 })).status, 'submitted');
  await hint.stop();
}

async function boothScenario(host, guest, outsider, room) {
  const edge = new URL(input.MIYORI_TEST_PHOTO_EDGE_URL);
  assert(safe(edge));
  const {encode} = require('jpeg-js');
  const galleryBefore = (await rpc(host, 'photo_list', {room})).photos.length;
  const makePhoto = (color) => encode({data: new Uint8Array(64 * 72 * 4).fill(color),width:64,height:72},85).data;
  const bucket = (sdk) => sdk.storage.from('miyori-shared-photos');
  const config = {
    room,operation:randomUUID(),frames:2,template:2,version:1,shooting_mode:'Matching Pose',pose:'',
  };
  const guestId = (await guest.auth.getUser()).data.user.id;
  const invitation = broadcast(guest,guestId,'booth');
  assert.equal(await invitation.status,'SUBSCRIBED');
  const session = await rpc(host,'booth_create',config);
  assert.equal(await rpc(host,'booth_create',config),session);
  const message = await Promise.race([invitation.event,delay(10_000,null,{ref:false})]);
  assert(message && Object.keys(message).every((key) => key === 'id'));
  await invitation.stop();
  assert((await rpc(guest,'inbox',{room})).some((entry) => entry.kind === 'booth_invited' && entry.record_id === session));
  const view = (sdk) => rpc(sdk,'booth_view',{room,session});
  const act = async (sdk,action,extra = {}) => {
    const current = await view(sdk);
    return rpc(sdk,'booth_action',{room,session,version:1,expected:current.revision,action,...extra});
  };
  const reserve = (sdk,slot,bytes,expected,operation = randomUUID()) =>
    rpc(sdk,'booth_reserve',{room,session,operation,version:1,expected,slot,
      digest:createHash('sha256').update(bytes).digest('hex'),bytes:bytes.length});
  async function upload(sdk,slot,bytes) {
    const expected = (await view(sdk)).revision;
    const operation = randomUUID();
    const start = await reserve(sdk,slot,bytes,expected,operation);
    assert.equal(start.status,'reserved');
    assert.deepEqual(await reserve(sdk,slot,bytes,expected,operation),start);
    const stored = await bucket(sdk).upload(start.path,bytes,{contentType:'image/jpeg',upsert:false});
    assert.equal(stored.error,null);
    const token = (await sdk.auth.getSession()).data.session.access_token;
    const published = await fetch(edge,{method:'POST',headers:{
      authorization:`Bearer ${token}`,'content-type':'application/json',
    },body:JSON.stringify({room,photo:start.id})});
    assert.equal(published.status,200);
    assert.equal((await reserve(sdk,slot,bytes,expected,operation)).status,'ready');
    return start;
  }
  const sample = makePhoto(55);
  await assert.rejects(view(outsider),{code:'42501'});
  assert.equal((await reserve(host,0,sample,1)).status,'unavailable');
  assert.equal(await act(host,'join'),'unavailable');
  assert.equal(await act(guest,'join',{version:2}),'version');
  assert.equal(await act(guest,'join'),'applied');
  assert.equal((await reserve(guest,0,sample,2)).status,'unavailable');
  assert.equal(await act(host,'submit'),'frames');
  const hostFrame = await upload(host,0,sample);
  assert((await bucket(guest).download(hostFrame.path)).error);
  assert((await bucket(outsider).download(hostFrame.path)).error);
  assert((await bucket(host).createSignedUrl(hostFrame.path,60)).error);
  assert.deepEqual((await view(guest)).assets,[]);
  assert.equal((await rpc(host,'photo_list',{room})).photos.length,galleryBefore);
  assert.equal(await rpc(host,'photo_remove',{room,photo:hostFrame.id}),false);
  assert.equal(await act(host,'submit'),'applied');
  assert.equal((await bucket(guest).download(hostFrame.path)).error,null);
  await upload(guest,0,makePhoto(120));
  assert.equal(await act(guest,'submit'),'applied');
  assert.equal((await view(guest)).state,'review');
  assert.equal((await reserve(guest,-1,sample,(await view(guest)).revision)).status,'unavailable');
  const old = await upload(host,-1,makePhoto(180));
  assert.equal(await act(host,'approve',{candidate:old.id}),'applied');
  const beforeRetake = (await view(guest)).revision;
  await upload(guest,0,makePhoto(100));
  assert.equal(await act(guest,'approve',{candidate:old.id,expected:beforeRetake}),'conflict');
  assert.equal((await view(guest)).other_approved,false);
  assert((await bucket(guest).download(old.path)).error);
  assert.equal(await act(guest,'submit'),'applied');
  const finalBytes = makePhoto(220);
  const finalPrint = await upload(host,-1,finalBytes);
  const proofRevision = (await view(host)).revision;
  const approvals = await Promise.all([host,guest].map((sdk) =>
    act(sdk,'approve',{expected:proofRevision,candidate:finalPrint.id})));
  assert.deepEqual([...approvals].sort(),['applied','conflict']);
  const retrying = approvals[0] === 'conflict' ? host : guest;
  assert.equal(await act(retrying,'approve',{candidate:finalPrint.id}),'applied');
  for (const sdk of [host,guest]) {
    const complete = await view(sdk);
    assert.equal(complete.state,'completed');
    assert.equal(complete.print,finalPrint.id);
    assert.deepEqual(complete.assets.map((asset) => asset.id),[finalPrint.id]);
    const image = await bucket(sdk).download(finalPrint.path);
    assert.equal(image.error,null);
    assert.deepEqual(Buffer.from(await image.data.arrayBuffer()),finalBytes);
    assert((await bucket(sdk).download(hostFrame.path)).error);
  }
  const cancel = await rpc(host,'booth_create',{...config,operation:randomUUID()});
  assert.equal(await rpc(guest,'booth_action',{
    room,session:cancel,version:1,expected:1,action:'cancel',
  }),'applied');
  assert.equal((await rpc(host,'booth_view',{room,session:cancel})).state,'cancelled');
  return {session,path:finalPrint.path};
}

async function lovePingScenario(owner, partner, outsider, room) {
  const peerId = (await partner.auth.getUser()).data.user.id;
  const signal = broadcast(partner, peerId, 'love');
  assert.equal(await signal.status, 'SUBSCRIBED');
  const immediate = { room, operation: randomUUID(), preset: 'hug' };
  const sent = await rpc(owner, 'ping_send', immediate);
  assert.equal(sent.status, 'sent');
  assert.deepEqual(await rpc(owner, 'ping_send', immediate), sent);
  assert.deepEqual((await rpc(partner, 'ping_list', { room })).recent.map((item) => item.signal), ['hug']);
  await assert.rejects(rpc(outsider, 'ping_list', { room }), { code: '42501' });
  const hint = await Promise.race([signal.event, delay(10_000, null, { ref: false })]);
  assert(hint && Object.keys(hint).every((key) => key === 'id'));
  const inbox = await rpc(partner, 'inbox', { room });
  assert.equal(inbox.filter((item) => item.kind === 'love_ping' && item.record_id === sent.id).length, 1);
  assert.equal((await rpc(partner, 'ping_send', {
    room, operation: randomUUID(), preset: 'hug', reply: sent.id,
  })).status, 'sent');
  const scheduled = await rpc(owner, 'ping_send', {
    room, operation: randomUUID(), preset: 'night',
    delivery_time: new Date(Date.now() + 12_000).toISOString(), zone: 'Asia/Ho_Chi_Minh',
  });
  assert.equal(scheduled.status, 'scheduled');
  assert.equal((await rpc(owner, 'ping_list', { room })).scheduled[0].id, scheduled.id);
  assert.deepEqual((await rpc(partner, 'ping_list', { room })).scheduled, []);
  assert.equal(await rpc(partner, 'ping_cancel', { room, ping: scheduled.id }), false);
  if (input.MIYORI_TEST_REAL_CRON === '1') {
    const deadline = Date.now() + 81_000;
    let delivered = false;
    while (Date.now() < deadline && !delivered) {
      const page = await rpc(partner, 'ping_list', { room });
      delivered = page.recent.some((item) => item.id === scheduled.id && item.signal === 'night');
      if (!delivered) await delay(3_000);
    }
    assert(delivered, 'The local pg_cron worker did not release the scheduled ping');
    const notices = await rpc(partner, 'inbox', { room });
    assert.equal(notices.filter((event) => event.kind === 'love_ping' && event.record_id === scheduled.id).length, 1);
    console.log('Local pg_cron released a due Love Ping and generated a single inbox event.');
  } else {
    assert.equal(await rpc(owner, 'ping_cancel', { room, ping: scheduled.id }), true);
  }
  await signal.stop();
}

async function presenceScenario(owner, partner, outsider, room) {
  assert.deepEqual(await rpc(owner, 'presence_state', { room }), { mine: null });
  await rpc(owner, 'presence_set', { room, status: 'working' });
  assert.deepEqual(await rpc(owner, 'presence_state', { room }), { mine: 'working' });
  await rpc(partner, 'presence_set', { room, status: 'studying' });
  const ownerState = await rpc(owner, 'presence_state', { room, renew_lease: true });
  const partnerState = await rpc(partner, 'presence_state', { room, renew_lease: true });
  assert.equal(ownerState.partner, null);
  assert.equal(partnerState.partner, 'working');
  assert.equal(ownerState.topic, partnerState.topic);
  const socket = (sdk, topic) => {
    const channel = sdk.channel(topic, { config: { private: true, presence: { enabled: true } } });
    const joined = new Promise((resolve) => channel.subscribe(resolve, 8000));
    return { channel, joined: Promise.race([joined, delay(10_000, 'CLIENT_TIMEOUT', { ref: false })]) };
  };
  const a = socket(owner, ownerState.topic);
  const b = socket(partner, ownerState.topic);
  const denied = socket(outsider, ownerState.topic);
  assert.equal(await a.joined, 'SUBSCRIBED');
  assert.equal(await b.joined, 'SUBSCRIBED');
  assert.notEqual(await denied.joined, 'SUBSCRIBED');
  assert.equal(await a.channel.track({ lease: ownerState.lease }), 'ok');
  assert.equal(await b.channel.track({ lease: partnerState.lease }), 'ok');
  let received = [];
  for (let attempt = 0; attempt < 20; attempt++) {
    received = Object.values(a.channel.presenceState()).flat();
    if (received.some((record) => record.lease === partnerState.lease)) break;
    await delay(200);
  }
  assert(received.some((record) => record.lease === partnerState.lease));
  assert(!JSON.stringify(received).includes('studying'));
  await rpc(partner, 'presence_set', { room, status: null });
  assert.deepEqual(await rpc(owner, 'presence_state', { room }), { mine: 'working' });
  await partner.removeChannel(b.channel);
  const oldTopic = socket(partner, ownerState.topic);
  assert.notEqual(await oldTopic.joined, 'SUBSCRIBED');
  await rpc(partner, 'presence_set', { room, status: 'busy' });
  const newState = await rpc(owner, 'presence_state', { room });
  assert.notEqual(newState.topic, ownerState.topic);
  assert.equal(newState.partner, null);
  await owner.removeChannel(a.channel);
  await outsider.removeChannel(denied.channel);
  await partner.removeChannel(oldTopic.channel);
}

async function distanceScenario(owner, partner, outsider, room) {
  const ids = (await partner.auth.getUser()).data.user.id;
  const hint = broadcast(partner, ids, 'distance');
  assert.equal(await hint.status, 'SUBSCRIBED');
  const args = { room, latitude: 210, longitude: 1059, km: 15, zone: 'Asia/Ho_Chi_Minh' };
  await rpc(owner, 'distance_share', args);
  await assert.rejects(rpc(owner, 'distance_share', args), {code:'54000'});
  const signaled = await Promise.race([hint.event, delay(10_000, null, { ref: false })]);
  assert(signaled && Object.keys(signaled).every((name) => name === 'id'));
  assert.deepEqual(await rpc(partner, 'distance_state', { room }), {mine:null,partner:null});
  await assert.rejects(rpc(outsider, 'distance_state', { room }), {code:'42501'});
  await rpc(partner, 'distance_share', { ...args, latitude: 515, longitude: -1, zone: 'Europe/London' });
  const ownState = await rpc(owner, 'distance_state', { room });
  assert.equal(ownState.partner.lat_tenths,515);
  assert.equal(ownState.partner.lon_tenths,-1);
  assert.equal(ownState.partner.time_zone,'Europe/London');
  assert.equal(ownState.partner.accuracy_km,15);
  assert(ownState.partner.expires_in > 86_000 && ownState.partner.expires_in <= 86_400);
  await rpc(owner, 'distance_revoke', { room });
  assert.equal((await rpc(partner, 'distance_state', { room })).partner,null);
  await hint.stop();
}

async function checkinScenario(owner, partner, outsider, room) {
  const partnerId = (await partner.auth.getUser()).data.user.id;
  const hint = broadcast(partner, partnerId, 'checkins');
  assert.equal(await hint.status,'SUBSCRIBED');
  const initial = await rpc(owner, 'checkin_list', {room});
  assert.deepEqual(initial.days,[]);
  const args = {room, shared_day:initial.today, preset:'grateful'};
  await assert.rejects(rpc(owner, 'checkin_share', {...args,preset:'raw private text'}), {code:'23514'});
  await rpc(owner, 'checkin_share', args);
  const event = await Promise.race([hint.event, delay(10_000, null, {ref:false})]);
  assert(event && Object.keys(event).every((name) => name === 'id'));
  const record = (await rpc(partner, 'checkin_list', {room})).days[0].moods[0];
  assert.deepEqual(Object.keys(record).sort(),['mine','mood','shared_at']);
  assert.equal(record.mood,'grateful');
  assert.equal(record.mine,false);
  await assert.rejects(rpc(outsider, 'checkin_list', {room}), {code:'42501'});
  await rpc(partner, 'checkin_revoke', {room,shared_day:initial.today});
  assert.equal((await rpc(partner, 'checkin_list', {room})).days.length,1);
  await rpc(owner, 'checkin_revoke', {room,shared_day:initial.today});
  assert.deepEqual((await rpc(partner, 'checkin_list', {room})).days,[]);
  await hint.stop();
}

try {
  const [first, second, third] = [client(), client(), client()];
  const firstId = await otp(first);
  await otp(second);
  await otp(third);
  const privateSignal = broadcast(first, firstId);
  assert.equal(await privateSignal.status, 'SUBSCRIBED');
  const denied = broadcast(third, firstId);
  assert.notEqual(await denied.status, 'SUBSCRIBED');
  const room = (await rpc(first, 'create_couple')).id;
  const signaled = await Promise.race([privateSignal.event, delay(10_000, null, { ref: false })]);
  assert(signaled && Object.keys(signaled).every((name) => name === 'id'),
    'Private Realtime hint carries only optional transport metadata');

  const invite = await rpc(first, 'create_invite', { room });
  const results = await Promise.all([second, third].map((sdk) =>
    rpc(sdk, 'join_couple', { code: invite.code })
  ));
  assert.deepEqual(results.map((value) => value.status).sort(), ['invalid', 'paired']);
  const linked = results[0].status === 'paired' ? second : third;
  const outsider = linked === second ? third : second;
  const operation = {
    room, entity: randomUUID(), op: randomUUID(), base: 0, kind: 'event',
    values_json: { title: 'A plan for two', date: '2026-12-08', endDays: '0' },
    removed: false,
  };
  await assert.rejects(rpc(outsider, 'push_plan', operation), { code: '42501' });
  assert.equal((await rpc(linked, 'push_plan', operation)).status, 'applied');
  assert.equal((await rpc(linked, 'push_plan', operation)).status, 'duplicate');
  assert.equal((await rpc(first, 'pull_plans', { room, after_cursor: 0 })).records.length, 1);
  const items = await rpc(first, 'inbox', { room });
  assert.deepEqual(new Set(items.map((item) => item.kind)), new Set(['partner_joined', 'plan_added']));
  await assert.rejects(rpc(outsider, 'inbox', { room }), { code: '42501' });
  assert.equal(await rpc(linked, 'mark_notification_read', {
    room, notification: items[0].id,
  }), false);
  assert.equal(await rpc(first, 'mark_notification_read', {
    room, notification: items[0].id,
  }), true);
  const photoPath = input.MIYORI_TEST_PHOTO_EDGE_URL
    ? await sharedPhotoScenario(first, linked, outsider, room)
    : null;
  const booth = input.MIYORI_TEST_BOOTH === '1'
    ? await boothScenario(first, linked, outsider, room)
    : null;
  if (input.MIYORI_TEST_COUNTER === '1') {
    const args = {
      room, entity: room, op: randomUUID(), base: 0, kind: 'counter',
      values_json: {title:'Relationship start date',date:'2020-02-29'}, removed:false,
    };
    await assert.rejects(rpc(outsider, 'push_plan', args), {code:'42501'});
    assert.equal((await rpc(first, 'push_plan', args)).status,'applied');
    assert.equal((await rpc(first, 'push_plan', args)).status,'duplicate');
    const change = {
      ...args, op:randomUUID(), values_json:{...args.values_json,date:'2020-03-01'},
    };
    const stale = await rpc(linked, 'push_plan', change);
    assert.equal(stale.status,'conflict');
    assert.equal(stale.record.payload.date,'2020-02-29');
    assert.equal((await rpc(linked, 'push_plan', {...change,base:1})).status,'applied');
    const records = (await rpc(first, 'pull_plans', {room,after_cursor:0})).records;
    assert.equal(records.find((record) => record.kind === 'counter').payload.date,'2020-03-01');
    console.log('Shared counter passed partner permissions, duplicate writes, concurrent edits and civil-date synchronization.');
  }
  if (input.MIYORI_TEST_TOGETHER === '1') {
    const task = {id:randomUUID(),text:'Pack a sweater',done:false};
    const tracks = [
      {id:randomUUID(),title:'Slow sunrise',artist:'June',notes:'From the trip',link:'https://example.com/music'},
      {id:randomUUID(),title:'Night drive',artist:'Ari',notes:'',link:''},
    ];
    for (const [kind, payload, update] of [
      ['wishlist',
        {title:'Gift idea',link:'https://example.com/gift',status:'Idea',priority:'High'},
        {status:'Bought'}],
      ['notes', {title:'Travel checklist',tasks:[task]}, {tasks:[{...task,done:true}]}],
      ['playlist', {title:'Our songs',tracks}, {tracks:[...tracks].reverse()}],
      ['expense', {title:'Coffee',amount:'50000',currency:'VND',category:'Food and drinks',
        payer:'Ari',body:'After our walk',date:'2026-12-08'}, {amount:'65000'}],
      ['first_moment', {title:'The park at dusk',body:'Our first meeting',date:'2026-12-08',firstType:'meeting'}, {body:'Under the old oak tree'}],
      ['passport', {title:'Old station',city:'Đà Lạt',country:'Việt Nam',body:'After the rain',
        date:'2026-12-08',stamp:'Mountain stamp'}, {stamp:'Sunrise stamp'}],
    ]) {
      const args = {room,entity:randomUUID(),op:randomUUID(),base:0,kind,values_json:payload,removed:false};
      await assert.rejects(rpc(outsider, 'push_plan', args), {code:'42501'});
      assert.equal((await rpc(first, 'push_plan', args)).status,'applied');
      const changed = {...args,op:randomUUID(),base:1,values_json:{...payload,...update}};
      assert.equal((await rpc(linked, 'push_plan', changed)).status,'applied');
      const saved = (await rpc(first, 'pull_plans', {room,after_cursor:0})).records.find((record) => record.id === args.entity);
      assert.deepEqual(saved.payload,changed.values_json);
    }
    const coupon = {title:'Slow coffee',body:'Pick a morning',expiry:'',status:'available'};
    const couponArgs = {room,entity:randomUUID(),kind:'coupon',removed:false};
    const issue = {...couponArgs,op:randomUUID(),base:0,values_json:coupon};
    await assert.rejects(rpc(outsider,'push_plan',issue),{code:'42501'});
    assert.equal((await rpc(first,'push_plan',issue)).status,'applied');
    const request = {...couponArgs,op:randomUUID(),base:1,values_json:{...coupon,status:'requested'}};
    await assert.rejects(rpc(first,'push_plan',request),{code:'42501'});
    assert.equal((await rpc(linked,'push_plan',request)).status,'applied');
    const redeem = {...couponArgs,op:randomUUID(),base:2,values_json:{...coupon,status:'redeemed'}};
    await assert.rejects(rpc(linked,'push_plan',redeem),{code:'42501'});
    const concurrent = await Promise.all([
      rpc(first,'push_plan',redeem),
      rpc(first,'push_plan',{...redeem,op:randomUUID()}),
    ]);
    assert.deepEqual(concurrent.map(x=>x.status).sort(),['applied','conflict']);
    const final = (await rpc(linked,'pull_plans',{room,after_cursor:0})).records.find(row=>row.id===couponArgs.entity);
    assert.equal(final.payload.status,'redeemed');
    const care = {title:'About me',food:'Coffee and toast',receiving:'A morning note'};
    const careArgs = {room,entity:randomUUID(),kind:'partner_care',removed:false};
    await assert.rejects(rpc(first,'push_plan',{...careArgs,op:randomUUID(),base:0,
      values_json:{...care,boundaries:'Only offline'}}),{code:'22023'});
    assert.equal((await rpc(first,'push_plan',{...careArgs,op:randomUUID(),base:0,values_json:care})).status,'applied');
    await assert.rejects(rpc(linked,'push_plan',{...careArgs,op:randomUUID(),base:1,
      values_json:{title:'About me',food:'Changed'}}),{code:'42501'});
    const updated = {title:'About me',food:'Coffee and toast'};
    assert.equal((await rpc(first,'push_plan',{...careArgs,op:randomUUID(),base:1,values_json:updated})).status,'applied');
    const publishedCare=(await rpc(linked,'pull_plans',{room,after_cursor:0})).records.find(row=>row.id===careArgs.entity);
    assert.deepEqual(publishedCare.payload,updated);
    console.log('Partner profile rejected private fields and partner edits, and synchronized a reduced shared selection.');
    const gift = {title:'Virtual gift',artwork:'Pressed flower card',body:'Cảm ơn em'};
    const giftArgs = {room,entity:randomUUID(),kind:'virtual_gift',removed:false,values_json:gift};
    await assert.rejects(rpc(first,'push_plan',{...giftArgs,op:randomUUID(),base:0,
      values_json:{...gift,artwork:'Unknown template'}}),{code:'22023'});
    assert.equal((await rpc(first,'push_plan',{...giftArgs,op:randomUUID(),base:0})).status,'applied');
    const receivedGift=(await rpc(linked,'pull_plans',{room,after_cursor:0})).records.find(row=>row.id===giftArgs.entity);
    assert.deepEqual(receivedGift.payload,gift);
    await assert.rejects(rpc(linked,'push_plan',{...giftArgs,op:randomUUID(),base:1,removed:true}),{code:'42501'});
    assert.equal((await rpc(first,'push_plan',{...giftArgs,op:randomUUID(),base:1,removed:true})).status,'applied');
    console.log('Virtual gift was delivered to the paired account. The recipient could not remove it.');
    console.log('Firsts and shared records passed authenticated edits. Coupon passed issuer/recipient permissions, outsider denial and simultaneous redemption.');
  }
  if (input.MIYORI_TEST_SHARED_QUESTIONS === '1') {
    await sharedQuestionScenario(first, linked, outsider, room);
  }
  if (input.MIYORI_TEST_LIVE_LOVE === '1') {
    await lovePingScenario(first, linked, outsider, room);
  }
  if (input.MIYORI_TEST_PRESENCE === '1') {
    await presenceScenario(first, linked, outsider, room);
  }
  if (input.MIYORI_TEST_DISTANCE === '1') {
    await distanceScenario(first, linked, outsider, room);
  }
  if (input.MIYORI_TEST_CHECKINS === '1') {
    await checkinScenario(first, linked, outsider, room);
  }
  if (input.MIYORI_TEST_DATE_IDEAS === '1') {
    // Migration 0024: custom date ideas and the shared Date Jar.
    const idea = {title:'Bánh xèo night',body:'Pour, flip, share.',category:'Food',
      budget:'Small budget',cost:'120.000 ₫',duration:'One to two hours'};
    const ideaArgs = {room,entity:randomUUID(),kind:'date_idea',removed:false,values_json:idea};
    await assert.rejects(rpc(first,'push_plan',{...ideaArgs,op:randomUUID(),base:0,
      values_json:{...idea,category:'Secret'}}),{code:'22023'});
    assert.equal((await rpc(first,'push_plan',{...ideaArgs,op:randomUUID(),base:0})).status,'applied');
    const edited = {...idea,duration:'Half a day'};
    assert.equal((await rpc(linked,'push_plan',{...ideaArgs,op:randomUUID(),base:1,values_json:edited})).status,'applied');
    await assert.rejects(rpc(outsider,'push_plan',{...ideaArgs,op:randomUUID(),base:2}),{code:'42501'});
    const pickArgs = {room,entity:randomUUID(),kind:'date_jar',removed:false,
      values_json:{title:idea.title,idea:ideaArgs.entity}};
    assert.equal((await rpc(linked,'push_plan',{...pickArgs,op:randomUUID(),base:0})).status,'applied');
    const shared = (await rpc(first,'pull_plans',{room,after_cursor:0})).records;
    assert.deepEqual(shared.find(row=>row.id===ideaArgs.entity).payload,edited);
    assert.equal(shared.find(row=>row.id===pickArgs.entity).payload.idea,ideaArgs.entity);
    assert.equal((await rpc(first,'push_plan',{...pickArgs,op:randomUUID(),base:1,removed:true})).status,'applied');
    assert(!JSON.stringify(await rpc(linked,'inbox',{room})).includes('Bánh xèo'));
    // Migration 0025: Love Ping presets 2 and the bounded custom note.
    const message = 'On my way with bánh mì';
    const sent = await rpc(first,'ping_send',{room,operation:randomUUID(),preset:'coming',message});
    assert.equal(sent.status,'sent');
    await assert.rejects(rpc(first,'ping_send',{room,operation:randomUUID(),preset:'proud',
      message:'x'.repeat(81)}),{code:'22023'});
    await assert.rejects(rpc(first,'ping_send',{room,operation:randomUUID(),preset:'proud',
      message:'tab\there'}),{code:'22023'});
    const received = (await rpc(linked,'ping_list',{room,presets:2})).recent.find(row=>row.id===sent.id);
    assert.equal((await rpc(linked,'ping_list',{room})).recent.find(row=>row.id===sent.id).signal,'thinking');
    assert.deepEqual([received.signal,received.note,received.mine],['coming',message,false]);
    assert.equal((await rpc(linked,'ping_send',{room,operation:randomUUID(),preset:'call',reply:sent.id})).status,'sent');
    assert(!JSON.stringify(await rpc(linked,'inbox',{room})).includes(message));
    await assert.rejects(rpc(outsider,'ping_list',{room}),{code:'42501'});
    console.log('Date ideas and the shared Date Jar synchronized between partners. Love Ping notes reached only the paired partner.');
  }
  // Feature suites live in tool/v3_supabase/*.mjs. Each exports `flag` (the
  // environment variable that enables it) and `default async function (t)`.
  const suites = (await readdir(new URL('./v3_supabase/', import.meta.url)).catch(() => []))
    .filter((name) => name.endsWith('.mjs')).sort();
  for (const name of suites) {
    const suite = await import(new URL(`./v3_supabase/${name}`, import.meta.url));
    if (input[suite.flag] !== '1') continue;
    await suite.default({ assert, rpc, client, otp, broadcast, delay, randomUUID,
      first, linked, outsider, room, endpoint, key });
    console.log(`${name}: passed.`);
  }
  if (input.MIYORI_TEST_SEALED_CLEANUP_EDGE_URL) await sealedCleanupScenario(first, room);
  await rpc(first, 'leave_couple', { room });
  await assert.rejects(rpc(linked, 'pull_plans', { room, after_cursor: 0 }), { code: '42501' });
  await assert.rejects(rpc(linked, 'inbox', { room }), { code: '42501' });
  assert.equal(await rpc(linked, 'membership'), null);
  if (photoPath) {
    await assert.rejects(rpc(linked, 'photo_list', { room }), { code: '42501' });
    assert((await linked.storage.from('miyori-shared-photos').download(photoPath)).error);
    console.log('Private Storage passed reservation, verification, permission, concurrency and lifecycle checks.');
  }
  if (booth) {
    await assert.rejects(rpc(linked,'booth_view',{room,session:booth.session}),{code:'42501'});
    assert((await linked.storage.from('miyori-shared-photos').download(booth.path)).error);
    console.log('Remote Photobooth passed invitation, private frame exchange, retake, invalidated approval, canonical print and unpair tests.');
  }
  if (input.MIYORI_TEST_SHARED_QUESTIONS === '1') {
    await assert.rejects(rpc(linked, 'question_list', { room }), { code: '42501' });
    console.log('Shared questions passed time-zone selection, immutable submission, two-answer reveal, inbox redaction and unpair checks.');
  }
  if (input.MIYORI_TEST_LIVE_LOVE === '1') {
    await assert.rejects(rpc(linked, 'ping_list', { room }), { code: '42501' });
    console.log('Live Love passed delivery, idempotency, reply, private hints and unpair checks.');
  }
  if (input.MIYORI_TEST_PRESENCE === '1') {
    await assert.rejects(rpc(linked, 'presence_state', { room }), { code: '42501' });
    console.log('Private Realtime Presence passed mutual opt-in, partner state, outsider denial, topic rotation and unpair checks.');
  }
  if (input.MIYORI_TEST_DISTANCE === '1') {
    await assert.rejects(rpc(linked, 'distance_state', { room }), { code: '42501' });
    console.log('Shared distance passed coarse precision, rate limit, mutual consent, private hints, revoke and unpair checks.');
  }
  if (input.MIYORI_TEST_CHECKINS === '1') {
    await assert.rejects(rpc(linked, 'checkin_list', {room}), {code:'42501'});
    console.log('Shared check-ins passed preset allow-list, redacted Realtime, partner display and owner-only revocation.');
  }

  const beforeMfa = (await first.auth.getSession()).data.session.access_token;
  const enrolled = await first.auth.mfa.enroll({ factorType: 'totp', issuer: 'Miyori QA' });
  assert.equal(enrolled.error, null);
  const factorId = enrolled.data.id;
  const verified = await first.auth.mfa.challengeAndVerify({ factorId, code: totp(enrolled.data.totp.secret) });
  assert.equal(verified.error, null);
  const oldSession = createClient(endpoint.origin, key, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${beforeMfa}` } },
  });
  assert.equal(await rpc(oldSession, 'session_needs_factor'), true);
  await assert.rejects(rpc(oldSession, 'create_couple'), { code: '42501', message: 'Second factor required' });
  const stepUpRoom = (await rpc(first, 'create_couple')).id;
  await rpc(first, 'leave_couple', { room: stepUpRoom });
  assert.equal((await first.auth.mfa.unenroll({ factorId })).error, null);
  assert.equal(await rpc(first, 'session_needs_factor'), false);
  if (input.MIYORI_TEST_DEVICE_SESSIONS === '1') {
    const remote = client();
    const { data: { user } } = await first.auth.getUser();
    await otp(remote, user.email);
    const devices = await rpc(first, 'device_sessions');
    assert(devices.length >= 2);
    assert.equal(devices.filter((device) => device.current_device).length, 1);
    assert.deepEqual(Object.keys(devices[0]).sort(),
      ['created_at','current_device','device','last_active_at']);
    assert.equal((await first.auth.signOut({scope:'others'})).error,null);
    assert.equal((await rpc(first, 'device_sessions')).length,1);
    assert.equal(await rpc(remote, 'session_active'),false);
    await assert.rejects(rpc(remote, 'membership'), {code:'42501', message:'Cloud sign-in has ended'});
    const denied = broadcast(remote, firstId);
    assert.notEqual(await denied.status,'SUBSCRIBED');
    await denied.stop();
    console.log('GoTrue signed out another device, and Miyori denied its existing token for RPC and new Realtime subscriptions.');
  }
  if (input.MIYORI_TEST_DELETION_EDGE_URL) await accountDeletionScenario();
  console.log('Local Supabase passed: email OTP, TOTP MFA and AAL1 denial, private Realtime, concurrent pairing, record replay, inbox ownership and unpair.');
} finally {
  await Promise.allSettled(clients.map(async (sdk) => {
    await sdk.removeAllChannels();
    sdk.realtime.disconnect();
    await sdk.auth.signOut();
  }));
}
