import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { learningStats } from '../src/course.js';
import { statistics } from '../src/statistics.js';
import { progressStore } from '../src/store/progress.js';
import { createSupabaseStore } from '../src/store/supabase-store.js';
import { testDatabase, unsharedLibrary } from './database.js';

const db = await testDatabase();
await db.script(readFileSync(new URL('../../supabase/seed.sql', import.meta.url), 'utf8'));
const [{ course: COURSE_LESSONS }] = await db.query('select count(*)::int * 4 as course from course_units');

const DAY = 86_400_000;
const MALAYSIA = 480;
/** "2026-12-23" for the admin in Malaysia, `ago` days back. */
const dayOf = (ago = 0) => new Date(Date.now() + MALAYSIA * 60_000 - ago * DAY).toISOString().slice(0, 10);
/** Shortly after midnight in Malaysia that day, which is still the day before in UTC. */
const justAfterMidnight = (ago) => new Date(Date.parse(`${dayOf(ago)}T00:05:00Z`) - MALAYSIA * 60_000);

/** The real store on the real SQL. `books` are the members' learning files. */
async function fixture() {
  await db.reset();
  await db.query('truncate auth.users cascade');
  const books = new Map();
  const unreadable = new Set();
  const store = {
    ...createSupabaseStore({ rpc: (name, args) => db.rpc(name, args), storage: { from: () => ({}) } }, { avatarBucket: 'avatars' }),
    getAdmin: async (id) => (id === admin ? { id, displayName: 'Nadia', avatarUrl: null } : null),
    async readLibrary(id) {
      if (unreadable.has(id)) throw new Error('storage is down');
      return structuredClone(books.get(id) ?? { words: [], done: [], notes: {} });
    },
    async writeLibrary(id, book) { books.set(id, book); },
    ...unsharedLibrary,
  };

  async function member(name, { ago = 200, onboarded = true, learning = [] } = {}) {
    const id = randomUUID();
    await db.addMember(id, name);
    await db.query(
      'update profiles set created_at = $2, onboarding_completed_at = $3 where id = $1',
      [id, justAfterMidnight(ago), onboarded ? new Date() : null]);
    for (const code of learning) {
      await db.query(
        `insert into user_languages (user_id, language_id, kind, level_code)
         select $1, l.id, 'learning', 'beginner' from languages l where l.code = $2`, [id, code]);
    }
    return id;
  }
  const admin = await member('Nadia', { onboarded: false });
  const call = (a, b, ago) => db.query(
    `insert into practice_sessions (id, user_a, user_b, exchange_type, started_at) values ($1, $2, $3, 'fellow', $4)`,
    [randomUUID(), a, b, justAfterMidnight(ago)]);

  const app = createApp({ store, verifyToken: async (id) => ({ id, email: null }) });
  const get = (query = '', id = admin) =>
    request(app).get(`/api/v1/admin/statistics${query}`).set('Authorization', `Bearer ${id}`);
  return {
    store, books, unreadable, member, call, get,
    numbers: async (days = 7) => (await get(`?days=${days}&offset=${MALAYSIA}`).expect(200)).body,
  };
}

const series = (days, byAgo) => Array.from({ length: days }, (_, i) => byAgo[days - 1 - i] ?? 0);

test('Members, calls and lessons are counted on the admin\'s own days', async () => {
  const { store, member, call, numbers } = await fixture();
  const ana = await member('Ana', { ago: 0 });
  const ben = await member('Ben', { ago: 2 });
  await member('Cho', { ago: 6 });
  await member('Dan', { ago: 7 });
  await member('Eva', { ago: 13 });
  await member('Fay', { ago: 14 });
  await call(ana, ben, 0);
  await call(ana, ben, 0);
  await call(ben, ana, 6);
  await call(ana, ben, 8);
  await store.saveLearningStats(ana, { lessons: { ja: 5 }, days: { [dayOf(0)]: 2, [dayOf(6)]: 1, [dayOf(7)]: 4, [dayOf(30)]: 9 } });
  await store.saveLearningStats(ben, { lessons: { ja: 1 }, days: { [dayOf(0)]: 1 } });

  const week = await numbers(7);
  assert.deepEqual(week.days, series(7, {}).map((_, i) => dayOf(6 - i)));
  assert.deepEqual(week.members, { total: 7, previous: 2, series: series(7, { 0: 1, 2: 1, 6: 1 }) });
  assert.deepEqual(week.calls, { live: 0, searching: 0, previous: 1, series: series(7, { 0: 2, 6: 1 }) });
  assert.deepEqual(week.lessons, { previous: 4, series: series(7, { 0: 3, 6: 1 }) });

  const month = await numbers(30);
  assert.equal(month.days.length, 30);
  assert.equal(month.members.series.reduce((a, b) => a + b), 6);
  // Thirty days ago belongs to the days before.
  assert.deepEqual([month.lessons.series[29], month.lessons.series[22], month.lessons.previous], [3, 4, 9]);
  assert.equal((await numbers(84)).days.length, 84);
});

