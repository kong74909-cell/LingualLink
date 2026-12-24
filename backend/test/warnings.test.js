import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { createNotifier } from '../src/notifications.js';
import { createSupabaseStore } from '../src/store/supabase-store.js';
import { testDatabase } from './database.js';
import { recordingNotifier } from './helpers.js';

const db = await testDatabase();

/** The real store on the real SQL: an admin, a reporter and a reported member. */
async function fixture({ notify = recordingNotifier(), rpc = (name, args) => db.rpc(name, args) } = {}) {
  await db.query('truncate account_warnings, account_sanctions, admin_audit_log, reports cascade');
  const [admin, aina, sam] = [randomUUID(), randomUUID(), randomUUID()];
  await db.addMember(admin, 'Nadia');
  await db.addMember(aina, 'Aina');
  await db.addMember(sam, 'Sam');
  await db.query(`update profiles set role = 'admin' where id = $1`, [admin]);

  const store = {
    ...createSupabaseStore({ rpc, storage: { from: () => ({}) } }, { avatarBucket: 'avatars' }),
    getAdmin: async (id) => (id === admin ? { id, displayName: 'Nadia', avatarUrl: null } : null),
    async getReportParties(id) {
      const [r] = await db.query('select reporter_id, status from reports where id = $1', [id]);
      return r ? { reporterId: r.reporter_id, status: r.status } : null;
    },
    listPushTokens: async () => ['token'],
  };
  const app = createApp({ store, notify, verifyToken: async (id) => ({ id, email: null }) });
  const call = (method, path, body, as = admin) => {
    const r = request(app)[method](`/api/v1${path}`).set('Authorization', `Bearer ${as}`);
    return body ? r.send(body) : r;
  };
  return {
    app, call, admin, aina, sam, sent: notify.sent,
    async report(reported = sam, reporter = aina) {
      const [{ id }] = await db.query(
        `insert into reports (reporter_id, reported_id, reason, priority)
         values ($1, $2, 'harassment', 'high') returning id`,
        [reporter, reported],
      );
      return id;
    },
    warn: (body = {}, member = sam, as = admin) =>
      call('post', `/admin/users/${member}/warnings`, {
        id: randomUUID(), reason: 'spam', message: 'You sent the same link in three calls.', ...body,
      }, as),
    waiting: async (as = sam) => (await call('get', '/users/me/warnings', undefined, as).expect(200)).body.warnings,
    confirm: (id, as = sam) => call('post', `/users/me/warnings/${id}/acknowledgement`, undefined, as),
    history: async (member = sam) => (await call('get', `/admin/users/${member}`).expect(200)).body.warnings,
    log: () => db.query('select action, admin_id, target_user_id, report_id, details from admin_audit_log order by id'),
  };
}

test('A warned member sees it until they confirm it, and never who wrote it', async () => {
  const { warn, waiting, confirm, history, call, sent, admin, sam, aina, log } = await fixture();
  assert.deepEqual(await waiting(), []);
  assert.deepEqual(await history(), []);

  const id = randomUUID();
  const res = await warn({ id, message: '  Please stop sending links. ' });
  assert.deepEqual([res.status, res.body], [201, { sent: true }]);
  const shown = await call('get', '/users/me/warnings', undefined, sam).expect(200);
  assert.equal(shown.headers['cache-control'], 'private, no-store');
  const [{ sentAt, ...warning }] = shown.body.warnings;
  assert.deepEqual(warning, { id, reason: 'spam', message: 'Please stop sending links.' });
  assert.ok(Date.now() - new Date(sentAt) < 60_000);
  assert.ok(!shown.text.includes('Nadia') && !shown.text.includes(admin));
  assert.deepEqual(await waiting(aina), []);
  assert.deepEqual(sent, [['memberWarned', sam]]);

  const [before] = await history();
  assert.deepEqual([before.by, before.message, before.acknowledgedAt], ['Nadia', 'Please stop sending links.', null]);
  await confirm(id).expect(204);
  assert.deepEqual(await waiting(), []);
  const [after] = await history();
  assert.ok(after.acknowledgedAt);
  // Pressed twice, or sent again after a lost answer: the first time counts.
  await confirm(id).expect(204);
  assert.equal((await history())[0].acknowledgedAt, after.acknowledgedAt);

  const [entry] = await log();
  assert.deepEqual([entry.action, entry.admin_id, entry.target_user_id, entry.details], [
    'warn', admin, sam, { warningId: id, reason: 'spam' },
  ]);
});

