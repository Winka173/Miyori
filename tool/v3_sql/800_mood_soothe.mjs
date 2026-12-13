export default async function ({ sql, assert, rpc, identity, pair }) {
  const { room, x, y } = await pair();
  const notices = async (who, kind) => {
    await sql.exec('reset role');
    const rows = (await sql.query(
      'select record_kind from miyori_cloud.notifications where account_id = $1 and kind = $2 order by created_at',
      [who, kind],
    )).rows.map((r) => r.record_kind);
    return rows;
  };
  const partnerRow = async () => (await rpc('checkin_list', [room])).days[0].moods.find((m) => !m.mine);
  const ownRow = async () => (await rpc('checkin_list', [room])).days[0].moods.find((m) => m.mine);

  await identity(x);
  const { today } = await rpc('checkin_list', [room]);
  // Nothing shared yet: nothing to soothe.
  await identity(y);
  await assert.rejects(rpc('checkin_soothe', [room, today, 'sorry']), { code: '22023' });

  // x is angry; y hears about it.
  await identity(x);
  await rpc('checkin_share', [room, today, 'angry']);
  assert.deepEqual(await notices(y, 'mood_shared'), ['angry']);
  await identity(y);
  await assert.rejects(rpc('checkin_soothe', [room, today, 'hug']), { code: '22023' });
  await assert.rejects(rpc('checkin_answer', [room, today, 'forgive']), { code: '22023' });
  await rpc('checkin_soothe', [room, today, 'sorry']);
  assert.deepEqual(await notices(x, 'mood_soothed'), ['sorry']);
  await identity(y);
  const first = await partnerRow();
  assert.equal(first.soothe_act, 'sorry');
  assert.equal(first.soothe_step, 1);
  assert.equal(first.answer, null);
  // One act at a time.
  await assert.rejects(rpc('checkin_soothe', [room, today, 'flowers']), { code: '55000' });

  // "Not yet" twice, then the third act cannot be refused.
  await identity(x);
  await assert.rejects(rpc('checkin_answer', [room, today, 'thanks']), { code: '22023' });
  await rpc('checkin_answer', [room, today, 'notyet']);
  assert.deepEqual(await notices(y, 'mood_answered'), ['notyet']);
  await identity(y);
  await rpc('checkin_soothe', [room, today, 'boba']);
  await identity(x);
  await rpc('checkin_answer', [room, today, 'notyet']);
  await identity(y);
  await rpc('checkin_soothe', [room, today, 'gift']);
  await identity(x);
  assert.equal((await ownRow()).soothe_step, 3);
  await assert.rejects(rpc('checkin_answer', [room, today, 'notyet']), { code: '22023' });
  await rpc('checkin_answer', [room, today, 'forgive']);
  assert.equal((await ownRow()).answer, 'forgive');
  await identity(y);
  await assert.rejects(rpc('checkin_soothe', [room, today, 'sorry']), { code: '55000' });

  // A new mood starts over; a low mood takes comfort acts and a thanks.
  await identity(x);
  await rpc('checkin_share', [room, today, 'tired']);
  const fresh = await ownRow();
  assert.equal(fresh.soothe_step, 0);
  assert.equal(fresh.answer, null);
  await identity(y);
  await assert.rejects(rpc('checkin_soothe', [room, today, 'gift']), { code: '22023' });
  await rpc('checkin_soothe', [room, today, 'tea']);
  await identity(x);
  await assert.rejects(rpc('checkin_answer', [room, today, 'forgive']), { code: '22023' });
  await rpc('checkin_answer', [room, today, 'thanks']);
  assert.equal((await ownRow()).answer, 'thanks');

  // A happy mood is not soothed, and an old day is refused.
  await rpc('checkin_share', [room, today, 'happy']);
  await identity(y);
  await assert.rejects(rpc('checkin_soothe', [room, today, 'hug']), { code: '22023' });
  await assert.rejects(rpc('checkin_soothe', [room, '2020-01-01', 'hug']), { code: '22023' });
}
