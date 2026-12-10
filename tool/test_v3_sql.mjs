import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';

const source = process.env.MIYORI_SQL_NODE_ROOT;
const require = source ? createRequire(resolve(source, 'package.json')) : createRequire(import.meta.url);
const { PGlite } = require('@electric-sql/pglite');
const { pgcrypto } = require('@electric-sql/pglite/contrib/pgcrypto');
const sql = new PGlite({ extensions: { pgcrypto } });

const a = '20000000-0000-4000-8000-000000000001';
const b = '20000000-0000-4000-8000-000000000002';
const outsider = '20000000-0000-4000-8000-000000000003';
const key = (n) => `10000000-0000-4000-8000-${String(n).padStart(12, '0')}`;

await sql.exec(`
  create role anon;
  create role authenticated;
  create role service_role;
  create schema auth;
  create table auth.users(id uuid primary key);
  create function auth.uid() returns uuid language sql stable as
    'select nullif(current_setting(''request.jwt.claim.sub'', true), '''')::uuid';
  create function auth.jwt() returns jsonb language sql stable as
    'select jsonb_build_object(''session_id'',nullif(current_setting(''request.jwt.claim.sub'', true),''''),''aal'',current_setting(''request.jwt.claim.aal'', true),''amr'',coalesce(nullif(current_setting(''request.jwt.claim.amr'', true),'''')::jsonb,''[]''::jsonb))';
  create table auth.sessions(
    id uuid primary key, user_id uuid references auth.users, not_after timestamptz,
    created_at timestamptz default now(), updated_at timestamptz default now(), user_agent text
  );
  create table auth.mfa_factors(user_id uuid references auth.users on delete cascade, status text);
  grant usage on schema auth to anon, authenticated;
  insert into auth.users values ('${a}'), ('${b}'), ('${outsider}');
  insert into auth.sessions(id,user_id) select id,id from auth.users;
  create schema realtime;
  create table realtime.messages (payload jsonb, event text, topic text, extension text, private boolean);
  create function realtime.topic() returns text language sql stable as
    'select current_setting(''realtime.topic'', true)';
  create function realtime.send(payload jsonb, event text, topic text, private boolean)
    returns void language sql as
    'insert into realtime.messages values ($1, $2, $3, ''broadcast'', $4)';
  grant usage on schema realtime to anon, authenticated;
  grant select, insert on realtime.messages to authenticated;
  create schema storage;
  create table storage.buckets(
    id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]
  );
  create table storage.objects(bucket_id text, name text, metadata jsonb, owner_id text);
  alter table storage.objects enable row level security;
  create function storage.allow_any_operation(text[]) returns boolean
    language sql stable as 'select true';
  grant usage on schema storage to authenticated;
  grant select, insert on storage.objects to authenticated;
`);
await sql.exec(await readFile(new URL('../supabase/migrations/202612080001_miyori_v3_cloud.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080002_miyori_v3_realtime.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080003_miyori_v3_notifications.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080004_miyori_v3_mfa.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080005_miyori_v3_photos.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080006_miyori_v3_questions.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080007_miyori_v3_love_pings.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080008_miyori_v3_presence.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080009_miyori_v3_distance.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080010_miyori_v3_counter.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080011_miyori_v3_sessions.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080012_miyori_v3_checkins.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080013_miyori_v3_wishlist.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080014_miyori_v3_notes.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080015_miyori_v3_booth.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080016_miyori_v3_account_deletion.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080017_miyori_v3_playlist.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080018_miyori_v3_expenses.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080019_miyori_v3_firsts.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612080020_miyori_v3_coupons.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612090021_miyori_v3_care_passport.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612090022_miyori_v3_virtual_gifts.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612100023_miyori_v3_question_catalog.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612100024_miyori_v3_date_ideas.sql', import.meta.url), 'utf8'));
await sql.exec(await readFile(new URL('../supabase/migrations/202612100025_miyori_v3_ping_text.sql', import.meta.url), 'utf8'));

async function identity(user) {
  await sql.exec('reset role');
  await sql.query("select set_config('request.jwt.claim.sub', $1, false)", [user ?? '']);
  await sql.exec(user == null ? 'set role anon' : 'set role authenticated');
}

async function rpc(name, args = [], cast = []) {
  const parameters = args.map((_, i) => `$${i + 1}${cast[i] ? `::${cast[i]}` : ''}`).join(', ');
  return (await sql.query(`select public.miyori_v3_${name}(${parameters}) as value`, args)).rows[0].value;
}

const push = (room, record, op, base, kind, payload, deleted = false) => rpc('push_plan',
  [room, key(record), key(op), base, kind, JSON.stringify(payload), deleted],
  ['uuid', 'uuid', 'uuid', 'int', 'text', 'jsonb', 'bool']);