test('Nobody confirms the warning of someone else', async () => {
  const { warn, waiting, confirm, aina } = await fixture();
  const id = randomUUID();
  await warn({ id }).expect(201);
  const other = await confirm(id, aina);
  assert.deepEqual([other.status, other.body.error.code], [404, 'warning_not_found']);
  assert.equal((await confirm('not-an-id')).status, 404);
  assert.equal((await waiting()).length, 1);
});

test('Pressing Send twice warns once; two warnings show the oldest first', async () => {
  const { warn, waiting, sent, history, log } = await fixture();
  const body = { id: randomUUID(), message: 'First' };
  const results = await Promise.all([warn(body), warn(body)]);
  assert.deepEqual(results.map((r) => r.status).sort(), [200, 201]);
  assert.equal(sent.length, 1);
  assert.equal((await log()).length, 1);

  await warn({ message: 'Second' }).expect(201);
  assert.deepEqual((await waiting()).map((w) => w.message), ['First', 'Second']);
  assert.deepEqual((await history()).map((w) => w.message), ['Second', 'First']);
});

test('Warning from a report settles it and tells the reporter', async () => {
  const { warn, report, call, sent, sam, aina, history, log } = await fixture();
  const reportId = await report();
  const before = (await call('get', `/admin/reports/${reportId}`).expect(200)).body;
  assert.equal(before.reported.warnings, 0);

  await warn({ reportId, reason: 'harassment' }).expect(201);
  assert.deepEqual(sent, [['memberWarned', sam], ['reportReviewed', aina]]);
  const after = (await call('get', `/admin/reports/${reportId}`).expect(200)).body;
  assert.deepEqual([after.status, after.resolutionNote, after.reported.warnings], ['resolved', 'Member warned.', 1]);
  // Both happened at the same moment, so the page may list either first.
  assert.deepEqual(after.history.map((h) => h.action).sort(), ['report_resolved', 'warn']);
  assert.equal((await history())[0].reportId, reportId);

  // Already settled: the reporter is not told again and the report stays as it is.
  sent.length = 0;
  await warn({ reportId }).expect(201);
  assert.deepEqual(sent, [['memberWarned', sam]]);
  assert.deepEqual((await log()).map((l) => l.action), ['warn', 'report_resolved', 'warn']);

  // A report about someone else is refused, and nothing is left behind.
  const other = await report(aina, sam);
  const wrong = await warn({ reportId: other });
  assert.deepEqual([wrong.status, wrong.body.error.code], [404, 'report_not_found']);
  assert.equal((await history()).length, 2);
});

test('Admins, suspended members and missing accounts cannot be warned', async () => {
  const { warn, call, admin, aina, sam, sent } = await fixture();
  const code = async (r) => [(await r).status, (await r).body.error?.code];
  assert.deepEqual(await code(warn({}, admin)), [409, 'cannot_warn_self']);
  await db.query(`update profiles set role = 'admin' where id = $1`, [aina]);
  assert.deepEqual(await code(warn({}, aina)), [409, 'cannot_warn_admin']);
  assert.deepEqual(await code(warn({}, randomUUID())), [404, 'user_not_found']);
  await call('post', `/admin/users/${sam}/suspension`, { reason: 'spam', duration: '7d' }).expect(201);
  sent.length = 0;
  assert.deepEqual(await code(warn()), [409, 'cannot_warn_suspended']);
  // Over by itself, so they can use the app and be warned again.
  await db.query(`update profiles set suspended_until = now() - interval '1 minute' where id = $1`, [sam]);
  assert.deepEqual(await code(warn()), [201, undefined]);
  assert.deepEqual(sent, [['memberWarned', sam]]);
});

