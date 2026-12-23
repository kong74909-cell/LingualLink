import test from 'node:test';
import assert from 'node:assert/strict';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { addSpoken, COURSE_LANGUAGES, finishLesson, lessonOpen, LESSONS_PER_UNIT } from '../src/course.js';
import { testDatabase, unsharedLibrary } from './database.js';

const UNITS = [
  { id: 'hello', level: 'beginner' },
  { id: 'food', level: 'beginner' },
  { id: 'travel', level: 'intermediate' },
  { id: 'work', level: 'advanced' },
];
const finished = (...units) =>
  Object.fromEntries(units.flatMap((u) => [1, 2, 3, 4].map((n) => [`ja:${u}:${n}`, 1])));

function fixture({ levels = { a: { ja: 'beginner' } } } = {}) {
  const saved = new Map();
  const store = {
    ...unsharedLibrary,
    async getAccountStatus() { return 'active'; },
    async readLibrary(id) { return structuredClone(saved.get(id) ?? { done: [], words: [], notes: {} }); },
    async writeLibrary(id, book) { saved.set(id, book); },
    async listCourseUnits() { return UNITS; },
    async getCourse() { return UNITS.map((u) => ({ ...u, words: [], sentences: [] })); },
    async getLearningLevel(id, code) { return levels[id]?.[code] ?? null; },
    async listUnitWords(unit, code) { return unit === 'food' && code === 'ja' ? ['水', 'お茶', '卵'] : []; },
  };
  const api = request(createApp({ store, verifyToken: async (id) => ({ id }) }));
  let attempts = 0;
  return {
    saved,
    api,
    finish: (lesson, { mistakes = 0, id = 'a', attempt = `attempt${attempts++}`, offset = 0 } = {}) =>
      api.put(`/api/v1/learn?offset=${offset}`).set('Authorization', `Bearer ${id}`)
        .send({ type: 'lesson', lesson, mistakes, attempt }),
    say: (unit, words, id = 'a') =>
      api.put('/api/v1/learn').set('Authorization', `Bearer ${id}`).send({ type: 'spoken', unit, words }),
  };
}

test('lessons open one after another, and each level after the one before it', () => {
  const open = (done, level, unit, n) => lessonOpen(UNITS, done, level, 'ja', unit, n);
  // A beginner starts at the first lesson only.
  assert.equal(open({}, 'beginner', 'hello', 1), true);
  assert.equal(open({}, 'beginner', 'hello', 2), false);
  assert.equal(open({}, 'beginner', 'food', 1), false);
  assert.equal(open({}, 'beginner', 'travel', 1), false);
  assert.equal(open({ 'ja:hello:1': 2 }, 'beginner', 'hello', 2), true);
  assert.equal(open(finished('hello'), 'beginner', 'food', 1), true);
  assert.equal(open(finished('hello'), 'beginner', 'travel', 1), false);
  assert.equal(open(finished('hello', 'food'), 'beginner', 'travel', 1), true);
  // Progress in another language does not count.
  assert.equal(lessonOpen(UNITS, finished('hello'), 'beginner', 'ms', 'food', 1), false);
  // Someone who starts higher may review every lower lesson in any order.
  assert.equal(open({}, 'intermediate', 'food', 3), true);
  assert.equal(open({}, 'intermediate', 'travel', 1), true);
  assert.equal(open({}, 'intermediate', 'travel', 2), false);
  assert.equal(open({}, 'intermediate', 'work', 1), false);
  assert.equal(open({}, 'advanced', 'work', 1), true);
  assert.equal(open({}, 'advanced', 'missing', 1), false);
});

test('a finished lesson gives stars and XP and fills the daily totals', async () => {
  const { finish, saved } = fixture();
  let { body } = await finish('ja:hello:1').expect(200);
  const day = Object.keys(body.study)[0];
  assert.deepEqual(body.lessons, { 'ja:hello:1': 3 });
  assert.deepEqual(body.xp, { ja: 15 });
  assert.deepEqual(body.study[day], { xp: 15, lessons: 1, perfect: 1 });
  assert.equal(body.days[day], 0, 'the day counts towards the streak');

  ({ body } = await finish('ja:hello:2', { mistakes: 2 }).expect(200));
  assert.equal(body.lessons['ja:hello:2'], 2);
  assert.equal(body.xp.ja, 25);
  // Practising again gives a little XP and never lowers the stars.
  ({ body } = await finish('ja:hello:1', { mistakes: 9 }).expect(200));
  assert.equal(body.lessons['ja:hello:1'], 3);
  assert.equal(body.xp.ja, 30);
  await finish('ja:hello:3', { mistakes: 3 }).expect(200);
  ({ body } = await finish('ja:hello:4').expect(200));
  assert.equal(body.lessons['ja:hello:3'], 1);
  assert.equal(body.xp.ja, 65, 'a checkpoint is worth 20, and 5 more without mistakes');
  assert.deepEqual(body.study[day], { xp: 65, lessons: 5, perfect: 2 });
  assert.deepEqual(saved.get('a').words, [], 'the rest of the learning file is kept');
});