try {
  await identity(null);
  await assert.rejects(rpc('create_couple'), { code: '42501' });

  await identity(a);
  const device = (await rpc('device_sessions'))[0];
  assert.equal(device.current_device, true);
  assert.deepEqual(Object.keys(device).sort(), ['created_at','current_device','device','last_active_at']);
  const room = (await rpc('create_couple')).id;
  assert.equal((await rpc('create_couple')).id, room);
  await assert.rejects(rpc('claim_push'), { code: '42501' });
  await rpc('set_push', [true], ['bool']);
  await rpc('register_push', ['a-valid-test-token-for-user-a', 'vi']);
  await assert.rejects(sql.query('select * from miyori_cloud.records'), { code: '42501' });
  const invite = await rpc('create_invite', [room]);
  assert.match(invite.code, /^[a-f0-9]{32}$/);
  assert.equal((await rpc('join_couple', [invite.code])).status, 'already_member');

  await identity(outsider);
  await assert.rejects(rpc('pull_plans', [room, 0, 1]), { code: '42501' });
  await assert.rejects(rpc('create_invite', [room]), { code: '42501' });
  for (let index = 0; index < 11; index++) {
    assert.equal((await rpc('join_couple', ['bad'])).status, 'invalid');
  }
  assert.equal((await rpc('join_couple', [invite.code])).status, 'rate_limited');

  await identity(b);
  assert.equal((await rpc('join_couple', [invite.code])).status, 'paired');
  assert.equal((await rpc('membership')).slot, 2);
  const plan = { title: 'A day together', date: '2026-12-09', repeat: 'None', endDays: '1',
    exceptions: { '2026-12-09': { title: 'Dinner', endDays: '0' } } };
  await assert.rejects(push(room, 1, 2, 0, 'journal', plan), { code: '22023' });
  await assert.rejects(push(room, 1, 3, 0, 'event', { ...plan, media: ['private.webp'] }), { code: '22023' });
  await assert.rejects(push(room, 1, 3, 0, 'event', { ...plan, date: '2026-02-31' }), { code: '22023' });
  await assert.rejects(push(room, 1, 3, 0, 'event', {
    ...plan, exceptions: { '2026-12-09': { media: ['private.webp'] } },
  }), { code: '22023' });
  assert.equal((await push(room, 1, 4, 0, 'event', plan)).status, 'applied');
  assert.equal((await push(room, 1, 4, 0, 'event', plan)).status, 'duplicate');
  await assert.rejects(rpc('register_push', ['a-valid-test-token-for-user-a', 'en']), { code: '23505' });
  await assert.rejects(push(room, 1, 4, 0, 'event', { ...plan, title: 'Changed' }), { code: '23505' });

  await identity(a);
  assert.equal((await rpc('membership')).paired, true);
  const inbox = await rpc('inbox', [room]);
  assert.equal(inbox.length, 2);
  assert.deepEqual(new Set(inbox.map((item) => item.kind)), new Set(['partner_joined', 'plan_added']));
  assert.equal(await rpc('mark_notification_read', [room, inbox[0].id]), true);
  assert.ok((await rpc('inbox', [room]))[0].read_at);
  await sql.query("select set_config('realtime.topic', $1, false)", [`miyori-v3:${b}`]);
  assert.equal((await sql.query('select * from realtime.messages')).rows.length, 0);
  await sql.query("select set_config('realtime.topic', $1, false)", [`miyori-v3:${a}`]);
  const hints = (await sql.query('select * from realtime.messages')).rows;
  assert.equal(hints.length, 4);
  for (const hint of hints) {
    assert.deepEqual(hint.payload, {});
    assert.ok(['inbox', 'changed'].includes(hint.event));
    assert.equal(hint.private, true);
  }
  await assert.rejects(sql.query("insert into realtime.messages(topic) values ('other')"), { code: '42501' });
  assert.equal((await push(room, 1, 5, 0, 'event', plan)).status, 'conflict');
  assert.equal((await push(room, 2, 6, 0, 'goal', { title: 'Bake a cake', date: '' })).status, 'applied');
  const first = await rpc('pull_plans', [room, 0, 1]);
  assert.equal(first.hasMore, true);
  assert.equal(first.records[0].account_id, b);
  const second = await rpc('pull_plans', [room, first.cursor, 1]);
  assert.equal(second.hasMore, false);
  assert.equal(second.records[0].kind, 'goal');
  const deleted = await push(room, 1, 7, 1, 'event', plan, true);
  assert.equal(deleted.record.deleted, true);
  assert.equal((await push(room, 1, 8, 2, 'event', plan)).status, 'conflict');
  assert.equal((await rpc('pull_plans', [room, second.cursor, 50])).records[0].deleted, true);

  await sql.exec('set role service_role');
  const jobs = await rpc('claim_push');
  assert.equal(jobs.length, 2);
  assert.deepEqual(await rpc('claim_push'), []);
  const ids = ({ notification_id, device_id, lease_id }) => [notification_id, device_id, lease_id];
  assert.equal(await rpc('authorize_push', ids(jobs[0])), true);
  assert.equal(await rpc('finish_push', [...ids(jobs[0]), 'provider_accepted']), true);
  assert.equal(await rpc('finish_push', [...ids(jobs[0]), 'provider_accepted']), false);
  await identity(b);
  assert.equal(await rpc('mark_notification_read', [room, inbox[0].id]), false);
  await identity(a);
  await rpc('leave_couple', [room]);
  await assert.rejects(rpc('pull_plans', [room, 0, 10]), { code: '42501' });
  await assert.rejects(rpc('inbox', [room]), { code: '42501' });
  await sql.exec('set role service_role');
  assert.equal(await rpc('authorize_push', ids(jobs[1])), false);
  assert.equal(await rpc('finish_push', [...ids(jobs[1]), 'cancelled']), true);
  await identity(b);
  assert.equal(await rpc('membership'), null);
  await assert.rejects(push(room, 3, 9, 0, 'event', plan), { code: '42501' });
  const next = await rpc('create_couple');
  assert.notEqual(next.id, room);
  assert.deepEqual((await rpc('pull_plans', [next.id, 0, 10])).records, []);
  await sql.exec('reset role');
  await sql.query("insert into auth.mfa_factors values ($1,'verified')", [b]);
  await identity(b);
  assert.equal(await rpc('session_needs_factor'), true);
  await assert.rejects(rpc('pull_plans', [next.id, 0, 10]), { code: '42501', message: 'Second factor required' });
  await sql.query("select set_config('request.jwt.claim.aal','aal2',false)");
  assert.equal(await rpc('session_needs_factor'), false);
  assert.deepEqual((await rpc('pull_plans', [next.id, 0, 10])).records, []);
  await assert.rejects(rpc('question_list', [next.id]), { code: '42501' });
  const counter = (op,base,date,{entity = next.id, extra = {}, removed = false} = {}) =>
    rpc('push_plan',[next.id,entity,key(op),base,'counter',
      {title:'Relationship start date',date,...extra},removed]);
  await assert.rejects(counter(70,0,'2020-02-29'), {code:'42501'});
  const secondInvite = await rpc('create_invite', [next.id]);
  await identity(a);
  assert.equal((await rpc('join_couple', [secondInvite.code])).status, 'paired');
  await assert.rejects(counter(70,0,'2021-02-29'), {code:'22023'});
  await assert.rejects(counter(70,0,'2200-01-01'), {code:'22023'});
  await assert.rejects(counter(70,0,'2020-02-29',{extra:{body:'private'}}), {code:'22023'});
  await assert.rejects(counter(70,0,'2020-02-29',{entity:key(71)}), {code:'23514'});
  assert.equal((await counter(70,0,'2020-02-29')).status,'applied');
  assert.equal((await counter(70,0,'2020-02-29')).status,'duplicate');
  await identity(b);
  const staleCounter = await counter(72,0,'2020-03-01');
  assert.equal(staleCounter.status,'conflict');
  assert.equal(staleCounter.record.payload.date,'2020-02-29');
  await assert.rejects(counter(73,1,'2020-03-01',{removed:true}), {code:'23514'});
  assert.equal((await counter(73,1,'2020-03-01')).status,'applied');
  await identity(outsider);
  await assert.rejects(counter(74,2,'2020-03-02'), {code:'42501'});
  await identity(a);
  assert.equal((await rpc('pull_plans',[next.id,0,10])).records[0].payload.date,'2020-03-01');
  const gift = {title:'Book of photographs',link:'https://example.com/gifts',budget:'20 USD',priority:'Normal',status:'Idea'};
  await assert.rejects(rpc('push_plan',[next.id,key(80),key(81),0,'wishlist',{...gift,media:['private.jpg']},false]),{code:'22023'});
  await assert.rejects(rpc('push_plan',[next.id,key(80),key(81),0,'wishlist',{...gift,link:'https://account@example.com/gift'},false]),{code:'22023'});
  assert.equal((await rpc('push_plan',[next.id,key(80),key(81),0,'wishlist',gift,false])).status,'applied');
  await identity(b);
  assert.equal((await rpc('push_plan',[next.id,key(80),key(82),1,'wishlist',{...gift,status:'Bought'},false])).status,'applied');
  await identity(a);
  const sharedGift = (await rpc('pull_plans',[next.id,0,10])).records.find((record) => record.kind === 'wishlist');
  assert.equal(sharedGift.payload.status,'Bought');
  const task = {id:key(86), text:'Book the train',done:false};
  const note = {title:'Pack for the weekend',body:'Leave at 8',tasks:[task]};
  const noteWrite = (op,base,payload) =>
    rpc('push_plan',[next.id,key(83),key(op),base,'notes',payload,false]);
  await assert.rejects(noteWrite(84,0,{...note,tasks:[task,task]}),{code:'22023'});
  await assert.rejects(noteWrite(84,0,{...note,tasks:[{...task,done:'yes'}]}),{code:'22023'});
  assert.equal((await noteWrite(84,0,note)).status,'applied');
  await identity(b);
  assert.equal((await noteWrite(85,1,{...note,tasks:[{...task,done:true}]})).status,'applied');
  await identity(a);
  const sharedNotes = (await rpc('pull_plans',[next.id,0,10])).records.find((record) => record.kind === 'notes');
  assert.deepEqual(sharedNotes.payload.tasks,[{...task,done:true}]);
  const firstTrack = {id:key(150),title:'Night drive',artist:'Ari',notes:'On our first trip',link:'https://example.com/song'};
  const secondTrack = {id:key(151),title:'Slow sunrise',artist:'June',notes:'',link:''};
  const playlist = {title:'Our songs',tracks:[firstTrack,secondTrack]};
  const playlistWrite = (op,base,payload) => rpc('push_plan',[next.id,key(152),key(op),base,'playlist',payload,false]);
  await assert.rejects(playlistWrite(153,0,{...playlist,tracks:[firstTrack,firstTrack]}),{code:'22023'});
  await assert.rejects(playlistWrite(153,0,{...playlist,tracks:[{...firstTrack,link:'http://example.com'}]}),{code:'22023'});
  assert.equal((await playlistWrite(153,0,playlist)).status,'applied');
  await identity(b);
  assert.equal((await playlistWrite(154,0,playlist)).status,'conflict');
  assert.equal((await playlistWrite(154,1,{...playlist,tracks:[secondTrack,firstTrack]})).status,'applied');
  await identity(a);
  const playlistRow = (await rpc('pull_plans',[next.id,0,100])).records.find((record) => record.kind === 'playlist');
  assert.deepEqual(playlistRow.payload.tracks,[secondTrack,firstTrack]);
  const expense = {title:'Train',amount:'23.50',currency:'USD',payer:'Ari',
    body:'Weekend departure',category:'Transport',date:'2026-12-08'};
  const expenseWrite = (op,base,payload) => rpc('push_plan',[next.id,key(155),key(op),base,'expense',payload,false]);
  for (const invalid of [{amount:'23.5'},{amount:'0.00'},{currency:'VND'},{date:'2026-02-30'}, {payer:null}]) {
    await assert.rejects(expenseWrite(156,0,{...expense,...invalid}),{code:'22023'});
  }
  assert.equal((await expenseWrite(156,0,expense)).status,'applied');
  await identity(b);
  assert.equal((await expenseWrite(157,1,{...expense,amount:'18.75'})).status,'applied');
  await identity(a);
  const expenseRow = (await rpc('pull_plans',[next.id,0,100])).records.find((record) => record.kind === 'expense');
  assert.equal(expenseRow.payload.amount,'18.75');
  const firstMoment = {title:'The park at dusk',body:'Our first meeting',date:'2026-12-08',firstType:'meeting'};
  await assert.rejects(rpc('push_plan',[next.id,key(160),key(161),0,'first_moment',{...firstMoment,source:key(162)},false]),{code:'22023'});
  assert.equal((await rpc('push_plan',[next.id,key(160),key(161),0,'first_moment',firstMoment,false])).status,'applied');
  const coupon = {title:'A slow coffee',body:'Pick a morning',status:'available',expiry:''};
  const writeCoupon = (op,base,status,patch={}) =>
    rpc('push_plan',[next.id,key(163),key(op),base,'coupon',{...coupon,status,...patch},false]);
  await assert.rejects(writeCoupon(164,0,'requested'),{code:'42501'});
  await assert.rejects(writeCoupon(164,0,'available',{expiry:'1900-01-01'}),{code:'42501'});
  assert.equal((await writeCoupon(164,0,'available')).status,'applied');
  await assert.rejects(writeCoupon(165,1,'requested'),{code:'42501'});
  await identity(b);
  await assert.rejects(writeCoupon(165,1,'requested',{title:'Changed offer'}),{code:'42501'});
  assert.equal((await writeCoupon(165,1,'requested')).status,'applied');
  assert.equal((await writeCoupon(165,1,'requested')).status,'duplicate');
  await assert.rejects(writeCoupon(166,2,'redeemed'),{code:'42501'});
  await identity(a);
  assert.equal((await writeCoupon(167,1,'archived')).status,'conflict');
  assert.equal((await writeCoupon(167,2,'redeemed')).status,'applied');
  assert.equal((await writeCoupon(168,3,'archived')).status,'applied');
  await assert.rejects(writeCoupon(169,4,'available'),{code:'42501'});
  const care = {title:'About me',food:'Cơm tấm',receiving:'Sit together for tea'};
  const careWrite = (op,base,values,removed=false) =>
    rpc('push_plan',[next.id,key(170),key(op),base,'partner_care',values,removed]);
  await assert.rejects(careWrite(171,0,{...care,allergies:'Peanuts'}),{code:'22023'});
  assert.equal((await careWrite(171,0,care)).status,'applied');
  await identity(b);
  await assert.rejects(careWrite(172,1,{...care,food:'Changed'}),{code:'42501'});
  await assert.rejects(careWrite(172,1,care,true),{code:'42501'});
  assert.equal((await rpc('pull_plans',[next.id,0,100])).records.find(row=>row.id===key(170)).payload.food,'Cơm tấm');
  await identity(a);
  assert.equal((await careWrite(173,1,{title:'About me',food:'Cơm tấm'})).status,'applied');
  assert.equal((await careWrite(174,2,care,true)).status,'applied');
  const visit = {title:'Old station',city:'Đà Lạt',country:'Việt Nam',
    date:'2026-12-08',body:'Evening train',stamp:'Mountain stamp'};
  const visitWrite = (op,base,values) => rpc('push_plan',[next.id,key(175),key(op),base,'passport',values,false]);
  await assert.rejects(visitWrite(176,0,{...visit,latitude:1}),{code:'22023'});
  await assert.rejects(visitWrite(176,0,{...visit,date:'2026-02-30'}),{code:'22023'});
  assert.equal((await visitWrite(176,0,visit)).status,'applied');
  await identity(b);
  assert.equal((await visitWrite(177,1,{...visit,stamp:'Sunrise stamp'})).status,'applied');
  await identity(a);
  const giftCard = {title:'Virtual gift',artwork:'Little teddy',body:'Nhớ em'};
  const giftWrite = (op,base,values,removed=false) =>
    rpc('push_plan',[next.id,key(178),key(op),base,'virtual_gift',values,removed]);
  await assert.rejects(giftWrite(179,0,{artwork:giftCard.artwork,body:giftCard.body}),{code:'22023'});
  await assert.rejects(giftWrite(179,0,{...giftCard,body:'a'.repeat(281)}),{code:'22023'});
  assert.equal((await giftWrite(179,0,giftCard)).status,'applied');
  assert.equal((await giftWrite(179,0,giftCard)).status,'duplicate');
  await assert.rejects(giftWrite(180,1,{...giftCard,body:'Edited'}),{code:'42501'});
  await identity(b);
  assert.deepEqual((await rpc('pull_plans',[next.id,0,100])).records.find(row=>row.id===key(178)).payload,giftCard);
  await assert.rejects(giftWrite(180,1,giftCard,true),{code:'42501'});
  await identity(a);
  assert.equal((await giftWrite(181,1,giftCard,true)).status,'applied');
  assert.equal((await giftWrite(182,2,giftCard)).status,'conflict');
  {
  // Date Planner: custom date ideas and shared Date Jar picks (migration 0024).
  const idea = {title:'Bánh xèo night',body:'Pour, flip, share.',category:'Food',budget:'Small budget',
    cost:'120.000 ₫',duration:'One to two hours'};
  const ideaWrite = (op,base,values,removed=false) =>
    rpc('push_plan',[next.id,key(2400),key(op),base,'date_idea',values,removed]);
  await assert.rejects(ideaWrite(2401,0,{...idea,category:'Secret'}),{code:'22023'});
  await assert.rejects(ideaWrite(2401,0,{...idea,duration:'Forever'}),{code:'22023'});
  await assert.rejects(ideaWrite(2401,0,{...idea,media:['private.jpg']}),{code:'22023'});
  await assert.rejects(ideaWrite(2401,0,{...idea,title:'   '}),{code:'22023'});
  await assert.rejects(ideaWrite(2401,0,{...idea,title:'t'.repeat(171)}),{code:'22023'});
  await assert.rejects(ideaWrite(2401,0,{...idea,body:'b'.repeat(2001)}),{code:'22023'});
  await assert.rejects(ideaWrite(2401,0,{...idea,cost:7}),{code:'22023'});
  assert.equal((await ideaWrite(2401,0,{title:'Legacy idea',setting:'Indoors',interest:'Rest',
    weather:'Rainy day',budget:'Free',duration:'Half a day'})).status,'applied');
  await identity(b);
  assert.equal((await ideaWrite(2402,1,idea)).status,'applied');
  await identity(outsider);
  await assert.rejects(ideaWrite(2403,2,idea),{code:'42501'});
  await assert.rejects(rpc('pull_plans',[next.id,0,100]),{code:'42501'});
  await identity(a);
  assert.deepEqual((await rpc('pull_plans',[next.id,0,100])).records.find(row=>row.id===key(2400)).payload,idea);
  const pick = {title:'Bánh xèo night',idea:key(2400)};
  const pickWrite = (entity,op,base,values,removed=false) =>
    rpc('push_plan',[next.id,key(entity),key(op),base,'date_jar',values,removed]);
  await assert.rejects(pickWrite(2410,2411,0,{...pick,idea:'Not An Id'}),{code:'22023'});
  await assert.rejects(pickWrite(2410,2411,0,{...pick,note:'extra'}),{code:'22023'});
  await assert.rejects(pickWrite(2410,2411,0,{idea:'herbs'}),{code:'22023'});
  assert.equal((await pickWrite(2410,2411,0,pick)).status,'applied');
  assert.equal((await pickWrite(2412,2413,0,{title:'An herb garden for two',idea:'herbs'})).status,'applied');
  await identity(b);
  const jar = (await rpc('pull_plans',[next.id,0,100])).records.filter(row=>row.kind==='date_jar');
  assert.deepEqual(jar.map(row=>row.payload.idea).sort(),['herbs',key(2400)].sort());
  assert.equal((await pickWrite(2412,2414,1,{title:'An herb garden for two',idea:'herbs'},true)).status,'applied');
  assert.equal((await rpc('pull_plans',[next.id,0,100])).records.find(row=>row.id===key(2412)).deleted,true);
  assert(!JSON.stringify(await rpc('inbox',[next.id])).includes('Bánh xèo'),'Plan notices stay content-free');
  await identity(a);
  // Love Ping presets 2 and the bounded custom note (migration 0025).
  const pingCast = ['uuid','uuid','text','uuid','timestamptz','text','text'];
  const ping = (op,preset,message=null,extra=[null,null,null]) =>
    rpc('ping_send',[next.id,key(op),preset,...extra,message],pingCast);
  await assert.rejects(ping(2501,'proud','n'.repeat(81)),{code:'22023'});
  await assert.rejects(ping(2501,'proud','line\nbreak'),{code:'22023'});
  await assert.rejects(ping(2501,'proud','bidi \u202e text'),{code:'22023'});
  await assert.rejects(ping(2501,'proud',' padded'),{code:'22023'});
  await assert.rejects(ping(2501,'proud',''),{code:'22023'});
  await assert.rejects(ping(2501,'secret','Hi'),{code:'22023'});
  await sql.exec('reset role');
  await sql.query('delete from realtime.messages');
  await identity(a);
  const note = 'Tự hào về em lắm 🎉';
  const proud = await ping(2501,'proud',note);
  assert.equal(proud.status,'sent');
  assert.deepEqual(await ping(2501,'proud',note),proud);
  await assert.rejects(ping(2501,'proud','Changed'),{code:'23505'});
  assert.equal((await ping(2502,'coming')).status,'sent');
  assert.equal((await rpc('ping_send',[next.id,key(2503),'call'])).status,'sent');
  await identity(b);
  const legacy = (await rpc('ping_list',[next.id])).recent;
  assert(legacy.every(row=>row.note===null && !['proud','call','coming'].includes(row.signal)),'Older clients see known presets only');
  await assert.rejects(rpc('ping_list',[next.id,null,null,3],['uuid','timestamptz','uuid','smallint']),{code:'22023'});
  const pings = (await rpc('ping_list',[next.id,null,null,2],['uuid','timestamptz','uuid','smallint'])).recent;
  assert.equal(pings.find(row=>row.id===proud.id).note,note);
  assert.equal(pings.find(row=>row.signal==='coming').note,null);
  assert.deepEqual(new Set(pings.map(row=>row.signal)),new Set(['proud','coming','call']));
  const reply = await rpc('ping_send',[next.id,key(2504),'love',proud.id,null,null,'Cảm ơn anh'],pingCast);
  assert.equal(reply.status,'sent');
  await assert.rejects(sql.query('select note from miyori_cloud.love_pings'),{code:'42501'});
  const notices = JSON.stringify(await rpc('inbox',[next.id]));
  assert(!notices.includes(note) && !notices.includes('proud'),'Ping notices carry no preset or note');
  await sql.exec('reset role');
  const hints = (await sql.query('select payload from realtime.messages')).rows;
  assert(hints.length > 0 && hints.every(row=>JSON.stringify(row.payload)==='{}'),'Realtime ping hints stay empty');
  const jobs = JSON.stringify((await sql.query('select * from miyori_cloud.notification_outbox')).rows);
  assert(!jobs.includes(note) && !jobs.includes('Cảm ơn anh'),'Push jobs carry no note');
  await identity(a);
  assert.equal((await rpc('ping_list',[next.id,null,null,2],['uuid','timestamptz','uuid','smallint'])).recent.find(row=>row.id===reply.id).note,'Cảm ơn anh');
  console.log('Date ideas and the shared Date Jar passed validation and partner edits. Love Ping notes stayed bounded and out of notices, hints and push jobs.');
  // Age these pings so the later rate-limit and ordering checks start clean.
  await sql.exec('reset role');
  await sql.query("update miyori_cloud.love_pings set created_at=created_at-interval '2 days', released_at=released_at-interval '2 days' where operation_id in ($1,$2,$3,$4)",[key(2501),key(2502),key(2503),key(2504)]);
  await identity(a);
  }
  await rpc('question_timezone', [next.id,'Asia/Ho_Chi_Minh']);
  const today = await rpc('question_list', [next.id]);
  assert.equal(today.timezone, 'Asia/Ho_Chi_Minh');
  const answerA = [next.id,today.today,key(40),'Only visible after we both answer'];
  assert.equal((await rpc('question_submit', answerA)).status, 'submitted');
  assert.equal((await rpc('question_submit', answerA)).status, 'submitted');
  assert.equal((await rpc('question_submit', [next.id,today.today,key(41),'A replacement'])).status, 'conflict');
  assert.equal((await rpc('question_submit', [next.id,'2099-01-01',key(42),'An early answer'])).status, 'outside_window');
  await identity(b);
  await assert.rejects(sql.query('select * from miyori_cloud.question_answers'), { code: '42501' });
  const waiting = (await rpc('question_list', [next.id])).days[0];
  assert.equal(waiting.partner_submitted, true);
  assert.equal(waiting.partner_answer, null);
  assert.equal(waiting.my_answer, null);
  assert.equal((await rpc('inbox', [next.id]))[0].kind, 'question_answered');
  await assert.rejects(rpc('question_submit', answerA), { code: '23505' });
  assert.equal((await rpc('question_submit', [next.id,today.today,key(43),'We both answered'])).status, 'submitted');
  assert.equal((await rpc('question_list', [next.id])).days[0].partner_answer, answerA[3]);
  await identity(a);
  assert.equal((await rpc('question_list', [next.id])).days[0].partner_answer, 'We both answered');
  // Catalog version 2: the bilingual bank (ids 0..1070) next to version 1 (ids 0..30).
  assert.equal(today.catalog_version, 1);
  assert(today.prompt_id >= 0 && today.prompt_id <= 30);
  assert.equal((await rpc('question_list', [next.id])).days[0].catalog_version, 1);
  const v2 = await rpc('question_list', [next.id, null, 2], ['uuid', 'date', 'smallint']);
  assert.equal(v2.catalog_version, 2);
  assert(Number.isInteger(v2.prompt_id) && v2.prompt_id >= 0 && v2.prompt_id <= 1070);
  await assert.rejects(rpc('question_list', [next.id, null, 3], ['uuid', 'date', 'smallint']), { code: '22023' });
  await assert.rejects(sql.query("select miyori_cloud.question_prompt_v2('2026-12-01')"), { code: '42501' });
  await sql.exec('reset role');
  const cycle = (await sql.query(
    "select count(distinct miyori_cloud.question_prompt_v2(date '2026-12-01' + n)) as distinct_ids, min(miyori_cloud.question_prompt_v2(date '2026-12-01' + n)) as low, max(miyori_cloud.question_prompt_v2(date '2026-12-01' + n)) as high from generate_series(0,1070) n")).rows[0];
  assert.deepEqual([Number(cycle.distinct_ids), cycle.low, cycle.high], [1071, 0, 1070]);
  const early = (await sql.query(
    "select count(distinct miyori_cloud.question_prompt_v2(date '2026-12-01' + n)) as c, min(miyori_cloud.question_prompt_v2(date '2026-12-01' + n)) as low from generate_series(-1071,-1) n")).rows[0];
  assert.deepEqual([Number(early.c), early.low], [1071, 0]);
  assert.deepEqual((await sql.query(
    "select miyori_cloud.question_prompt_v2('2026-12-01') a, miyori_cloud.question_prompt_v2('2026-12-02') b, miyori_cloud.question_prompt_v2('2029-11-06') c, miyori_cloud.question_prompt(date '2026-12-05', 1::smallint) d")).rows[0],
    { a: 0, b: 389, c: 97, d: 4 });
  await assert.rejects(sql.query(`insert into miyori_cloud.question_assignments(couple_id,day,prompt_id,catalog_version) values('${next.id}','2001-01-01',31,1)`), { code: '23514' });
  await assert.rejects(sql.query(`insert into miyori_cloud.question_assignments(couple_id,day,prompt_id,catalog_version) values('${next.id}','2001-01-01',1071,2)`), { code: '23514' });
  await assert.rejects(sql.query(`insert into miyori_cloud.question_assignments(couple_id,day,prompt_id,catalog_version) values('${next.id}','2001-01-01',5,3)`), { code: '23514' });
  await sql.query(`update miyori_cloud.members set joined_at = joined_at - interval '3 days' where couple_id = '${next.id}'`);
  const yesterday = (await sql.query(`select ($1::date - 1)::text as day`, [today.today])).rows[0].day;
  const expectedV2 = (await sql.query('select miyori_cloud.question_prompt_v2($1::date) as id', [yesterday])).rows[0].id;
  await identity(a);
  const v2answer = [next.id, yesterday, key(44), 'Answered from the new catalog', 2];
  const v2cast = ['uuid', 'date', 'uuid', 'text', 'smallint'];
  assert.equal((await rpc('question_submit', v2answer, v2cast)).status, 'submitted');
  assert.equal((await rpc('question_submit', v2answer, v2cast)).status, 'submitted');
  await assert.rejects(rpc('question_submit', [next.id, yesterday, key(45), 'Bad catalog', 9], v2cast), { code: '22023' });
  await identity(b);
  // A version 1 client answers the same day and keeps the version 2 assignment.
  assert.equal((await rpc('question_submit', [next.id, yesterday, key(46), 'Answered from an older app'])).status, 'submitted');
  const legacyView = (await rpc('question_list', [next.id])).days.find((row) => row.day === yesterday);
  assert.equal(legacyView.catalog_version, 2);
  assert.equal(legacyView.prompt_id, expectedV2);
  assert.equal(legacyView.partner_answer, 'Answered from the new catalog');
  assert.equal((await rpc('question_list', [next.id, null, 2], ['uuid', 'date', 'smallint'])).days[0].catalog_version, 1);
  await identity(a);
  const todayMood = await rpc('checkin_list',[next.id]);
  assert.equal(todayMood.today,today.today);
  assert.deepEqual(todayMood.days,[]);
  await assert.rejects(rpc('checkin_share',[next.id,'2020-01-01','happy']),{code:'22023'});
  await assert.rejects(rpc('checkin_share',[next.id,todayMood.today,'custom or private text']),{code:'23514'});
  await rpc('checkin_share',[next.id,todayMood.today,'calm']);
  const sharedMood = (await rpc('checkin_list',[next.id])).days[0].moods[0];
  assert.equal(sharedMood.mine,true);
  await rpc('checkin_share',[next.id,todayMood.today,'calm']);
  assert.deepEqual((await rpc('checkin_list',[next.id])).days[0].moods[0],sharedMood);
  await identity(b);
  await rpc('checkin_revoke',[next.id,todayMood.today]);
  assert.deepEqual((await rpc('checkin_list',[next.id])).days[0].moods[0],{...sharedMood,mine:false});
  await identity(outsider);
  await assert.rejects(rpc('checkin_list',[next.id]),{code:'42501'});
  await assert.rejects(sql.query('select * from miyori_cloud.checkin_shares'),{code:'42501'});
  await identity(a);
  await rpc('checkin_revoke',[next.id,todayMood.today]);
  assert.deepEqual((await rpc('checkin_list',[next.id])).days,[]);
  await rpc('checkin_share',[next.id,todayMood.today,'happy']);
  const sent = await rpc('ping_send', [next.id,key(50),'hug']);
  assert.equal(sent.status, 'sent');
  assert.deepEqual(await rpc('ping_send', [next.id,key(50),'hug']), sent);
  await assert.rejects(rpc('ping_send', [next.id,key(50),'kiss']), { code: '23505' });
  await assert.rejects(rpc('ping_send', [next.id,key(51),'love',sent.id]), { code: '42501' });
  const later = (await sql.query("select (now() + interval '1 hour')::text as due")).rows[0].due;
  const pending = await rpc('ping_send', [next.id,key(52),'night',null,later,'Asia/Ho_Chi_Minh']);
  const cancelled = await rpc('ping_send', [next.id,key(53),'kiss',null,later,'Asia/Ho_Chi_Minh']);
  assert.equal(pending.status, 'scheduled');
  assert.equal((await rpc('ping_list', [next.id])).scheduled.length, 2);
  assert.equal(await rpc('ping_cancel', [next.id,cancelled.id]), true);
  assert.equal((await rpc('ping_send', [next.id,key(53),'kiss',null,later,'Asia/Ho_Chi_Minh'])).status, 'cancelled');
  await identity(b);
  const received = await rpc('ping_list', [next.id]);
  assert.deepEqual(received.scheduled, []);
  assert.equal(received.recent[0].mine, false);
  assert.equal(received.recent[0].signal, 'hug');
  assert.equal(await rpc('ping_cancel', [next.id,pending.id]), false);
  assert.equal((await rpc('ping_send', [next.id,key(54),'hug',sent.id])).status, 'sent');
  assert.equal((await rpc('ping_send', [next.id,key(55),'hug',sent.id])).status, 'replied');
  for (let i = 56; i < 61; i++) {
    assert.equal((await rpc('ping_send', [next.id,key(i),'thinking'])).status, 'sent');
  }
  assert.equal((await rpc('ping_send', [next.id,key(62),'kiss'])).status, 'rate');
  await identity(outsider);
  await assert.rejects(rpc('ping_list', [next.id]), {code: '42501'});
  await assert.rejects(sql.query('select * from miyori_cloud.love_pings'), {code: '42501'});
  await sql.exec('reset role');
  assert.equal((await sql.query('select miyori_cloud.ping_release_due() as count')).rows[0].count, 0);
  await sql.query("update miyori_cloud.love_pings set send_at=clock_timestamp() - interval '1 sec' where id=$1", [pending.id]);
  assert.equal((await sql.query('select miyori_cloud.ping_release_due() as count')).rows[0].count, 1);
  assert.equal((await sql.query('select miyori_cloud.ping_release_due() as count')).rows[0].count, 0);
  await identity(b);
  assert.equal((await rpc('ping_list', [next.id])).recent[0].signal, 'night');
  assert.equal((await rpc('inbox', [next.id])).filter((event) => event.record_id === pending.id).length, 1);
  await identity(a);
  const closedPending = await rpc('ping_send', [next.id,key(63),'miss',null,later,'Asia/Ho_Chi_Minh']);
  assert.deepEqual(await rpc('presence_state', [next.id]), {mine: null});
  await rpc('presence_set', [next.id,'working']);
  assert.deepEqual(await rpc('presence_state', [next.id]), {mine: 'working'});
  await identity(b);
  await rpc('presence_set', [next.id,'studying']);
  const partnerPresence = await rpc('presence_state', [next.id,true]);
  assert.match(partnerPresence.topic,/^miyori-presence:/);
  assert.equal(partnerPresence.partner,null);
  await identity(a);
  const minePresence = await rpc('presence_state', [next.id,true]);
  assert.equal(minePresence.partner,'studying');
  assert.deepEqual(minePresence.active_leases,[partnerPresence.lease]);
  await sql.query("select set_config('realtime.topic', $1, false)", [minePresence.topic]);
  await sql.query("insert into realtime.messages(topic,extension) values ($1,'presence')",[minePresence.topic]);
  await identity(outsider);
  await assert.rejects(rpc('presence_state', [next.id]), {code: '42501'});
  await assert.rejects(sql.query("insert into realtime.messages(topic,extension) values ($1,'presence')",[minePresence.topic]), {code: '42501'});
  await identity(b);
  await rpc('presence_set',[next.id,null]);
  assert.deepEqual(await rpc('presence_state',[next.id,true]),{mine:null});
  await identity(a);
  assert.deepEqual(await rpc('presence_state',[next.id,true]),{mine:'working'});
  await assert.rejects(sql.query("insert into realtime.messages(topic,extension) values ($1,'presence')",[minePresence.topic]), {code: '42501'});
  await identity(b);
  await rpc('presence_set',[next.id,'busy']);
  assert.notEqual((await rpc('presence_state',[next.id])).topic,minePresence.topic);
  await identity(a);
  const sharePlace = (lat,lon,accuracy,zone) =>
    rpc('distance_share',[next.id,lat,lon,accuracy,zone],['uuid','smallint','smallint','smallint','text']);
  assert.deepEqual(await rpc('distance_state',[next.id]),{mine:null,partner:null});
  await assert.rejects(sharePlace(910,1059,11,'Asia/Ho_Chi_Minh'),{code:'23514'});
  await assert.rejects(sharePlace(210,1059,3,'Asia/Ho_Chi_Minh'),{code:'23514'});
  await sharePlace(210,1059,15,'Asia/Ho_Chi_Minh');
  await assert.rejects(sharePlace(211,1059,15,'Asia/Ho_Chi_Minh'),{code:'54000'});
  await identity(b);
  assert.deepEqual(await rpc('distance_state',[next.id]),{mine:null,partner:null});
  await sharePlace(520,0,11,'Europe/London');
  const mutualLocation = await rpc('distance_state',[next.id]);
  assert.equal(mutualLocation.mine.time_zone,'Europe/London');
  assert.equal(mutualLocation.partner.lat_tenths,210);
  assert.equal(mutualLocation.partner.accuracy_km,15);
  await identity(outsider);
  await assert.rejects(rpc('distance_state',[next.id]),{code:'42501'});
  await identity(a);
  await rpc('distance_revoke',[next.id]);
  await identity(b);
  assert.equal((await rpc('distance_state',[next.id])).partner,null);
  await identity(a);
  const shoot = await rpc('booth_create',[next.id,key(95),2,0,1,'Matching Pose',''],
    ['uuid','uuid','smallint','smallint','smallint','text','text']);
  assert.equal((await rpc('booth_view',[next.id,shoot])).state,'invited');
  await identity(b);
  const shootAction = (action,revision) => rpc('booth_action',[next.id,shoot,1,revision,action],
    ['uuid','uuid','smallint','integer','text']);
  assert.equal(await shootAction('join',1),'applied');
  await identity(a);
  const draft = await rpc('booth_reserve',[next.id,shoot,key(96),1,2,0,'a'.repeat(64),128],
    ['uuid','uuid','uuid','smallint','integer','smallint','text','integer']);
  assert.equal(draft.status,'reserved');
  await sql.exec('reset role');
  await sql.query("update miyori_cloud.booth_sessions set expires_at=clock_timestamp() - interval '1 sec' where id=$1",[shoot]);
  await sql.exec('select miyori_cloud.expire_booth_sessions()');
  assert.equal((await sql.query('select status from miyori_cloud.photos where id=$1',[draft.id])).rows[0].status,'removed');
  await identity(a);
  assert.equal((await rpc('booth_view',[next.id,shoot])).state,'expired');
  assert.equal(await shootAction('submit',3),'expired');
  await rpc('leave_couple', [next.id]);
  await assert.rejects(rpc('question_list', [next.id]), { code: '42501' });
  await assert.rejects(rpc('ping_list', [next.id]), { code: '42501' });
  await assert.rejects(rpc('presence_state', [next.id]), { code: '42501' });
  await assert.rejects(rpc('distance_state', [next.id]), { code: '42501' });
  await assert.rejects(rpc('checkin_list', [next.id]), { code: '42501' });
  await assert.rejects(rpc('booth_view',[next.id,shoot]),{code:'42501'});
  await assert.rejects(counter(74,2,'2020-03-02'), { code: '42501' });
  await sql.exec('reset role');
  assert.equal((await sql.query('select count(*)::int as count from miyori_cloud.distance_shares')).rows[0].count, 0);
  assert.equal((await sql.query('select count(*)::int as count from miyori_cloud.checkin_shares')).rows[0].count, 0);
  const closed = await sql.query('select cancelled_at from miyori_cloud.love_pings where id=$1', [closedPending.id]);
  assert.ok(closed.rows[0].cancelled_at);
  const spring = await sql.query(`
    select miyori_cloud.push_allowed_at('America/New_York', '22:00', '07:00',
      '2026-03-08 06:30:00+00')::text as allowed_at
  `);
  assert.equal(spring.rows[0].allowed_at, '2026-03-08 11:00:00+00');
  await sql.query('delete from auth.sessions where id = $1',[a]);
  await identity(a);
  assert.equal(await rpc('session_active'),false);
  await assert.rejects(rpc('membership'),{code:'42501',message:'Cloud sign-in has ended'});
  await assert.rejects(rpc('device_sessions'),{code:'42501'});
  await identity(b);
  const deletingRoom = (await rpc('create_couple')).id;
  const receipt = key(99);
  await assert.rejects(rpc('request_account_deletion',[receipt]),
    {code:'42501', message:'Verify a new email code first'});
  await sql.exec('reset role');
  await sql.exec(`
    select set_config('request.jwt.claim.amr',
      jsonb_build_array(jsonb_build_object('method','otp','timestamp',extract(epoch from now())::bigint))::text,false)
  `);
  await sql.query("update auth.sessions set created_at=now()-interval '1 hour' where id=$1",[b]);
  await identity(b);
  await assert.rejects(rpc('request_account_deletion',[receipt]),
    {code:'42501', message:'Verify a new email code first'});
  await sql.exec('reset role');
  await sql.query("update auth.sessions set created_at=now() where id=$1",[b]);
  await identity(b);
  assert.equal(await rpc('request_account_deletion',[receipt]),'queued');
  assert.equal(await rpc('request_account_deletion',[receipt]),'queued');
  assert.equal(await rpc('session_active'),false);
  await assert.rejects(rpc('account_deletion_clear',[b]),{code:'42501'});
  await identity(null);
  assert.equal(await rpc('account_deletion_status',[receipt]),'queued');
  assert.equal(await rpc('account_deletion_status',[key(100)]),'unknown');
  await sql.exec('reset role');
  assert.equal(await rpc('account_deletion_claim'),null);
  await sql.query(`update miyori_cloud.account_deletions set
    requested_at=now()-interval '6 minutes',next_attempt_at=now() where account_id=$1`,[b]);
  assert.equal(await rpc('account_deletion_claim'),b);
  const path = `${deletingRoom}/${key(101)}.jpg`;
  await sql.query("insert into storage.objects(bucket_id,name,owner_id) values('miyori-shared-photos',$1,$2)",[path,outsider]);
  assert.equal((await sql.query('select path from public.miyori_v3_account_deletion_objects($1)',[b])).rows[0].path,path);
  assert.equal(await rpc('account_deletion_clear',[b]),false);
  await sql.query('delete from storage.objects where name=$1',[path]);
  assert.equal(await rpc('account_deletion_clear',[b]),true);
  assert.equal(await rpc('account_deletion_finish',[b]),false);
  await sql.query('delete from auth.users where id=$1',[b]);
  assert.equal(await rpc('account_deletion_finish',[b]),true);
  await identity(null);
  assert.equal(await rpc('account_deletion_status',[receipt]),'completed');
  console.log('Account deletion passed fresh OTP, immediate session revocation, Storage gate, idempotency and private receipt tests.');
  console.log('V3 SQL checks passed: roles, pairing, revisions, tombstones, private signals, inbox ownership, push leases, MFA, two-answer reveal, Love Pings, opt-in Presence, distance, the shared counter, session revocation, shared check-ins, wishlist, notes and Photobooth expiry.');
} finally {
  await sql.close();
}
