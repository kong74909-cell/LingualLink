import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { sentenceProblems, wordProblems } from '../src/content.js';
import { flagsIn } from '../src/content-words.js';
import { createSupabaseStore } from '../src/store/supabase-store.js';
import { testDatabase } from './database.js';

const db = await testDatabase();

/** The real store on the real SQL, with two admins and the course as delivered. */
async function fixture() {
  const [nadia, omar, member] = [randomUUID(), randomUUID(), randomUUID()];
  await db.addMember(nadia, 'Nadia');
  await db.addMember(omar, 'Omar');
  await db.query('truncate admin_audit_log, content_reviews');
  const store = {
    ...createSupabaseStore({ rpc: (name, args) => db.rpc(name, args), storage: { from: () => ({}) } }, { avatarBucket: 'avatars' }),
    getAdmin: async (id) => (id === nadia || id === omar ? { id, displayName: 'An admin', avatarUrl: null } : null),
    getAccountStatus: async () => 'active',
  };
  const app = createApp({ store, verifyToken: async (id) => ({ id, email: null }) });
  const call = (method, path, body, as = nadia) => {
    const r = request(app)[method](`/api/v1/admin/content${path}`).set('Authorization', `Bearer ${as}`);
    return body ? r.send(body) : r;
  };
  const list = async () => (await call('get', '').expect(200)).body;
  const find = async (kind, id) => (await list()).items.find((i) => i.kind === kind && i.id === id);
  return {
    app, store, nadia, omar, member, call, list, find,
    /** The form for an item as the panel sends it, with some fields changed. */
    async form(kind, id, changes = {}) {
      const { version, emoji, question, texts } = await find(kind, id);
      const row = { version, ...(kind === 'word' ? { emoji } : { question }) };
      for (const [code, { text, reading }] of Object.entries(texts)) {
        row[code] = text;
        if (reading !== undefined) row[`${code}_reading`] = reading;
      }
      return { ...row, ...changes };
    },
    async review(status, language, items, extra = {}, as) {
      const now = await list();
      return call('put', '/reviews', {
        status, language, ...extra,
        items: items.map((key) => {
          const [kind, ...id] = key.split(':');
          const item = now.items.find((i) => i.kind === kind && i.id === id.join(':'));
          return { kind, id: item.id, version: item.texts[language].version };
        }),
      }, as);
    },
    history: async (kind, id) => (await call('get', `/${kind}/${id}/history`).expect(200)).body.changes,
    log: () => db.query('select admin_id, action, details from admin_audit_log order by id'),
  };
}

test('Admins see every text in every language, and nobody else does', async () => {
  const { list, call, member } = await fixture();
  const { languages, units, items } = await list();
  assert.deepEqual(languages.slice(0, 4).map((l) => l.code), ['en', 'zh', 'ms', 'ja']);
  assert.equal(languages.length, 16, 'missions have words in more languages than the course');
  assert.equal(languages.find((l) => l.code === 'ms').wordList, true);
  assert.equal(languages.find((l) => l.code === 'ko').wordList, false);
  assert.deepEqual(units[0], { id: 'greetings', level: 'beginner', title: 'Greetings', emoji: '👋' });
  const count = (kind) => items.filter((i) => i.kind === kind).length;
  assert.deepEqual([count('word'), count('sentence'), count('mission')], [180, 72, 7]);

  const water = items.find((i) => i.kind === 'word' && i.id === 'food:1');
  assert.equal(water.texts.ms.text, 'air');
  assert.deepEqual([water.texts.ja.text, water.texts.ja.reading], ['水', 'mizu']);
  assert.equal('reading' in water.texts.ms, false);
  assert.equal(water.texts.ms.review, undefined);
  const mission = items.find((i) => i.kind === 'mission' && i.id === 'food');
  assert.equal(mission.texts.en.objectives.length, 3);
  assert.equal(mission.texts.ja.objectives, undefined, 'only the words are written in Japanese');
  assert.equal(mission.texts.ja.words.length, 4);
  assert.deepEqual(items.flatMap((i) => Object.values(i.texts).flatMap((t) => t.flags)), []);

  await call('get', '', undefined, member).expect(403);
  await call('put', '/reviews', { language: 'ms', status: 'ok', items: [] }, member).expect(403);
  await call('put', '/word/food:1', {}, member).expect(403);
  for (const role of ['anon', 'authenticated']) {
    const { error } = await db.rpc('admin_content', {}, role);
    assert.match(error.message, /permission denied/);
    const [row] = await db.query(`select has_table_privilege($1, 'content_reviews', 'select') as may`, [role]);
    assert.equal(row.may, false);
  }
});