test('the same attempt counts once, and locked or foreign lessons are refused', async () => {
  const { finish, saved } = fixture();
  await finish('ja:hello:1', { attempt: 'sametry01' }).expect(200);
  const { body } = await finish('ja:hello:1', { attempt: 'sametry01' }).expect(200);
  assert.equal(body.xp.ja, 15);

  const locked = await finish('ja:food:1').expect(409);
  assert.equal(locked.body.error.code, 'lesson_locked');
  const foreign = await finish('ms:hello:1').expect(409);
  assert.equal(foreign.body.error.code, 'not_learning');
  await finish('ko:hello:1').expect(422);
  await finish('ja:hello:5').expect(422);
  await finish('ja:hello:2', { mistakes: -1 }).expect(422);
  await finish('ja:hello:2', { attempt: 'x' }).expect(422);
  assert.deepEqual(saved.get('a').lessons, { 'ja:hello:1': 3 });
});

test('lessons done offline count once each, even when all of them are sent again', async () => {
  const { finish, saved } = fixture();
  const lessons = ['ja:hello:1', 'ja:hello:2', 'ja:hello:3'];
  for (let round = 0; round < 2; round++) {
    for (const [i, lesson] of lessons.entries()) await finish(lesson, { attempt: `offline0${i}` }).expect(200);
  }
  assert.equal(saved.get('a').xp.ja, 45);
  assert.equal(Object.values(saved.get('a').study)[0].lessons, 3);

  // A file from before several attempts were kept.
  const book = { attempt: 'before01', lessons: { 'ja:hello:1': 3 } };
  const options = { units: UNITS, ownLevel: 'beginner', day: '2026-12-24' };
  finishLesson(book, { lesson: 'ja:hello:1', mistakes: 0, attempt: 'before01' }, options);
  assert.equal(book.xp, undefined);
  finishLesson(book, { lesson: 'ja:hello:2', mistakes: 0, attempt: 'after001' }, options);
  assert.deepEqual(book.attempts, ['before01', 'after001']);
});

test('lessons finished at the same moment are all kept', async () => {
  const { finish } = fixture({ levels: { a: { ja: 'advanced' } } });
  await Promise.all(['hello:1', 'hello:2', 'food:1', 'travel:4'].map((l) => finish(`ja:${l}`).expect(200)));
  const { body } = await finish('ja:work:1').expect(200);
  assert.equal(Object.keys(body.lessons).length, 5);
  assert.equal(body.xp.ja, 15 * 4 + 25);
});

test('the daily totals follow the day on the phone', () => {
  const book = {};
  const options = { units: UNITS, ownLevel: 'beginner' };
  finishLesson(book, { lesson: 'ja:hello:1', mistakes: 0, attempt: 'one' }, { ...options, day: '2026-12-19' });
  finishLesson(book, { lesson: 'ja:hello:2', mistakes: 1, attempt: 'two' }, { ...options, day: '2026-12-20' });
  assert.deepEqual(book.study, {
    '2026-12-19': { xp: 15, lessons: 1, perfect: 1 },
    '2026-12-20': { xp: 10, lessons: 1, perfect: 0 },
  });
});

test('a word said correctly counts once and gives 1 XP', async () => {
  const { say, finish, saved } = fixture();
  let { body } = await say('ja:food', ['卵', '水']).expect(200);
  const day = Object.keys(body.study)[0];
  // In the order of the course, whatever order they were said in.
  assert.deepEqual(body.spoken, { 'ja:food': ['水', '卵'] });
  assert.deepEqual(body.xp, { ja: 2 });
  assert.deepEqual(body.study[day], { xp: 2, lessons: 0, perfect: 0 });
  assert.equal(body.days[day], 0, 'the day counts towards the streak');

  // Sent twice, or said again: no more XP.
  ({ body } = await say('ja:food', ['卵', '水']).expect(200));
  assert.equal(body.xp.ja, 2);
  ({ body } = await say('ja:food', ['水', 'お茶']).expect(200));
  assert.deepEqual(body.spoken, { 'ja:food': ['水', 'お茶', '卵'] });
  assert.equal(body.xp.ja, 3);

  // Lessons add to the same totals, and neither forgets the other.
  ({ body } = await finish('ja:hello:1').expect(200));
  assert.equal(body.xp.ja, 18);
  assert.equal(body.spoken['ja:food'].length, 3);
  assert.deepEqual(body.study[day], { xp: 18, lessons: 1, perfect: 1 });
  assert.deepEqual(saved.get('a').words, [], 'saved cards are not touched');
});