test('Active members had a call or finished a lesson, and count once', async () => {
  const { store, member, call, numbers } = await fixture();
  const [ana, ben, cho] = [await member('Ana'), await member('Ben'), await member('Cho')];
  await member('Dan');
  assert.deepEqual((await numbers()).active, { count: 0, previous: 0 });
  await call(ana, ben, 1);
  await call(ana, ben, 2);
  await store.saveLearningStats(ana, { lessons: { ja: 1 }, days: { [dayOf(1)]: 1 } });
  await store.saveLearningStats(cho, { lessons: { ja: 1 }, days: { [dayOf(9)]: 1 } });
  assert.deepEqual((await numbers()).active, { count: 2, previous: 1 });
});

test('Calls going on now and people searching are counted while their app is there', async () => {
  const { member, numbers } = await fixture();
  const match = randomUUID();
  await db.query(`insert into live_matches (id, plan) values ($1, '{}')`, [match]);
  const ticket = (id, state, matchId, seconds) => db.query(
    `insert into match_tickets (user_id, ticket, state, match_id, entry, target_id, speaks, expires_at)
     values ($1, $2, $3, $4, '{}', 1, '{}', now() + $5 * interval '1 second')`, [id, randomUUID(), state, matchId, seconds]);
  await ticket(await member('Ana'), 'confirmed', match, 30);
  await ticket(await member('Ben'), 'confirmed', match, 30);
  await ticket(await member('Cho'), 'searching', null, 30);
  await ticket(await member('Dan'), 'searching', null, -5);
  const { calls } = await numbers();
  assert.deepEqual([calls.live, calls.searching], [1, 1]);
});

test('Languages are ranked by learners, and each course shows how far they are', async () => {
  const { store, member, numbers } = await fixture();
  const ana = await member('Ana', { learning: ['ja', 'ms'] });
  const ben = await member('Ben', { learning: ['ja', 'ko'] });
  await member('Cho', { learning: ['ja', 'ms'] });
  await store.saveLearningStats(ana, { lessons: { ja: 10, zh: 3 }, days: {} });
  // Lessons of a unit that has since been removed never make more than a whole course.
  await store.saveLearningStats(ben, { lessons: { ja: COURSE_LESSONS + 5 }, days: {} });

  const { languages, completion } = await numbers();
  assert.deepEqual(languages, [
    { name: 'Japanese', learners: 3 }, { name: 'Malay', learners: 2 }, { name: 'Korean', learners: 1 },
  ]);
  assert.deepEqual(completion, {
    lessons: COURSE_LESSONS,
    // Korean has no course. Mandarin is no longer learned by anyone.
    courses: [
      { name: 'Japanese', learners: 3, finished: COURSE_LESSONS + 10 },
      { name: 'Malay', learners: 2, finished: 0 },
    ],
  });
});

test('Members who learned before 0011 are counted once from their file', async () => {
  const { store, books, unreadable, member, numbers } = await fixture();
  const ana = await member('Ana', { learning: ['ja'] });
  const ben = await member('Ben', { learning: ['ja'] });
  await member('New', { onboarded: false });
  books.set(ana, { lessons: { 'ja:hello:1': 3, 'ja:hello:2': 1 }, study: { [dayOf(1)]: { xp: 30, lessons: 2, perfect: 1 } } });
  unreadable.add(ben);

  const first = await numbers();
  assert.equal(first.uncounted, 1);
  assert.equal(first.lessons.series.at(-2), 2);
  assert.equal(first.completion.courses[0].finished, 2);

  unreadable.delete(ben);
  assert.equal((await numbers()).uncounted, 0);
  // Already counted, so the file is not opened again.
  unreadable.add(ana);
  assert.equal((await numbers()).uncounted, 0);

  // A lesson finished while an older copy of the file was being counted wins.
  await store.saveLearningStats(ana, { lessons: { ja: 3 }, days: {} });
  await store.saveLearningStats(ana, { lessons: { ja: 2 }, days: {} }, { onlyNew: true });
  assert.equal((await numbers()).completion.courses[0].finished, 3);
});

