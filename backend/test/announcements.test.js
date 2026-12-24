import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { createNotifier } from '../src/notifications.js';
import { createSupabaseStore } from '../src/store/supabase-store.js';
import { testDatabase } from './database.js';
import { recordingNotifier } from './helpers.js';

const db = await testDatabase();

/** The real store on the real SQL, with an admin and a member. */
async function fixture(notify = recordingNotifier()) {
  await db.query('truncate announcements, admin_audit_log cascade');
  const [admin, member] = [randomUUID(), randomUUID()];
  await db.addMember(admin, 'Nadia');
  await db.addMember(member, 'Aina');
  await db.query('update profiles set onboarding_completed_at = null');
  await db.query('update profiles set onboarding_completed_at = now() where id = any($1)', [[admin, member]]);
  const store = {
    ...createSupabaseStore({ rpc: (name, args) => db.rpc(name, args), storage: { from: () => ({}) } }, { avatarBucket: 'avatars' }),
    getAdmin: async (id) => (id === admin ? { id, displayName: 'Nadia', avatarUrl: null } : null),
  };
  const app = createApp({ store, notify, verifyToken: async (id) => ({ id, email: null }) });
  const call = (method, path, body, as = admin) => {
    const r = request(app)[method](`/api/v1${path}`).set('Authorization', `Bearer ${as}`);
    return body ? r.send(body) : r;
  };
  return {
    app, admin, member, sent: notify.sent,
    call,
    send: (body, as) => call('post', '/admin/announcements', body, as),
    withdraw: (id, as) => call('post', `/admin/announcements/${id}/withdrawal`, undefined, as),
    list: async (page = 1) => (await call('get', `/admin/announcements?page=${page}`).expect(200)).body,
    seen: async () => (await call('get', '/announcements', undefined, member).expect(200)).body.announcements,
    log: () => db.query('select admin_id, action, details from admin_audit_log order by id'),
  };
}

const note = (overrides = {}) => ({
  id: randomUUID(),
  title: 'Maintenance tonight',
  body: 'Matching is off from 11 pm to midnight.',
  ...overrides,
});

test('An announcement reaches every member, without saying who wrote it', async () => {
  const { send, seen, list, sent, log, admin, call, member } = await fixture();
  assert.deepEqual(await seen(), []);

  const first = note({ title: '  Maintenance tonight ' });
  const res = await send(first).expect(201);
  assert.deepEqual(res.body, { sent: true });
  const second = note({ title: 'New lessons' });
  await send(second).expect(201);

  const [newest, older] = await seen();
  assert.equal(newest.title, 'New lessons');
  assert.deepEqual(Object.keys(older).sort(), ['body', 'id', 'sentAt', 'title']);
  assert.equal(older.title, 'Maintenance tonight');
  const raw = await call('get', '/announcements', undefined, member);
  assert.equal(raw.headers['cache-control'], 'private, no-store');
  assert.ok(!raw.text.includes('Nadia') && !raw.text.includes(admin));

  assert.deepEqual(sent.map(([name, a]) => [name, a.id]), [['announcementSent', first.id], ['announcementSent', second.id]]);
  assert.deepEqual((await log()).map((e) => [e.admin_id, e.action, e.details]), [
    [admin, 'announcement_sent', { announcementId: first.id, title: 'Maintenance tonight' }],
    [admin, 'announcement_sent', { announcementId: second.id, title: 'New lessons' }],
  ]);
  const { total, members, announcements, page, pageSize } = await list();
  assert.deepEqual([total, members, page, pageSize], [2, 2, 1, 20]);
  assert.deepEqual([announcements[0].by, announcements[0].withdrawnAt], ['Nadia', null]);
});

test('Pressing Send twice sends it once', async () => {
  const { send, seen, sent, log } = await fixture();
  const announcement = note();
  const answers = await Promise.all([send(announcement), send(announcement)]);
  assert.deepEqual(answers.map((r) => r.status).sort(), [200, 201]);
  assert.deepEqual((await send(announcement).expect(200)).body, { sent: false });
  assert.equal((await seen()).length, 1);
  assert.equal(sent.length, 1);
  assert.equal((await log()).length, 1);
});

