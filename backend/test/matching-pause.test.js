import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { PAUSED_MESSAGE } from '../src/matching.js';
import { createSealer } from '../src/sealer.js';
import { matchQueueStore } from '../src/store/match-queue.js';
import { createSupabaseStore, databaseError } from '../src/store/supabase-store.js';
import { testDatabase } from './database.js';

const db = await testDatabase();

/** The real store on the real SQL, with an admin and three members. */
async function fixture() {
  await db.reset();
  await db.query('truncate admin_audit_log');
  await db.query(`update app_settings set matching_paused = false, matching_message = null,
                    matching_changed_by = null, matching_changed_at = null`);
  const admin = randomUUID();
  await db.addMember(admin, 'Nadia');
  const store = {
    ...createSupabaseStore({ rpc: (name, args) => db.rpc(name, args), storage: { from: () => ({}) } }, { avatarBucket: 'avatars' }),
    getAdmin: async (id) => (id === admin ? { id, displayName: 'Nadia', avatarUrl: null } : null),
    getAccountStatus: async () => 'active',
    readLibrary: async () => ({ done: [], words: [], notes: {} }),
    writeLibrary: async () => {},
    getProfile: async (id) => ({
      nickname: id.slice(0, 4), status: 'active', onboardingCompleted: true, interests: [],
      speaks: [{ languageId: 1, name: 'English', level: 'native' }],
      learning: [{ languageId: 2, name: 'Malay', level: 'beginner' }],
      exchangeType: 'any',
    }),
  };
  // Two servers, as online: one is paused by the admin, the other must know.
  const start = () => createApp({
    store, sealer: createSealer('a secret every server has'), watch: { everyMs: 20 },
    verifyToken: async (id) => ({ id, email: null }),
  });
  const apps = [start(), start()];
  let turn = 0;
  const call = (method, path, body, as = admin) => {
    const r = request(apps[turn++ % 2])[method](`/api/v1${path}`).set('Authorization', `Bearer ${as}`);
    return body ? r.send(body) : r;
  };
  const member = async (name) => {
    const id = randomUUID();
    await db.addMember(id, name);
    return {
      id,
      join: () => call('put', '/match', { mode: 'quick' }, id),
      poll: (ticket, since = '') => call('get', `/match/${ticket}?since=${since}`, undefined, id),
      accept: (ticket) => call('put', `/match/${ticket}/accept`, {}, id),
      say: (ticket, text) => call('put', `/match/${ticket}/events`, { type: 'chat', text }, id),
      status: async () => (await call('get', '/match/status', undefined, id).expect(200)).body,
    };
  };
  return {
    apps, admin, call, store,
    a: await member('Aina'), b: await member('Ben'), c: await member('Chen'),
    settings: async () => (await call('get', '/admin/settings/matching').expect(200)).body,
    save: (body, as) => call('put', '/admin/settings/matching', body, as),
    log: () => db.query('select admin_id, action, details from admin_audit_log order by id'),
  };
}

test('While paused nobody starts a match, and everyone reads why', async () => {
  const { a, b, c, save, settings } = await fixture();
  assert.deepEqual(await a.status(), { paused: false, message: null });
  const { body: search } = await a.join().expect(200);
  assert.equal((await settings()).searching, 1);
  const waiting = a.poll(search.ticket, 'searching').then((r) => r.body);

  const { body: saved } = await save({ paused: true, message: '  Back at 3 pm. ' }).expect(200);
  assert.deepEqual([saved.paused, saved.message, saved.searching, saved.calls], [true, 'Back at 3 pm.', 0, 0]);
  assert.equal(saved.changedBy, 'Nadia');

  // The one who was searching hears it at once, not after 35 seconds.
  assert.deepEqual(await waiting, { state: 'paused', message: 'Back at 3 pm.' });
  for (const m of [a, b]) {
    const refused = await m.join();
    assert.deepEqual([refused.status, refused.body.error.code, refused.body.error.message],
      [409, 'matching_paused', 'Back at 3 pm.']);
  }
  assert.deepEqual(await c.status(), { paused: true, message: 'Back at 3 pm.' });

  await save({ paused: false }).expect(200);
  assert.deepEqual(await c.status(), { paused: false, message: null });
  await a.join().expect(200);
  assert.equal((await b.join().expect(200)).body.state, 'found');
});

test('A call goes on while matching is paused, and an invitation can be accepted', async () => {
  const { a, b, save, settings } = await fixture();
  const { body: first } = await a.join().expect(200);
  const { body: second } = await b.join().expect(200);
  assert.equal(second.state, 'found');
  await a.accept(first.ticket).expect(200);

  await save({ paused: true }).expect(200);
  assert.equal((await b.accept(second.ticket).expect(200)).body.state, 'confirmed');
  await a.say(first.ticket, 'Hello').expect(204);
  const { body: heard } = await b.poll(second.ticket);
  assert.deepEqual([heard.state, heard.events.map((e) => e.text)], ['confirmed', ['Hello']]);
  assert.equal((await settings()).calls, 1);
  assert.deepEqual(await a.status(), { paused: true, message: PAUSED_MESSAGE });
});