test('Counting many older members stops in time and is shared by admins', async () => {
  let clock = 0;
  let reads = 0;
  const waiting = Array.from({ length: 120 }, (_, i) => `m${i}`);
  const store = {
    async listMissingStats(limit) { return { total: waiting.length, members: waiting.slice(0, limit) }; },
    async readLibrary() { reads += 1; clock += 100; return {}; },
    async saveLearningStats(id) { waiting.splice(waiting.indexOf(id), 1); },
    async adminStatistics() { return {}; },
  };
  const count = statistics(store, { catchUpMs: 5000, now: () => clock });
  const [a, b] = await Promise.all([count({ days: 7, offset: 0 }), count({ days: 30, offset: 0 })]);
  assert.deepEqual([a.uncounted, b.uncounted, reads], [70, 70, 50]);
  assert.equal((await count({ days: 7, offset: 0 })).uncounted, 20);
  assert.equal((await count({ days: 7, offset: 0 })).uncounted, 0);
});

test('Only lesson counts leave the learning file', () => {
  assert.deepEqual(learningStats({}), { lessons: {}, days: {} });
  assert.deepEqual(
    learningStats({
      words: [{ term: 'secret' }], notes: { 'ja:food': 'private' }, history: [{ partner: 'Ben' }],
      lessons: { 'ja:hello:1': 3, 'ja:hello:2': 1, 'ms:food:4': 2, 'xx:old:1': 1 },
      study: { '2026-12-02': { xp: 15, lessons: 1 }, '2026-12-01': { xp: 40, lessons: 3 }, '2026-12-03': { xp: 2, lessons: 0 } },
    }),
    { lessons: { ja: 2, ms: 1 }, days: { '2026-12-01': 3, '2026-12-02': 1 } },
  );
  const study = Object.fromEntries(Array.from({ length: 250 }, (_, i) => [dayOf(i), { lessons: 1 }]));
  const kept = Object.keys(learningStats({ study }).days);
  assert.deepEqual([kept.length, kept.at(-1), kept[0]], [200, dayOf(0), dayOf(199)]);
});

test('A finished lesson is counted at once, and learning works without the table', async () => {
  const counted = [];
  let broken = false;
  let file = {};
  const progress = progressStore({
    ...unsharedLibrary,
    async readLibrary() { return structuredClone(file); },
    async writeLibrary(_id, book) { file = book; },
    async saveLearningStats(id, stats) {
      if (broken) throw new Error('0011 has not been run');
      counted.push([id, stats]);
    },
  });
  const finish = (lesson) => progress.change('ana', (book) => {
    (book.lessons ??= {})[lesson] = 3;
    ((book.study ??= {})['2026-12-23'] ??= { lessons: 0 }).lessons += 1;
  });
  await finish('ja:hello:1');
  assert.deepEqual(counted, [['ana', { lessons: { ja: 1 }, days: { '2026-12-23': 1 } }]]);
  // Notes and words change nothing that is counted.
  await progress.change('ana', (book) => { book.notes = { 'ja:food': 'x' }; });
  assert.equal(counted.length, 1);

  broken = true;
  await finish('ja:hello:2');
  assert.equal(Object.keys(file.lessons).length, 2);
  broken = false;
  await finish('ja:hello:3');
  assert.deepEqual(counted.at(-1)[1], { lessons: { ja: 3 }, days: { '2026-12-23': 3 } });
});

test('Statistics are for admins only, hold no one\'s identity, and check the range', async () => {
  const { store, member, call, get, numbers } = await fixture();
  const [ana, ben] = [await member('Ana', { learning: ['ja'] }), await member('Ben')];
  await call(ana, ben, 1);
  await store.saveLearningStats(ana, { lessons: { ja: 1 }, days: { [dayOf(1)]: 1 } });
  await get('', ana).expect(403);
  const text = JSON.stringify(await numbers());
  for (const secret of [ana, ben, 'Ana', 'Ben']) assert.ok(!text.includes(secret));
  for (const bad of ['?days=8', '?days=all', '?offset=900', '?offset=1.5']) {
    assert.ok([400, 422].includes((await get(bad)).status), bad);
  }
  assert.equal((await get().expect(200)).body.days.length, 30);

  for (const role of ['anon', 'authenticated']) {
    const calls = [
      ['learning_stats_save', { p_user: ana, p_lessons: {}, p_days: {} }],
      ['learning_stats_missing', {}],
      ['admin_statistics', { p_days: 7, p_offset: 0, p_codes: ['ja'], p_per_unit: 4 }],
    ];
    for (const [name, args] of calls) assert.equal((await db.rpc(name, args, role)).error?.code, '42501', name);
  }
  const [{ open }] = await db.query(
    `select has_table_privilege('anon', 'learning_stats', 'select') or has_table_privilege('authenticated', 'learning_stats', 'select') as open`);
  assert.equal(open, false);
});
