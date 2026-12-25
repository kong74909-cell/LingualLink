import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import test, { before } from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { createSupabaseStore } from '../src/store/supabase-store.js';
import { testDatabase } from './database.js';

const db = await testDatabase();
const admin = randomUUID();

/** The admin API on the real SQL. */
function panel(rpc = (name, args) => db.rpc(name, args)) {
  const app = createApp({
    store: {
      ...createSupabaseStore({ rpc, storage: { from: () => ({}) } }, { avatarBucket: 'avatars' }),
      getAdmin: async (id) => (id === admin ? { id, displayName: 'Nadia', avatarUrl: null } : null),
      getReportParties: async () => null,
    },
    verifyToken: async (id) => ({ id, email: null }),
  });
  return (path) => request(app).get(`/api/v1/admin${path}`).set('Authorization', `Bearer ${admin}`);
}

const get = async (path) => (await panel()(path).expect(200)).body;
const names = (list) => list.map((x) => (x.user ?? x).displayName);
const people = {};
const day = (n) => new Date(Date.UTC(2026, 10, n)).toISOString();

before(async () => {
  // In the order they joined. The last one never gave a name.
  const joined = [[admin, 'Nadia'], ...['Hana', 'aina', 'Wei', 'Sam', ''].map((name) => [randomUUID(), name])];
  for (const [i, [id, name]] of joined.entries()) {
    await db.addMember(id, name);
    await db.query('update profiles set created_at = $2, display_name = $3 where id = $1', [id, day(i + 1), name]);
    people[name] = id;
  }
  await db.query(`update profiles set role = 'admin' where id = $1`, [admin]);

  // Against, reason, priority, status, received.
  for (const [who, reason, priority, status, n] of [
    ['Sam', 'spam', 'low', 'open', 10],
    ['Sam', 'other', 'high', 'reviewing', 11],
    ['Wei', 'promotion', 'medium', 'open', 12],
    ['Hana', 'harassment', 'high', 'open', 13],
    ['Hana', 'underage', 'high', 'dismissed', 14],
  ]) {
    await db.query(
      `insert into reports (reporter_id, reported_id, reason, priority, status, created_at)
       values ($1, $2, $3, $4, $5, $6)`, [people.aina, people[who], reason, priority, status, day(n)]);
  }
  for (const who of ['aina', 'aina', 'Wei']) {
    await db.query(
      `insert into account_warnings (id, user_id, reason, message) values ($1, $2, 'spam', 'Please stop.')`,
      [randomUUID(), people[who]]);
  }

  // Who, reason, duration, from, until, lifted, and the appeal: sent and status.
  for (const [who, reason, duration, from, ends, lifted, sent, status] of [
    ['Sam', 'spam', '24h', day(3), day(4), null, day(3), 'rejected'],
    ['Sam', 'harassment', 'permanent', day(15), null, null, day(18), 'pending'],
    ['Wei', 'other', '30d', day(16), '2099-01-01', null, day(17), 'pending'],
    ['Hana', 'promotion', '7d', day(17), day(24), day(19), null, null],
  ]) {
    const [{ id }] = await db.query(
      `insert into account_sanctions (user_id, reason, duration, created_at, ends_at, lifted_at)
       values ($1, $2, $3, $4, $5, $6) returning id`, [people[who], reason, duration, from, ends, lifted]);
    if (sent) {
      await db.query(
        `insert into suspension_appeals (user_id, sanction_id, message, status, created_at, reviewed_at)
         values ($1, $2, 'Please look again.', $3, $4, $5)`,
        [people[who], id, status, sent, status === 'pending' ? null : day(20)]);
    }
  }
  await db.query(`update profiles set status = 'suspended' where id = $1`, [people.Sam]);
});

test('Members are sorted by any column, and by the newest without one', async () => {
  const by = async (query) => names((await get(`/users?${query}`)).users);
  assert.deepEqual(await by(''), ['', 'Sam', 'Wei', 'aina', 'Hana', 'Nadia']);
  // Capitals do not matter, and someone without a name comes last both ways.
  assert.deepEqual(await by('sort=name'), ['aina', 'Hana', 'Nadia', 'Sam', 'Wei', '']);
  assert.deepEqual(await by('sort=name&dir=desc'), ['Wei', 'Sam', 'Nadia', 'Hana', 'aina', '']);
  assert.deepEqual(await by('sort=joined&dir=asc'), ['Nadia', 'Hana', 'aina', 'Wei', 'Sam', '']);
  assert.equal((await by('sort=role'))[0], 'Nadia');
  assert.equal((await by('sort=status&dir=desc'))[0], 'Sam');
  // Only open reports count. Equal rows keep the usual order: newest first.
  assert.deepEqual(await by('sort=reports&dir=desc'), ['Sam', 'Wei', 'Hana', '', 'aina', 'Nadia']);
  assert.deepEqual(await by('sort=warnings&dir=desc'), ['aina', 'Wei', '', 'Sam', 'Hana', 'Nadia']);
  // Together with a filter.
  assert.deepEqual(await by('filter=active&sort=name'), ['aina', 'Hana', 'Nadia', 'Wei', '']);
});

test('Sorting goes over all pages, not only the one on screen', async () => {
  const extra = Array.from({ length: 30 }, (_, i) => [randomUUID(), `Page ${String(i).padStart(2, '0')}`]);
  for (const [id, name] of extra) await db.addMember(id, name);
  const first = await get('/users?q=page&sort=name&dir=desc');
  const second = await get('/users?q=page&sort=name&dir=desc&page=2');
  assert.equal(first.total, 30);
  assert.deepEqual([...names(first.users), ...names(second.users)], extra.map(([, name]) => name).reverse());
  for (const [id] of extra) await db.query('delete from auth.users where id = $1', [id]);
});

