import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { createSupabaseStore } from '../src/store/supabase-store.js';
import { testDatabase } from './database.js';
import { recordingNotifier } from './helpers.js';

const db = await testDatabase();

/** The real store on the real SQL, with one admin and one reporter ready. */
async function fixture() {
  await db.query('truncate suspension_appeals, account_sanctions, admin_audit_log, reports cascade');
  const [admin, other] = [randomUUID(), randomUUID()];
  await db.addMember(admin, 'Nadia');
  await db.addMember(other, 'Aina');
  await db.query(`update profiles set role = 'admin' where id = $1`, [admin]);

  const store = {
    ...createSupabaseStore(
      {
        rpc: (name, args) => db.rpc(name, args),
        storage: { from: () => ({ getPublicUrl: (path) => ({ data: { publicUrl: `https://cdn.test/${path}` } }) }) },
      },
      { avatarBucket: 'avatars' },
    ),
    getAdmin: async (id) => (id === admin ? { id, displayName: 'Nadia', avatarUrl: null } : null),
    getReportParties: async () => null,
  };
  const notify = recordingNotifier();
  const app = createApp({ store, notify, verifyToken: async (id) => ({ id, email: null }) });
  const as = (id) => {
    const send = (method) => (path, body) => {
      const r = request(app)[method](`/api/v1${path}`).set('Authorization', `Bearer ${id}`);
      return body ? r.send(body) : r;
    };
    return { id, get: send('get'), post: send('post'), patch: send('patch'), delete: send('delete') };
  };

  async function member(name) {
    const id = randomUUID();
    await db.addMember(id, name);
    return as(id);
  }
  const boss = as(admin);
  return {
    store, member, admin: boss, other: as(other), sent: notify.sent,
    suspend: (m, body = {}) =>
      boss.post(`/admin/users/${m.id}/suspension`, { reason: 'spam', duration: '7d', ...body }).expect(201),
    suspension: async (m) => (await m.get('/users/me/suspension').expect(200)).body.suspension,
    appeal: (m, message = 'It was my friend.') => m.post('/users/me/suspension/appeal', { message }),
    queue: async (filter = 'pending') => (await boss.get(`/admin/appeals?filter=${filter}`).expect(200)).body,
    decide: (id, decision, reply) => boss.patch(`/admin/appeals/${id}`, { decision, ...(reply ? { reply } : {}) }),
    statusOf: async (m) => (await db.query('select status from profiles where id = $1', [m.id]))[0].status,
  };
}

test('A suspended member sees why and until when, but no internal details', async () => {
  const { member, admin, suspend, suspension } = await fixture();
  const sam = await member('Sam');
  assert.equal(await suspension(sam), null);

  await suspend(sam, { note: 'Reported by Aina, watch this one' });
  const res = await sam.get('/users/me/suspension').expect(200);
  assert.equal(res.headers['cache-control'], 'private, no-store');
  const { since, endsAt, ...rest } = res.body.suspension;
  assert.deepEqual(rest, { reason: 'spam', canAppeal: true, appeal: null });
  assert.equal(Math.round((new Date(endsAt) - new Date(since)) / 86_400_000), 7);
  assert.ok(!res.text.includes('Aina') && !res.text.includes('Nadia') && !res.text.includes(admin.id));

  await suspend(sam, { duration: 'permanent' });
  assert.equal((await suspension(sam)).endsAt, null);
});

test('Each suspension can be appealed once, and only while it lasts', async () => {
  const { member, suspend, suspension, appeal, admin } = await fixture();
  const sam = await member('Sam');
  const early = await appeal(sam);
  assert.deepEqual([early.status, early.body.error.code], [409, 'not_suspended']);

  await suspend(sam);
  assert.equal((await appeal(sam, '   ')).status, 422);
  assert.equal((await appeal(sam, 'x'.repeat(1001))).status, 422);
  const sent = await appeal(sam, '  Someone used my phone. ');
  assert.equal(sent.status, 201);
  assert.equal(sent.body.suspension.canAppeal, false);
  assert.equal(sent.body.suspension.appeal.status, 'pending');
  assert.equal(sent.body.suspension.appeal.message, 'Someone used my phone.');
  assert.deepEqual(await suspension(sam), sent.body.suspension);

  const again = await appeal(sam, 'Please!');
  assert.deepEqual([again.status, again.body.error.code], [409, 'already_appealed']);

  // A new suspension is a new decision, so it can be appealed again.
  await suspend(sam, { reason: 'harassment' });
  assert.equal((await suspension(sam)).canAppeal, true);
  assert.equal((await appeal(sam)).status, 201);

  await admin.delete(`/admin/users/${sam.id}/suspension`, {}).expect(204);
  assert.equal(await suspension(sam), null);
});