test('What is written is checked, and only admins can warn', async () => {
  const { warn, waiting, sam, aina } = await fixture();
  for (const body of [
    { message: '   ' }, { message: 'x'.repeat(1001) }, { reason: 'rude' }, { reason: 'underage' },
    { id: 'nope' }, { reportId: 'nope' }, { adminId: sam },
  ]) {
    assert.equal((await warn(body)).status, 422, JSON.stringify(body).slice(0, 60));
  }
  assert.equal((await warn({}, sam, aina)).status, 403);
  assert.deepEqual(await waiting(), []);
});

test('The member list says how often each one was warned', async () => {
  const { warn, call, sam, aina } = await fixture();
  await warn().expect(201);
  await warn().expect(201);
  // Reads auth.users for the emails, which the tests' members have too.
  const { users } = (await call('get', '/admin/users').expect(200)).body;
  const of = (id) => users.find((u) => u.id === id).warnings;
  assert.deepEqual([of(sam), of(aina)], [2, 0]);
  const none = (await call('get', '/admin/users?q=nobody-has-this-name').expect(200)).body;
  assert.deepEqual(none.users, []);
});

test('Before 0014 has been run the member and report pages still work', async () => {
  const missing = { data: null, error: { code: 'PGRST202', message: 'no function' } };
  const { call, warn, report, sam } = await fixture({
    rpc: async (name, args) => (/warn/.test(name) ? missing : db.rpc(name, args)),
  });
  assert.equal((await call('get', `/admin/users/${sam}`).expect(200)).body.warnings, null);
  assert.ok((await call('get', '/admin/users').expect(200)).body.users.every((u) => u.warnings === null));
  assert.equal((await call('get', `/admin/reports/${await report()}`).expect(200)).body.reported.warnings, null);
  const res = await warn();
  assert.deepEqual([res.status, res.body.error.code], [503, 'database_outdated']);
});

test('The notification does not say that it is a warning, or why', async () => {
  const messages = [];
  const store = { listPushTokens: async () => ['token'] };
  const notify = createNotifier({ store, sender: { send: async (m) => { messages.push(m); } } });
  const { warn } = await fixture({ notify });
  await warn({ reason: 'harassment', message: 'You insulted Aina.' }).expect(201);
  await notify.settled();
  assert.equal(messages.length, 1);
  assert.equal(messages[0].token, 'token');
  assert.deepEqual(messages[0].data, { type: 'warning' });
  assert.doesNotMatch(JSON.stringify(messages[0].notification), /warn|harass|insult|Aina/i);
});

test('A signed-in app cannot reach the table or the functions around the API', async () => {
  const { sam, admin } = await fixture();
  const id = randomUUID();
  for (const role of ['anon', 'authenticated']) {
    for (const [name, args] of [
      ['member_warnings', { p_user: sam }],
      ['member_acknowledge_warning', { p_user: sam, p_id: id }],
      ['admin_member_warnings', { p_user: sam }],
      ['admin_warning_counts', { p_users: [sam] }],
      ['admin_warn', { p_admin: admin, p_user: sam, p_id: id, p_reason: 'spam', p_message: 'a' }],
    ]) {
      assert.equal((await db.rpc(name, args, role)).error?.code, '42501', `${role} ${name}`);
    }
    const [{ allowed }] = await db.query(`select has_table_privilege($1, 'public.account_warnings', 'select') as allowed`, [role]);
    assert.equal(allowed, false);
  }
});

test('The migration can be run again', async () => {
  const { warn, waiting } = await fixture();
  await warn().expect(201);
  await db.script(readFileSync(new URL('../../supabase/migrations/0014_warnings.sql', import.meta.url), 'utf8'));
  assert.equal((await waiting()).length, 1);
});