test('only words of the course in a language being learned are recorded', async () => {
  const { say, saved } = fixture();
  assert.equal((await say('ms:food', ['air']).expect(409)).body.error.code, 'not_learning');
  assert.equal((await say('ja:food', ['テレビ']).expect(409)).body.error.code, 'words_changed');
  assert.equal((await say('ja:missing', ['水']).expect(409)).body.error.code, 'words_changed');
  await say('ko:food', ['물']).expect(422);
  await say('ja:food', []).expect(422);
  await say('ja:food', Array(21).fill('水')).expect(422);
  assert.equal(saved.size, 0);
  // A word that is no longer in the course is skipped, the others count.
  const { body } = await say('ja:food', ['テレビ', '水']).expect(200);
  assert.deepEqual(body.spoken, { 'ja:food': ['水'] });
  assert.equal(body.xp.ja, 1);
});

test('a word changed in the course has to be said again', () => {
  const book = {};
  const day = '2026-12-19';
  addSpoken(book, { unit: 'ja:food', words: ['水', '卵'] }, { course: ['水', '卵'], day });
  addSpoken(book, { unit: 'ja:food', words: ['玉子'] }, { course: ['水', '玉子'], day });
  assert.deepEqual(book.spoken, { 'ja:food': ['水', '玉子'] });
  assert.equal(book.xp.ja, 3);
});

test('the course needs an account', async () => {
  const { api } = fixture();
  await api.get('/api/v1/learn/course').expect(401);
  const { body } = await api.get('/api/v1/learn/course').set('Authorization', 'Bearer a').expect(200);
  assert.equal(body.units.length, 4);
});

// The content itself, as the migration puts it in the database ---------------------

const tiles = (text) => text.split(' ').map((t) => t.replace(/[,，、]/g, ''));
const orders = (text) => text.split(' / ').map(tiles);

test('every unit is complete and unambiguous in all four languages', async () => {
  const db = await testDatabase();
  const units = await db.query('select * from course_units order by position');
  assert.deepEqual(
    units.map((u) => u.level),
    ['beginner', 'intermediate', 'advanced'].flatMap((l) => Array(6).fill(l)),
  );
  const problems = [];
  for (const { id } of units) {
    const words = await db.query('select * from course_words where unit_id = $1 order by position', [id]);
    const sentences = await db.query('select * from course_sentences where unit_id = $1 order by position', [id]);
    if (words.length !== 10) problems.push(`${id} has ${words.length} words`);
    if (sentences.length !== 4) problems.push(`${id} has ${sentences.length} sentences`);

    for (const code of COURSE_LANGUAGES) {
      // Two words that look or sound the same would give a question two right answers.
      for (const column of [code, `${code}_reading`].filter((c) => c in words[0])) {
        const seen = words.map((w) => w[column].toLowerCase());
        if (new Set(seen).size !== seen.length) problems.push(`${id}: ${column} repeats a word`);
      }
      for (const s of sentences) {
        const [first, ...others] = orders(s[code]);
        const where = `${id} ${s.position} ${code}`;
        if (first.length < 3) problems.push(`${where}: fewer than 3 tiles`);
        if ([first, ...others].some((o) => o.includes(''))) problems.push(`${where}: an empty tile`);
        if (/[.?!。？！]/.test(s[code])) problems.push(`${where}: has its own full stop`);
        const reading = s[`${code}_reading`];
        if (reading && reading.split(' ').length !== first.length) {
          problems.push(`${where}: ${first.length} tiles but ${reading.split(' ').length} readings`);
        }
        // Other orders may leave a tile out, but never need one that is missing.
        for (const other of others) {
          const bank = [...first];
          for (const tile of other) {
            const at = bank.indexOf(tile);
            if (at < 0) problems.push(`${where}: "${tile}" is not one of the tiles`);
            else bank.splice(at, 1);
          }
        }
      }
    }
    for (const w of words) {
      // Pinyin has one vowel group per character.
      const syllables = w.zh_reading.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
        .match(/[aeiouü]+/g).length;
      if (syllables !== [...w.zh].length && w.zh_reading !== "wǎn'ān") problems.push(`${id}: ${w.zh} ${w.zh_reading}`);
    }
  }
  assert.deepEqual(problems, []);

  // The public key must not reach the tables.
  for (const table of ['course_units', 'course_words', 'course_sentences']) {
    const [row] = await db.query(
      `select has_table_privilege('anon', $1, 'select') as anon,
              has_table_privilege('authenticated', $1, 'insert') as member,
              (select relrowsecurity from pg_class where oid = $1::regclass) as rls`,
      [`public.${table}`],
    );
    assert.deepEqual(row, { anon: false, member: false, rls: true });
  }
  assert.equal(LESSONS_PER_UNIT, 4);
});