test('Two appeals sent at once are stored as one', async () => {
  const { member, suspend, appeal, queue } = await fixture();
  const sam = await member('Sam');
  await suspend(sam);
  const results = await Promise.all([appeal(sam, 'One'), appeal(sam, 'Two')]);
  assert.deepEqual(results.map((r) => r.status).sort(), [201, 409]);
  assert.equal((await queue()).total, 1);
});

test('An account suspended by hand has no reason and nothing to appeal', async () => {
  const { member, suspension, appeal } = await fixture();
  const sam = await member('Sam');
  await db.query(`update profiles set status = 'suspended' where id = $1`, [sam.id]);
  assert.deepEqual(await suspension(sam), {
    reason: null, since: null, endsAt: null, canAppeal: false, appeal: null,
  });
  const res = await appeal(sam);
  assert.deepEqual([res.status, res.body.error.code], [409, 'cannot_appeal']);
});

test('Approving an appeal lifts the suspension and tells the member', async () => {
  const { member, suspend, suspension, appeal, queue, decide, statusOf, sent, admin } = await fixture();
  const sam = await member('Sam');
  await suspend(sam);
  await appeal(sam);
  const [item] = (await queue()).appeals;
  sent.length = 0;

  await decide(item.id, 'approved', 'Sorry about that.').expect(204);
  assert.equal(await statusOf(sam), 'active');
  assert.equal(await suspension(sam), null);
  assert.deepEqual(sent, [['accountRestored', sam.id]]);

  const twice = await decide(item.id, 'rejected');
  assert.deepEqual([twice.status, twice.body.error.code], [409, 'appeal_decided']);
  assert.equal(await statusOf(sam), 'active');

  const detail = (await admin.get(`/admin/appeals/${item.id}`).expect(200)).body;
  assert.deepEqual([detail.state, detail.reply, detail.reviewer], ['approved', 'Sorry about that.', 'Nadia']);
  assert.ok(detail.suspension.liftedAt);
  const log = await db.query('select action, admin_id, details from admin_audit_log order by id');
  assert.deepEqual(log.map((l) => l.action), ['suspend', 'lift_suspension', 'appeal_approved']);
  assert.deepEqual(log[2].details, { appealId: item.id, reply: 'Sorry about that.' });
  assert.equal(log[2].admin_id, admin.id);
});

test('Rejecting keeps the suspension and shows the member the reply', async () => {
  const { member, suspend, suspension, appeal, queue, decide, statusOf, sent } = await fixture();
  const sam = await member('Sam');
  await suspend(sam);
  await appeal(sam);
  const [item] = (await queue()).appeals;
  sent.length = 0;

  await decide(item.id, 'rejected', 'The messages came from your account.').expect(204);
  assert.equal(await statusOf(sam), 'suspended');
  assert.deepEqual(sent, [['appealReviewed', sam.id]]);
  const { appeal: mine, canAppeal } = await suspension(sam);
  assert.equal(canAppeal, false);
  assert.equal(mine.status, 'rejected');
  assert.equal(mine.reply, 'The messages came from your account.');
  assert.ok(mine.reviewedAt);
});

test('An appeal whose suspension is over needs no decision', async () => {
  const { member, suspend, appeal, queue, decide, admin, statusOf } = await fixture();
  const [lifted, replaced, expired] = [await member('Lifted'), await member('Replaced'), await member('Expired')];
  for (const m of [lifted, replaced, expired]) {
    await suspend(m);
    await appeal(m, `I am ${m.id}`);
  }
  assert.deepEqual((await queue()).counts, { pending: 3, approved: 0, rejected: 0 });

  await admin.delete(`/admin/users/${lifted.id}/suspension`, {}).expect(204);
  await suspend(replaced, { duration: '30d' });
  await db.query(`update account_sanctions set ends_at = now() - interval '1 minute' where user_id = $1`, [expired.id]);
  await db.query(`update profiles set suspended_until = now() - interval '1 minute' where id = $1`, [expired.id]);

  const pending = await queue();
  assert.deepEqual([pending.total, pending.counts.pending], [0, 0]);
  const all = await queue('all');
  assert.deepEqual(all.appeals.map((a) => a.state), ['closed', 'closed', 'closed']);
  const old = all.appeals.find((a) => a.user.id === replaced.id);
  const res = await decide(old.id, 'approved');
  assert.deepEqual([res.status, res.body.error.code], [409, 'appeal_closed']);
  assert.equal(await statusOf(replaced), 'suspended', 'the newer suspension stays');
});

