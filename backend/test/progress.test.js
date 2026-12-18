import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';

import { addCall, progressStore } from '../src/store/progress.js';
import { createSealer } from '../src/sealer.js';
import { testDatabase } from './database.js';

const db = await testDatabase();
const MEMBER = '6b1d6f9e-0000-4000-8000-000000000001';
await db.addMember(MEMBER, 'Aina');
const tick = (ms) => new Promise((r) => setTimeout(r, ms));

/** One file storage, as slow as a real one, used by several API servers. */
function files() {
  let book = { words: [], done: [], notes: {} };
  let broken = false;
  return {
    get book() { return book; },
    fail(on) { broken = on; },
    store: {
      ...db.store,
      async readLibrary() { await tick(15); return structuredClone(book); },
      async writeLibrary(_id, next) {
        await tick(15);
        if (broken) throw new Error('storage is down');
        book = structuredClone(next);
      },
    },
  };
}

async function finishedCall() {
  const sessionId = randomUUID();
  const start = Date.parse('2026-12-20T10:00:00Z');
  await db.query(
    `insert into practice_results (user_id, session_id, partner_name, languages, utc_offset, segments)
     values ($1, $2, 'Ben', '{Malay,English}', 480, $3)`,
    [MEMBER, sessionId, JSON.stringify([[start, start + 60000]])]);
  return sessionId;
}
const unsaved = () => db.query('select * from practice_results');

test('a call across midnight counts for both local days, and only once', () => {
  const at = (time) => Date.parse(`2026-12-20T${time}Z`);
  const call = {
    sessionId: 's', partner: 'b', languages: ['Malay'],
    segments: [[at('15:59:56'), at('16:00:02')], [at('16:00:05'), at('16:00:07')]],
  };
  const kualaLumpur = {};
  addCall(kualaLumpur, { ...call, offset: 480 });
  addCall(kualaLumpur, { ...call, offset: 480 });
  assert.deepEqual(kualaLumpur.days, { '2026-12-20': 4000, '2026-12-21': 4000 });
  assert.deepEqual(kualaLumpur.history, [{ id: 's', partner: 'b', languages: ['Malay'], day: '2026-12-20', ms: 8000 }]);
  const london = {};
  addCall(london, { ...call, offset: 0 });
  assert.deepEqual(london.days, { '2026-12-20': 8000 });
});

test('changes made on two servers at once are all kept', async () => {
  await db.reset();
  const disk = files();
  const one = progressStore(disk.store, { retryMs: 5 });
  const two = progressStore(disk.store, { retryMs: 5 });
  const sessionId = await finishedCall();
  await Promise.all([
    ...[1, 2, 3].map((n) => one.change(MEMBER, (b) => { b.words.push(`one-${n}`); })),
    ...[1, 2, 3].map((n) => two.change(MEMBER, (b) => { b.words.push(`two-${n}`); })),
    two.settle(MEMBER),
  ]);
  assert.deepEqual([...disk.book.words].sort(), ['one-1', 'one-2', 'one-3', 'two-1', 'two-2', 'two-3']);
  assert.deepEqual(disk.book.history.map((h) => h.id), [sessionId]);
  assert.deepEqual(await unsaved(), []);
  assert.deepEqual(await db.query('select * from library_locks'), []);
});

test('a finished call waits until it is saved, and reading shows it', async () => {
  await db.reset();
  const disk = files();
  const progress = progressStore(disk.store, { retryMs: 5 });
  const sessionId = await finishedCall();
  disk.fail(true);
  // Reading still works while the call cannot be added.
  assert.equal((await progress.read(MEMBER)).history, undefined);
  assert.equal((await unsaved()).length, 1);
  disk.fail(false);
  assert.equal((await progress.read(MEMBER)).history[0].id, sessionId);
  assert.deepEqual(await unsaved(), []);
});

test('a server that died holding a file gives way, and cannot lose a call', async () => {
  await db.reset();
  const disk = files();
  const progress = progressStore(disk.store, { retryMs: 5, giveUpMs: 60 });
  const dead = randomUUID();
  const sessionId = await finishedCall();
  await db.store.openLibrary(MEMBER, dead);
  await assert.rejects(progress.change(MEMBER, () => {}), { code: 'library_busy' });
  await db.pass(20001);
  const next = randomUUID();
  assert.equal((await db.store.openLibrary(MEMBER, next)).length, 1);
  // It wakes up after losing the file: what it says it saved may be overwritten.
  await db.store.closeLibrary(MEMBER, dead, [sessionId]);
  assert.equal((await unsaved()).length, 1);
  await db.store.closeLibrary(MEMBER, next, [sessionId]);
  assert.deepEqual(await unsaved(), []);
});

test('only servers with the same secret can read a sealed match', () => {
  const sealed = createSealer('secret').seal({ text: '你好 👋' });
  assert.deepEqual(createSealer('secret').open(sealed), { text: '你好 👋' });
  assert.notEqual(createSealer('secret').seal('same'), createSealer('secret').seal('same'));
  assert.throws(() => createSealer('other').open(sealed));
  const changed = Buffer.from(sealed, 'base64');
  changed[changed.length - 1] ^= 1;
  assert.throws(() => createSealer('secret').open(changed.toString('base64')));
});