test('A check counts for one language and one version of the text', async () => {
  const { review, find, form, call, nadia, omar } = await fixture();
  const { body } = await review('ok', 'ms', ['word:food:1', 'sentence:food:1', 'mission:food']).then((r) => r);
  assert.deepEqual([body.review.status, body.review.by, body.review.note], ['ok', 'Nadia', null]);
  let water = await find('word', 'food:1');
  assert.deepEqual({ ...water.texts.ms.review, at: null }, { status: 'ok', note: null, by: 'Nadia', at: null });
  assert.equal(water.texts.ms.outdated, false);
  assert.equal(water.texts.ja.review, undefined, 'the Japanese still has to be checked');
  assert.equal((await find('mission', 'food')).texts.ms.review.status, 'ok');

  // Someone else thinks differently, says why, and later takes it back.
  assert.equal((await review('change', 'ms', ['word:food:1'], {}, omar)).status, 422);
  await review('change', 'ms', ['word:food:1'], { note: ' Say “air kosong”. ' }, omar);
  water = await find('word', 'food:1');
  assert.deepEqual([water.texts.ms.review.status, water.texts.ms.review.note, water.texts.ms.review.by],
    ['change', 'Say “air kosong”.', 'Omar']);

  // Correcting the Malay leaves the check of the Japanese alone.
  await review('ok', 'ja', ['word:food:1']);
  await call('put', '/word/food:1', await form('word', 'food:1', { ms: 'air kosong' })).expect(200, { changed: true });
  water = await find('word', 'food:1');
  assert.deepEqual([water.texts.ms.outdated, water.texts.ja.outdated], [true, false]);

  await review('none', 'ms', ['word:food:1']);
  assert.equal((await find('word', 'food:1')).texts.ms.review, undefined);
  assert.equal((await find('sentence', 'food:1')).texts.ms.review.status, 'ok');

  // A change in Supabase's own Table Editor counts too.
  await db.query(`update course_words set ja = 'お水' where unit_id = 'food' and position = 1`);
  assert.equal((await find('word', 'food:1')).texts.ja.outdated, true);
  await db.query(`update course_words set ja = '水', ms = 'air' where unit_id = 'food' and position = 1`);
  assert.equal(nadia === omar, false);
});

test('A check of a text that has changed meanwhile is refused', async () => {
  const { call, find, form } = await fixture();
  const seen = (await find('word', 'food:2')).texts.ms.version;
  const old = await form('word', 'food:2');
  await call('put', '/word/food:2', { ...old, ms: 'nasi putih' }).expect(200);
  const mark = { language: 'ms', status: 'ok', items: [{ kind: 'word', id: 'food:2', version: seen }] };
  const late = await call('put', '/reviews', mark).expect(409);
  assert.equal(late.body.error.code, 'content_changed');
  // Neither may an old form overwrite the newer text.
  await call('put', '/word/food:2', { ...old, ms: 'beras' }).expect(409);
  assert.equal((await find('word', 'food:2')).texts.ms.text, 'nasi putih');
  await call('put', '/reviews', { ...mark, items: [{ ...mark.items[0], id: 'food:99' }] }).expect(409);
  await call('put', '/reviews', { ...mark, language: 'xx' }).expect(409);
  await call('put', '/word/food:2', await form('word', 'food:2', { ms: 'nasi' })).expect(200);
});

test('A corrected word reaches the app, and the log keeps what it was', async () => {
  const { call, form, find, history, log, nadia, omar } = await fixture();
  await call('put', '/word/food:5', await form('word', 'food:5', {
    emoji: '🐠', ms: '  ikan   bakar ', ja_reading: 'sakana'.normalize('NFD'),
  })).expect(200, { changed: true });
  // Saving the same again changes and logs nothing.
  await call('put', '/word/food:5', await form('word', 'food:5')).expect(200, { changed: false });
  await call('put', '/word/food:5', await form('word', 'food:5', { ms: 'ikan' }), omar).expect(200);

  const [row] = await db.query(`select * from course_words where unit_id = 'food' and position = 5`);
  assert.deepEqual([row.ms, row.emoji, row.en], ['ikan', '🐠', 'fish']);
  assert.deepEqual((await log()).map((l) => [l.admin_id, l.action, l.details]), [
    [nadia, 'content_updated', { item: 'word:food:5', title: 'fish', before: { ms: 'ikan', emoji: '🐟' } }],
    [omar, 'content_updated', { item: 'word:food:5', title: 'fish', before: { ms: 'ikan bakar' } }],
  ]);
  const changes = await history('word', 'food:5');
  assert.deepEqual(changes.map((c) => [c.by, c.before]), [
    ['Omar', { ms: 'ikan bakar' }], ['Nadia', { ms: 'ikan', emoji: '🐟' }],
  ]);
  assert.deepEqual(await history('word', 'food:6'), []);
  assert.equal((await find('word', 'food:5')).emoji, '🐠');
  await call('put', '/word/food:5', await form('word', 'food:5', { emoji: '🐟' })).expect(200);
});