test('The queue lists the oldest appeal first, with what is needed to decide', async () => {
  const { member, suspend, appeal, queue, decide, admin } = await fixture();
  const members = [await member('First'), await member('Second'), await member('Third')];
  await suspend(members[1], { reason: 'other', duration: '24h', note: 'First warning' });
  await admin.delete(`/admin/users/${members[1].id}/suspension`, {}).expect(204);
  for (const m of members) {
    await suspend(m, { note: 'Internal' });
    await appeal(m, `From ${m.id}`);
  }
  await db.query(`update profiles set avatar_path = 'second.png' where id = $1`, [members[1].id]);

  const list = await queue();
  assert.deepEqual(list.appeals.map((a) => a.user.displayName), ['First', 'Second', 'Third']);
  assert.deepEqual([list.page, list.pageSize, list.total], [1, 20, 3]);
  const second = list.appeals[1];
  assert.deepEqual([second.reason, second.duration, second.earlier, second.state], ['spam', '7d', 1, 'pending']);
  assert.equal(second.user.avatarUrl, 'https://cdn.test/second.png');

  const detail = (await admin.get(`/admin/appeals/${second.id}`).expect(200)).body;
  assert.equal(detail.message, `From ${members[1].id}`);
  assert.deepEqual([detail.suspension.note, detail.suspension.by], ['Internal', 'Nadia']);
  assert.equal(detail.earlier.length, 1);
  assert.deepEqual(
    [detail.earlier[0].reason, detail.earlier[0].state, detail.earlier[0].appeal], ['other', 'lifted', null]);
  assert.deepEqual([detail.user.reportsAgainst, detail.user.blockedBy], [0, 0]);

  await decide(list.appeals[0].id, 'rejected').expect(204);
  await decide(list.appeals[2].id, 'rejected').expect(204);
  const rejected = await queue('rejected');
  assert.deepEqual(rejected.appeals.map((a) => a.user.displayName), ['Third', 'First'], 'newest decision first');
  assert.deepEqual(rejected.counts, { pending: 1, approved: 0, rejected: 2 });
});

test('Only admins decide, and requests are checked', async () => {
  const { member, suspend, appeal, queue, other, admin, statusOf } = await fixture();
  const sam = await member('Sam');
  await suspend(sam);
  await appeal(sam);
  const [{ id }] = (await queue()).appeals;

  for (const m of [sam, other]) {
    assert.equal((await m.get('/admin/appeals')).status, 403);
    assert.equal((await m.patch(`/admin/appeals/${id}`, { decision: 'approved' })).status, 403);
  }
  assert.equal(await statusOf(sam), 'suspended');
  for (const body of [{}, { decision: 'pending' }, { decision: 'approved', adminId: sam.id },
    { decision: 'rejected', reply: 'x'.repeat(1001) }]) {
    assert.equal((await admin.patch(`/admin/appeals/${id}`, body)).status, 422);
  }
  assert.equal((await admin.get('/admin/appeals?filter=closed')).status, 422);
  assert.equal((await admin.get('/admin/appeals/nope')).status, 404);
  assert.equal((await admin.get(`/admin/appeals/${randomUUID()}`)).status, 404);
  const gone = await admin.patch(`/admin/appeals/${randomUUID()}`, { decision: 'approved' });
  assert.deepEqual([gone.status, gone.body.error.code], [404, 'appeal_not_found']);
});

test('The app key can neither read appeals nor call their functions', async () => {
  const { member, suspend } = await fixture();
  const sam = await member('Sam');
  await suspend(sam);
  for (const role of ['anon', 'authenticated']) {
    for (const [name, args] of [
      ['member_suspension', { p_user: sam.id }],
      ['member_appeal', { p_user: sam.id, p_message: 'Hi' }],
      ['admin_list_appeals', {}],
      ['admin_get_appeal', { p_appeal: sam.id }],
      ['admin_decide_appeal', { p_admin: sam.id, p_appeal: sam.id, p_decision: 'approved' }],
    ]) {
      assert.equal((await db.rpc(name, args, role)).error?.code, '42501', `${role} ${name}`);
    }
    const [{ allowed }] = await db.query(
      `select has_table_privilege($1, 'public.suspension_appeals', 'select, insert, update, delete') as allowed`, [role]);
    assert.equal(allowed, false);
  }
  const [{ relrowsecurity }] = await db.query(
    `select relrowsecurity from pg_class where oid = 'public.suspension_appeals'::regclass`);
  assert.equal(relrowsecurity, true);
});

test('The migration can be run again without losing appeals', async () => {
  const { readFile } = await import('node:fs/promises');
  const { member, suspend, appeal, queue, decide } = await fixture();
  const sam = await member('Sam');
  await suspend(sam);
  await appeal(sam);
  await decide((await queue()).appeals[0].id, 'rejected').expect(204);
  await db.script(await readFile(new URL('../../supabase/migrations/0010_appeals.sql', import.meta.url), 'utf8'));
  assert.equal((await queue('rejected')).total, 1);
});