test('Reports are sorted by any column, and by urgency without one', async () => {
  const by = async (query) => (await get(`/reports?${query}`)).reports.map((r) => r.reason);
  assert.deepEqual(await by(''), ['other', 'harassment', 'promotion', 'spam']);
  // By the names in the panel: Harassment, Off-topic promotion, Other, Spam, Under 18.
  assert.deepEqual(await by('status=all&sort=reason'), ['harassment', 'promotion', 'other', 'spam', 'underage']);
  assert.deepEqual(await by('sort=priority'), ['spam', 'promotion', 'other', 'harassment']);
  assert.deepEqual(await by('sort=received&dir=desc'), ['harassment', 'promotion', 'other', 'spam']);
  assert.deepEqual((await by('status=all&sort=status&dir=desc')).slice(0, 2), ['underage', 'other']);
});

test('Suspensions are sorted by any column, and by the newest without one', async () => {
  const by = async (query) => (await get(`/suspensions?${query}`)).sanctions.map((s) => s.duration);
  assert.deepEqual(await by(''), ['7d', '30d', 'permanent', '24h']);
  assert.deepEqual(await by('sort=duration'), ['24h', '7d', '30d', 'permanent']);
  assert.deepEqual(await by('sort=suspended'), ['24h', 'permanent', '30d', '7d']);
  // A lifted one ended on the day it was lifted; a permanent one never does.
  assert.deepEqual(await by('sort=ends'), ['24h', '7d', '30d', 'permanent']);
  assert.deepEqual(await by('sort=ends&dir=desc'), ['permanent', '30d', '7d', '24h']);
  assert.deepEqual(await by('sort=name'), ['7d', 'permanent', '24h', '30d']);
  assert.deepEqual(await by('sort=reason'), ['permanent', '7d', '30d', '24h']);
  assert.deepEqual(await by('sort=status'), ['30d', 'permanent', '24h', '7d']);
});

test('Appeals are sorted by any column, and by the longest wait without one', async () => {
  const by = async (query) => (await get(`/appeals?${query}`)).appeals.map((a) => a.reason);
  assert.deepEqual(await by(''), ['other', 'harassment']);
  assert.deepEqual(await by('sort=sent&dir=desc'), ['harassment', 'other']);
  assert.deepEqual(await by('filter=all&sort=name'), ['spam', 'harassment', 'other']);
  assert.deepEqual(await by('filter=all&sort=reason'), ['harassment', 'other', 'spam']);
  assert.deepEqual(await by('filter=all&sort=duration&dir=desc'), ['harassment', 'other', 'spam']);
  assert.deepEqual(await by('filter=all&sort=suspended'), ['spam', 'harassment', 'other']);
  assert.equal((await by('filter=all&sort=earlier&dir=desc'))[0], 'harassment');
  assert.equal((await by('filter=all&sort=status&dir=desc'))[0], 'spam');
});

test('Only the columns of a list can be sorted', async () => {
  const call = panel();
  for (const bad of ['/users?sort=email', '/users?sort=name&dir=up', '/reports?sort=name', '/suspensions?sort=sent', '/appeals?sort=x']) {
    assert.equal((await call(bad)).status, 422, bad);
  }
});

test('Before 0019 has been run the lists work, and sorting names the missing update', async () => {
  const old = panel(async (name, args) =>
    'p_sort' in args
      ? { data: null, error: { code: 'PGRST202', message: `Could not find the function public.${name}` } }
      : db.rpc(name, args));
  const quiet = console.error;
  console.error = () => {};
  try {
    for (const list of ['/users', '/reports', '/suspensions', '/appeals']) {
      assert.equal((await old(list)).status, 200, list);
      const sorted = await old(`${list}?sort=status`);
      assert.equal(sorted.status, 503, list);
      assert.equal(sorted.body.error.code, 'database_outdated');
    }
  } finally {
    console.error = quiet;
  }
});

test('Two log entries of one action are in the order they happened', async () => {
  const [{ id: report }] = await db.query(`select id from reports where reason = 'promotion'`);
  await db.rpc('admin_warn', {
    p_admin: admin, p_user: people.Wei, p_id: randomUUID(), p_reason: 'promotion', p_message: 'Please stop.', p_report: report,
  });
  const log = await db.query('select id, action, created_at from admin_audit_log order by id');
  assert.deepEqual(log.map((l) => l.action), ['warn', 'report_resolved']);
  assert.deepEqual(log[0].created_at, log[1].created_at);

  // Newest first on the Overview, oldest first in the report's history.
  assert.deepEqual((await get('/overview')).activity.map((a) => a.action), ['report_resolved', 'warn']);
  assert.deepEqual((await get(`/reports/${report}`)).history.map((h) => h.action), ['warn', 'report_resolved']);
});

test('The file that first made the lists can be run again, and so can 0019', async () => {
  for (const file of ['0004_admin.sql', '0019_admin_lists.sql']) {
    await db.script(await readFile(new URL(`../../supabase/migrations/${file}`, import.meta.url), 'utf8'));
    for (const list of ['/users', '/reports', '/suspensions', '/appeals']) {
      await get(list);
      await get(`${list}?sort=status`);
    }
  }
});