test('A search is stopped even while its partner is being picked', async () => {
  const { a, b, admin, store } = await fixture();
  const { body: first } = await a.join().expect(200);
  const pair = store.pairMatch;
  store.pairMatch = async (...args) => {
    await store.adminSetMatching({ adminId: admin, paused: true });
    return pair(...args);
  };
  const { body } = await b.join().expect(200);
  assert.deepEqual({ ...body, ticket: typeof body.ticket }, { ticket: 'string', state: 'paused', message: PAUSED_MESSAGE });
  assert.equal((await a.poll(first.ticket, 'searching')).body.state, 'paused');
});

test('Every change is logged once, with the message members saw', async () => {
  const { a, admin, save, settings, log } = await fixture();
  assert.deepEqual(await settings(), {
    paused: false, message: null, changedAt: null, changedBy: null, searching: 0, calls: 0,
    standardMessage: PAUSED_MESSAGE,
  });
  await save({ paused: false }).expect(200);
  assert.deepEqual(await log(), []);

  await a.join().expect(200);
  await save({ paused: true, message: 'Back at 3 pm.' }).expect(200);
  await save({ paused: true, message: 'Back at 3 pm.' }).expect(200);
  await save({ paused: true, message: 'Back at 5 pm.' }).expect(200);
  await save({ paused: true }).expect(200);
  // A message without a pause would never be shown, so it is not kept.
  await save({ paused: false, message: 'Back at 5 pm.' }).expect(200);
  assert.deepEqual((await log()).map((e) => [e.admin_id, e.action, e.details]), [
    [admin, 'matching_paused', { message: 'Back at 3 pm.', stoppedSearches: 1 }],
    [admin, 'matching_message_changed', { message: 'Back at 5 pm.' }],
    [admin, 'matching_message_changed', {}],
    [admin, 'matching_resumed', {}],
  ]);
  assert.equal((await settings()).message, null);
});

test('What an admin sends is checked', async () => {
  const { save, settings } = await fixture();
  for (const body of [{}, { paused: 'yes' }, { paused: true, message: 'x'.repeat(301) }, { paused: true, until: 'noon' }]) {
    assert.equal((await save(body)).status, 422, JSON.stringify(body).slice(0, 60));
  }
  assert.equal((await settings()).paused, false);
  await save({ paused: true, message: '配'.repeat(300) }).expect(200);
});

test('Only admins can pause, and members never see who did', async () => {
  const { apps, a, call, save, settings } = await fixture();
  assert.equal((await save({ paused: true }, a.id)).status, 403);
  assert.equal((await call('get', '/admin/settings/matching', undefined, a.id)).status, 403);
  assert.equal((await request(apps[0]).get('/api/v1/match/status')).status, 401);
  assert.equal((await settings()).paused, false);

  await save({ paused: true }).expect(200);
  const res = await call('get', '/match/status', undefined, a.id);
  assert.deepEqual(Object.keys(res.body).sort(), ['message', 'paused']);
  assert.equal(res.headers['cache-control'], 'no-store');

  for (const role of ['anon', 'authenticated']) {
    for (const [name, args] of [
      ['matching_status', {}],
      ['admin_matching', {}],
      ['admin_set_matching', { p_admin: randomUUID(), p_paused: false, p_message: null }],
    ]) {
      assert.equal((await db.rpc(name, args, role)).error?.code, '42501', `${role} ${name}`);
    }
    const [{ allowed }] = await db.query(`select has_table_privilege($1, 'public.app_settings', 'select') as allowed`, [role]);
    assert.equal(allowed, false);
  }
});

test('Matching works as before until the migration has been run', async (t) => {
  t.mock.method(console, 'error', () => {});
  const missing = { data: null, error: { code: 'PGRST202', message: 'Could not find the function' } };
  const store = matchQueueStore({ rpc: async () => missing }, (error) => { throw databaseError(error); });
  assert.deepEqual(await store.matchingStatus(), { paused: false, message: null });
});

test('No function changes a table without saying which rows', async () => {
  // Supabase refuses that when the API calls it. The test database does not.
  const functions = await db.query(
    `select proname, prosrc from pg_proc where pronamespace = 'public'::regnamespace`);
  const statements = functions.flatMap(({ proname, prosrc }) => {
    const sql = prosrc.replace(/--.*$/gm, '');
    return [...sql.matchAll(/\b(?:update\s+public\.|delete\s+from\s)[^;]*/gi)].map(([s]) => [proname, s]);
  });
  assert.ok(statements.length > 20, `only ${statements.length} found`);
  assert.deepEqual(statements.filter(([, s]) => !/\bwhere\b/i.test(s)), []);
});

test('The migration can be run again without ending a pause', async () => {
  const { a, save } = await fixture();
  await save({ paused: true, message: 'Back at 3 pm.' }).expect(200);
  await db.script(readFileSync(new URL('../../supabase/migrations/0017_matching_pause.sql', import.meta.url), 'utf8'));
  assert.deepEqual(await a.status(), { paused: true, message: 'Back at 3 pm.' });
  assert.equal((await db.query('select 1 from app_settings')).length, 1);
});