test('A sentence can be corrected, also into a question', async () => {
  const { call, form, find, history } = await fixture();
  const before = await form('sentence', 'food:1');
  await call('put', '/sentence/food:1', { ...before, question: !before.question, en: 'do I drink cold water' }).expect(200);
  const now = await find('sentence', 'food:1');
  assert.deepEqual([now.question, now.texts.en.text], [!before.question, 'do I drink cold water']);
  assert.deepEqual((await history('sentence', 'food:1'))[0].before, { question: before.question, en: before.en });
  await call('put', '/sentence/food:1', { ...before, version: now.version }).expect(200);
});

test('What would break a lesson is refused with the reason', async () => {
  const { call, form, log } = await fixture();
  const refuse = async (kind, id, changes, reason) => {
    const { body } = await call('put', `/${kind}/${id}`, await form(kind, id, changes)).expect(422);
    assert.match(body.error.message, reason);
  };
  await refuse('word', 'food:1', { ms: 'Nasi' }, /“nasi” is in this unit twice \(Malay\)/i);
  await refuse('word', 'food:1', { ja_reading: 'gohan' }, /twice \(Japanese\)/);
  await refuse('word', 'food:1', { ms: 'water' }, /the same in English and Malay/);
  await refuse('word', 'food:1', { en: 'water / aqua' }, /without “\/”/);
  await refuse('word', 'food:1', { zh: '   ' }, /The Mandarin word is missing/);
  await refuse('word', 'food:1', { ms: 'a'.repeat(61) }, /up to 60 characters/);
  await refuse('sentence', 'food:1', { ms: 'saya minum air.' }, /full stop/);
  await refuse('sentence', 'food:1', { zh: '我喝水呀', zh_reading: 'wǒ hē shuǐ' }, /at least 3 parts/);
  await refuse('sentence', 'food:1', { ja_reading: 'watashi wa' }, /one reading per part/);
  await refuse('sentence', 'food:1', { en: 'I drink water / I drink milk' }, /“milk” only in the second order/);
  await refuse('sentence', 'food:1', { en: 'I drink , water' }, /an empty part/);
  await call('put', '/word/food:77', await form('word', 'food:1')).expect(404);
  await call('put', '/mission/food', {}).expect(404);
  await call('put', '/word/food', {}).expect(404);
  await call('get', '/word/food/history').expect(404);
  assert.deepEqual(await log(), []);

  // A unit that already breaks a rule can still be repaired word by word.
  const words = [{ en: 'a', zh: '一', zh_reading: 'yī', ms: 'x', ja: '一', ja_reading: 'ichi' }];
  assert.deepEqual(wordProblems(words), []);
  await db.query(`update course_words set ms = 'nasi' where unit_id = 'food' and position in (1, 3)`);
  await call('put', '/word/food:1', await form('word', 'food:1', { ms: 'air' })).expect(200);
  await call('put', '/word/food:3', await form('word', 'food:3', { ms: 'roti' })).expect(200);
});

test('A unit that changed while the rules were checked is not saved', async () => {
  const { store, call, form, log } = await fixture();
  const read = store.adminContent;
  const body = await form('word', 'food:1', { ms: 'jus' });
  store.adminContent = async () => {
    const content = await read();
    await db.query(`update course_words set ms = 'jus' where unit_id = 'food' and position = 9`);
    return content;
  };
  const { body: refused } = await call('put', '/word/food:1', body).expect(409);
  assert.equal(refused.error.code, 'content_changed');
  assert.deepEqual(await log(), []);
  await db.query(`update course_words set ms = 'teh' where unit_id = 'food' and position = 9`);
});