test('A withdrawn announcement disappears for members and stays in the panel', async () => {
  const { send, withdraw, seen, list, log } = await fixture();
  const [wrong, right] = [note({ title: 'Wrong time' }), note({ title: 'Right time' })];
  await send(wrong).expect(201);
  await send(right).expect(201);
  await withdraw(wrong.id).expect(204);
  assert.deepEqual((await seen()).map((a) => a.title), ['Right time']);

  const row = (await list()).announcements.find((a) => a.id === wrong.id);
  assert.equal(row.withdrawnBy, 'Nadia');
  assert.ok(row.withdrawnAt);
  assert.equal((await log()).at(-1).action, 'announcement_withdrawn');

  const again = await withdraw(wrong.id);
  assert.deepEqual([again.status, again.body.error.code], [409, 'announcement_withdrawn']);
  assert.equal((await withdraw(randomUUID())).body.error.code, 'announcement_not_found');
  assert.equal((await withdraw('nonsense')).status, 404);
  // Sending the same one again does not bring it back.
  await send(wrong).expect(200);
  assert.equal((await seen()).length, 1);
});

test('What is written is checked before anyone sees it', async () => {
  const { send, seen, sent } = await fixture();
  const bad = [
    note({ title: '  ' }),
    note({ title: 'x'.repeat(81) }),
    note({ body: '' }),
    note({ body: 'x'.repeat(1001) }),
    note({ id: 'not-an-id' }),
    note({ audience: 'everyone' }),
  ];
  for (const body of bad) assert.equal((await send(body)).status, 422, JSON.stringify(body).slice(0, 90));
  assert.deepEqual([await seen(), sent.length], [[], 0]);
});

test('Only admins send, list and withdraw', async () => {
  const { app, send, withdraw, call, member, seen } = await fixture();
  const announcement = note();
  assert.equal((await send(announcement, member)).status, 403);
  await send(announcement).expect(201);
  assert.equal((await withdraw(announcement.id, member)).status, 403);
  assert.equal((await call('get', '/admin/announcements', undefined, member)).status, 403);
  assert.equal((await request(app).get('/api/v1/announcements')).status, 401);
  assert.equal((await seen()).length, 1);
});

test('A signed-in app cannot reach the table or the functions around the API', async () => {
  await fixture();
  for (const role of ['anon', 'authenticated']) {
    for (const [name, args] of [
      ['member_announcements', {}],
      ['admin_list_announcements', {}],
      ['admin_send_announcement', { p_admin: randomUUID(), p_id: randomUUID(), p_title: 'a', p_body: 'b' }],
      ['admin_withdraw_announcement', { p_admin: randomUUID(), p_id: randomUUID() }],
    ]) {
      assert.equal((await db.rpc(name, args, role)).error?.code, '42501', `${role} ${name}`);
    }
    const [{ allowed }] = await db.query(`select has_table_privilege($1, 'public.announcements', 'select') as allowed`, [role]);
    assert.equal(allowed, false);
  }
});

test('The notification goes to every phone once, short enough for Firebase', async () => {
  const messages = [];
  const notify = createNotifier({ store: {}, sender: { send: async (m) => { messages.push(m); } } });
  const { send } = await fixture(notify);
  const announcement = note({ title: '公'.repeat(80), body: '告'.repeat(1000) });
  await send(announcement).expect(201);
  await send(announcement).expect(200);
  await notify.settled();
  assert.equal(messages.length, 1);
  const [message] = messages;
  assert.equal(message.topic, 'announcements');
  assert.deepEqual(message.data, { type: 'announcement', announcementId: announcement.id });
  assert.equal([...message.notification.body].length, 200);
  assert.ok(message.notification.body.endsWith('\u2026'));
  assert.equal(message.android.ttl, '259200s');
  assert.ok(Buffer.byteLength(JSON.stringify(message)) < 4000);
});

test('The migration can be run again', async () => {
  const { send, seen } = await fixture();
  await send(note()).expect(201);
  const { readFileSync } = await import('node:fs');
  await db.script(readFileSync(new URL('../../supabase/migrations/0013_announcements.sql', import.meta.url), 'utf8'));
  assert.equal((await seen()).length, 1);
});