test('The log keeps what a mission was, with only the words that changed', async () => {
  const { store, nadia, history, log } = await fixture();
  const { id, kind, title, level, minutes, objectives, questions, vocabulary } = await store.adminGetMission('food');
  const mission = { kind, title, level, minutes, objectives, questions, vocabulary };
  const save = (changes) => store.adminSaveMission({ adminId: nadia, id, mission: { ...mission, ...changes } });
  await save({ title: 'Ordering lunch', vocabulary: { ...vocabulary, ms: vocabulary.ms.slice(1) } });
  await save({});
  const [back, first] = await history('mission', 'food');
  assert.deepEqual(first.before, { title, vocabulary: { ms: vocabulary.ms } });
  assert.deepEqual([first.by, back.before.title], ['Nadia', 'Ordering lunch']);
  await save({});
  assert.equal((await history('mission', 'food')).length, 2, 'nothing changed, so there is nothing to show');
  assert.equal((await log()).length, 3);
  await assert.rejects(save({ kind: 'deck', objectives: [], questions: [] }), { code: 'mission_kind_locked' });
  await assert.rejects(store.adminSaveMission({ adminId: nadia, id: 'gone', mission }), { code: 'mission_not_found' });
});

test('Words that do not belong in a lesson are pointed out, harmless ones are not', () => {
  const words = (code, text) => flagsIn(code, text).map((f) => f.word);
  assert.deepEqual(words('en', 'What a stupid, STUPID gambler'), ['stupid', 'gambler']);
  assert.deepEqual(words('en', 'the assistant in class is skilled, from Bombay, in Essex'), []);
  assert.deepEqual(words('ms', 'jangan bodoh, sialan'), ['bodoh']);
  assert.deepEqual(words('zh', '你 是 混蛋'), ['混蛋']);
  assert.deepEqual(words('zh', '他 的 性格 很 好'), []);
  assert.deepEqual(words('ja', 'ばか な 人'), ['ばか']);
  assert.deepEqual(words('ja', 'やくそく ばかり バカンス'), []);
  // Contact details are found in every language.
  assert.deepEqual(words('ko', '저는 me@example.com www.example.com 012-345 6789'),
    ['me@example.com', 'www.example.com', '012-345 6789']);
  assert.deepEqual(words('en', 'it costs 25000 ringgit at 10.30'), []);
  assert.deepEqual(flagsIn('en', 'beer')[0].why, 'Drugs, alcohol or gambling');
});

test('Flags are part of the list, and the meanings of every language are searched in English', async () => {
  const { find, store, nadia } = await fixture();
  await db.query(`update course_words set ms = 'bir' where unit_id = 'food' and position = 9`);
  const tea = await find('word', 'food:9');
  assert.deepEqual([tea.texts.ms.flags, tea.texts.en.flags], [[{ word: 'bir', why: 'Drugs, alcohol or gambling' }], []]);
  await db.query(`update course_words set ms = 'teh' where unit_id = 'food' and position = 9`);

  const id = await store.adminSaveMission({ adminId: nadia, id: null, mission: {
    kind: 'deck', title: 'At the bar', level: 'beginner', minutes: 5,
    vocabulary: { ko: [{ term: '맥주', reading: 'maekju', meaning: 'beer' }] },
  } });
  const deck = await find('mission', id);
  assert.equal(deck.deck, true);
  assert.deepEqual(deck.texts.ko.flags.map((f) => f.word), ['beer']);
  assert.deepEqual(deck.texts.en.words, []);
  await store.adminDeleteMission({ adminId: nadia, id });
});

test('The rules for sentences accept what the course already does', () => {
  const sentence = {
    question: false,
    en: 'sorry, I am late / I am late, sorry', zh: '对不起， 我 迟到 了', zh_reading: 'duìbuqǐ wǒ chídào le',
    ms: 'maaf saya lewat', ja: 'すみません 遅れ ました', ja_reading: 'sumimasen okure mashita',
  };
  assert.deepEqual(sentenceProblems(sentence), []);
  // An order may leave out a part.
  assert.deepEqual(sentenceProblems({ ...sentence, en: 'he said that he came / he said he came' }), []);
});

test('The migration can be run again without losing a check', async () => {
  const { review, find } = await fixture();
  await review('ok', 'ms', ['word:food:1']);
  await db.script(readFileSync(new URL('../../supabase/migrations/0018_course_review.sql', import.meta.url), 'utf8'));
  assert.equal((await find('word', 'food:1')).texts.ms.review.status, 'ok');
});
