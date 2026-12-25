import assert from 'node:assert/strict';
import { createHash, randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import nodeTest from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { HttpError } from '../src/errors.js';
import { createSealer } from '../src/sealer.js';
import { testDatabase } from './database.js';
import { recordingNotifier } from './helpers.js';

const db = await testDatabase();

function idOf(name) {
  const h = createHash('sha256').update(name).digest('hex');
  return [h.slice(0, 8), h.slice(8, 12), '4' + h.slice(13, 16), '8' + h.slice(17, 20), h.slice(20, 32)].join('-');
}

// Every test runs on one API server, then again on two that share only the
// database, with each request going to the other server than the one before.
let servers = 1;
function test(name, run) {
  for (const count of [1, 2]) {
    nodeTest(`${name} (${count} server${count > 1 ? 's' : ''})`, async (t) => { servers = count; await run(t); });
  }
}

async function fixture({ store: overrides = {}, watch = { everyMs: 20, maxMs: 1500 } } = {}) {
  await db.reset();
  const files = new Map();
  for (const name of ['a', 'b', 'c']) await db.addMember(idOf(name), name);
  await db.query(`update profiles set status = 'active', suspended_until = null`);
  const store = {
    ...db.store,
    async readLibrary(id, file) { return structuredClone(files.get(id + file) ?? {}); },
    async writeLibrary(id, book, file) { files.set(id + file, structuredClone(book)); },
    async getProfile(id) {
      const name = ['a', 'b', 'c'].find((n) => idOf(n) === id);
      return { nickname: 'nick-' + name, displayName: 'real-' + name, email: 'hidden', avatarUrl: null, status: 'active' };
    },
    async canConnect(a, b) { return (await db.rpc('chat_allowed', { p_a: a, p_b: b })).data; },
    ...overrides,
  };
  const notify = recordingNotifier();
  const chatSealer = createSealer('a secret every server has', 'chat');
  const apps = Array.from({ length: servers }, () =>
    createApp({ store, notify, chatSealer, watch, verifyToken: async (name) => ({ id: idOf(name) }) }));
  let turn = 0;
  const call = (method, name, path, body) => {
    const r = request(apps[turn++ % apps.length])[method]('/api/v1/' + path).set('Authorization', 'Bearer ' + name);
    return body ? r.send(body) : r;
  };
  const user = (name) => ({
    friends: async () => (await call('get', name, 'friends').expect(200)).body.contacts,
    unread: async () => (await call('get', name, 'friends/unread').expect(200)).body.unread,
    act: (id, action) => call('put', name, `friends/${id}`, { action }),
    open: (id, query = '') => call('get', name, `friends/${id}/messages${query}`),
    say: (id, text, clientId = randomUUID()) => call('post', name, `friends/${id}/messages`, { text, clientId }),
    block: (sessionId) => call('put', name, 'safety/blocks', { sessionId }),
  });
  const [a, b, c] = ['a', 'b', 'c'].map(user);

  async function met(one, two) {
    const id = randomUUID();
    await db.query(
      `insert into practice_sessions (id, user_a, user_b, exchange_type) values ($1, $2, $3, 'mutual')`,
      [id, idOf(one), idOf(two)]);
    return id;
  }
  /** Two people who had a call, and are friends once `accept` is true. */
  async function befriend(one, two, accept = true) {
    const session = await met(one, two);
    await call('post', one, 'friends', { sessionId: session }).expect(201);
    const [{ id }] = (await user(two).friends()).filter((f) => f.state === 'received');
    if (accept) await user(two).act(id, 'accept').expect(204);
    return { id, session };
  }
  return { a, b, c, met, befriend, notify, call };
}
const texts = (r) => r.body.messages.map((m) => m.text);

test('two friends write to each other, and the database cannot read it', async () => {
  const { a, b, befriend, notify } = await fixture();
  const { id, session } = await befriend('a', 'b');

  const first = (await a.open(id).expect(200)).body;
  assert.deepEqual(first, {
    messages: [], more: false, sessionId: session,
    friend: { name: 'real-b', nickname: 'nick-b', avatarUrl: null },
  });

  // b's app is waiting for a message when it is sent.
  const waiting = b.open(id, '?after=0').then((r) => r);
  const sent = (await a.say(id, '  你好 👋  ').expect(201)).body;
  assert.equal(sent.text, '你好 👋');
  assert.equal(sent.mine, true);
  const [got] = (await waiting).body.messages;
  assert.deepEqual([got.id, got.text, got.mine, got.clientId], [sent.id, '你好 👋', false, null]);
  assert.ok(Math.abs(Date.now() - Date.parse(got.at)) < 60000);

  // A phone is told, without the text or a name on its locked screen.
  assert.deepEqual(notify.sent, [
    ['friendRequested', idOf('b')], ['friendAccepted', idOf('a')], ['friendMessage', idOf('b'), id],
  ]);
  const [row] = await db.query('select body from friend_messages');
  assert.ok(!Buffer.from(row.body, 'base64').toString('utf8').includes('你好'));

  // A phone that was offline can ask without waiting.
  const started = Date.now();
  assert.deepEqual(texts(await b.open(id, `?after=${sent.id}&wait=0`)), []);
  assert.deepEqual(texts(await b.open(id, '?after=0&wait=0')), ['你好 👋']);
  assert.ok(Date.now() - started < 1000);

  await b.say(id, 'Hi!').expect(201);
  assert.deepEqual(texts(await a.open(id)), ['你好 👋', 'Hi!']);
  assert.deepEqual((await a.open(id)).body.messages.map((m) => m.mine), [true, false]);
});

test('a message sent again after a lost answer is saved and announced once', async () => {
  const { a, b, befriend, notify } = await fixture();
  const { id } = await befriend('a', 'b');
  const clientId = randomUUID();
  const one = (await a.say(id, 'Once', clientId).expect(201)).body;
  const two = (await a.say(id, 'Once', clientId).expect(201)).body;
  assert.equal(two.id, one.id);
  assert.deepEqual(texts(await b.open(id)), ['Once']);
  assert.equal(notify.sent.filter(([name]) => name === 'friendMessage').length, 1);
  // Nobody can take over a message of the other person.
  await b.say(id, 'Mine now', clientId).expect(403);
});

test('unread messages are counted until they were on the screen', async () => {
  const { a, b, befriend } = await fixture();
  const { id } = await befriend('a', 'b');
  assert.equal(await b.unread(), 0);
  await a.say(id, 'One');
  const { body: last } = await a.say(id, 'Two');
  assert.equal(await b.unread(), 2);
  assert.equal(await a.unread(), 0);
  const [friend] = await b.friends();
  assert.deepEqual([friend.unread, friend.last.text, friend.last.mine], [2, 'Two', false]);
  assert.equal((await a.friends())[0].last.mine, true);

  await b.open(id); // Fetched, but the app has not said it was shown.
  assert.equal(await b.unread(), 2);
  await b.open(id, `?after=${last.id - 1}`);
  assert.equal(await b.unread(), 1);
  const waiting = b.open(id, `?after=${last.id}`).then((r) => r);
  await a.say(id, 'Three');
  assert.deepEqual(texts(await waiting), ['Three']);
  assert.equal(await b.unread(), 1);
  // A number from the future counts as the newest message.
  await db.rpc('chat_seen', { p_user: idOf('b'), p_chat: id, p_upto: 10 ** 12 });
  assert.equal(await b.unread(), 0);
  await a.say(id, 'Four');
  assert.equal(await b.unread(), 1);
});

test('only accepted friends can open a chat', async () => {
  const { a, b, c, befriend, call } = await fixture();
  const pending = await befriend('a', 'b', false);
  for (const who of [a, b, c]) {
    assert.equal((await who.open(pending.id).expect(403)).body.error.code, 'chat_unavailable');
    await who.say(pending.id, 'Hello?').expect(403);
  }
  await b.act(pending.id, 'accept').expect(204);
  await a.say(pending.id, 'Hello!').expect(201);
  await c.open(pending.id).expect(403);
  await c.open(pending.id, '?after=0').expect(403);
  await c.say(pending.id, 'Me too').expect(403);
  assert.deepEqual(await c.friends(), []);
  await a.open(randomUUID()).expect(403);

  await a.say(pending.id, '   ').expect(422);
  await a.say(pending.id, 'x'.repeat(1001)).expect(422);
  await a.say(pending.id, '\u0001'.repeat(1000)).expect(201);
  await a.say(pending.id, 'Hi', 'not-an-id').expect(422);
  await a.open('nonsense').expect(422);
  await a.open(pending.id, '?after=-1').expect(422);
  await call('post', 'a', `friends/${pending.id}/messages`, { text: 'Hi', clientId: randomUUID(), mine: false }).expect(422);
});

test('a request and its answer can be followed on both sides', async () => {
  const { met, call, notify } = await fixture();
  const session = await met('a', 'b');
  const news = async (name) => (await call('get', name, 'friends/unread').expect(200)).body;
  const after = async (name) => (await call('get', name, `friends/call/${session}`).expect(200)).body;
  assert.deepEqual(await after('a'), { state: 'none' });
  assert.deepEqual((await call('post', 'a', 'friends', { sessionId: session }).expect(201)).body, { sent: true, state: 'sent' });
  assert.deepEqual(await news('b'), { unread: 0, requests: 1, accepted: 0 });
  const { id } = await after('b');
  assert.deepEqual([await after('a'), await after('b')], [{ id, state: 'sent' }, { id, state: 'received' }]);
  await call('get', 'c', `friends/call/${session}`).expect(404);
  await call('get', 'a', 'friends/call/nonsense').expect(422);

  await call('put', 'b', `friends/${id}`, { action: 'accept' }).expect(204);
  assert.deepEqual(await news('b'), { unread: 0, requests: 0, accepted: 0 });
  assert.deepEqual(await news('a'), { unread: 0, requests: 0, accepted: 1 });
  await call('put', 'a', `friends/${id}`, { action: 'seen' }).expect(204);
  assert.deepEqual(await news('a'), { unread: 0, requests: 0, accepted: 0 });
  assert.equal((await call('post', 'b', 'friends', { sessionId: session }).expect(409)).body.error.message, 'You are already friends.');
  assert.deepEqual(notify.sent, [['friendRequested', idOf('b')], ['friendAccepted', idOf('a')]]);
});

test('ending a friendship deletes the chat for both, and tells an open app', async () => {
  const { a, b, befriend } = await fixture();
  const { id } = await befriend('a', 'b');
  await a.say(id, 'Goodbye');
  const { body: { messages: [m] } } = await b.open(id);
  const waiting = b.open(id, `?after=${m.id}`).then((r) => r.status);
  await new Promise((done) => setTimeout(done, 60));
  await a.act(id, 'remove').expect(204);
  assert.equal(await waiting, 403);
  await a.open(id).expect(403);
  await b.say(id, 'Wait').expect(403);
  assert.deepEqual(await db.query('select * from friend_messages'), []);

  // Friends again: a new, empty chat.
  const again = await befriend('b', 'a');
  assert.notEqual(again.id, id);
  assert.deepEqual(texts(await a.open(again.id)), []);
  await a.open(id).expect(403);
});

test('blocking deletes the chat, a suspension only closes it for a while', async () => {
  const { a, b, befriend } = await fixture();
  const { id, session } = await befriend('a', 'b');
  await a.say(id, 'Hello');

  const suspend = (status, until) =>
    db.query('update profiles set status = $1, suspended_until = $2 where id = $3', [status, until, idOf('a')]);
  await suspend('suspended', null);
  await b.open(id).expect(403);
  await a.say(id, 'Still here').expect(403);
  assert.equal(await b.unread(), 0, 'no badge for a chat nobody can open');
  await suspend('suspended', new Date(Date.now() - 1000));
  assert.deepEqual(texts(await b.open(id)), ['Hello']);

  await b.block(session).expect(200);
  await a.open(id).expect(403);
  await a.say(id, 'Why?').expect(403);
  assert.deepEqual(await db.query('select * from friend_chats'), []);
  assert.deepEqual(await a.friends(), []);
});

test('older messages come in pages, and the oldest make room', async () => {
  const { a, b, befriend } = await fixture();
  const { id } = await befriend('a', 'b');
  await a.open(id).expect(200);
  const fromA = idOf('a') < idOf('b');
  await db.query(
    `insert into friend_messages (chat_id, from_a, client_id, body)
     select $1, $2, gen_random_uuid(), 'n' from generate_series(1, 1000)`, [id, fromA]);
  const newest = (await b.open(id)).body;
  assert.equal(newest.messages.length, 50);
  assert.equal(newest.more, true);
  assert.equal(newest.messages[0].text, null, 'a message that cannot be opened is still listed');
  const older = (await b.open(id, `?before=${newest.messages[0].id}`)).body;
  assert.equal(older.messages.length, 50);
  assert.equal(older.messages.at(-1).id, newest.messages[0].id - 1);
  assert.deepEqual(Object.keys(older), ['messages', 'more']);
  assert.equal(await b.unread(), 100, 'counted up to 100');

  // An app that was away for long gets everything from where it stopped.
  const from = newest.messages[0].id - 101;
  const next = (await b.open(id, `?after=${from}`)).body.messages;
  assert.deepEqual([next.length, next[0].id], [50, from + 1]);

  const [{ min: before }] = await db.query('select min(id)::int from friend_messages');
  await a.say(id, 'One more').expect(201);
  const [{ min, count }] = await db.query('select min(id)::int, count(*)::int from friend_messages');
  assert.deepEqual([min, count], [before + 1, 1000]);
  const first = (await b.open(id, `?before=${min + 3}`)).body;
  assert.deepEqual([first.messages.length, first.more], [3, false]);
});

test('a chat opened while the friendship ends is not left behind', async () => {
  let interrupt;
  const f = await fixture({
    store: {
      async openChat(...args) {
        await db.store.openChat(...args);
        await interrupt?.();
      },
    },
  });
  const { id } = await f.befriend('a', 'b');
  interrupt = async () => {
    interrupt = undefined;
    await f.b.act(id, 'remove').expect(204);
    // The other server made the chat just after the friend had deleted it.
    await db.store.openChat(id, idOf('a'), idOf('b'));
  };
  await f.a.open(id).expect(403);
  assert.deepEqual(await db.query('select * from friend_chats'), []);
});

test('before the migration has run, friends and blocks still work', async () => {
  const outdated = async () => { throw new HttpError(503, 'database_outdated', 'Run the newest file.'); };
  const { a, b, befriend } = await fixture({
    store: Object.fromEntries(
      ['openChat', 'closeChat', 'readChat', 'sendChat', 'seenChat', 'listChats', 'countUnread'].map((n) => [n, outdated])),
  });
  const { id } = await befriend('a', 'b');
  assert.equal((await a.friends())[0].name, 'real-b');
  await a.open(id).expect(503);
  await a.act(id, 'remove').expect(204);
  const { session } = await befriend('a', 'b');
  await b.block(session).expect(200);
});

nodeTest('the migration can be run again without losing messages', async () => {
  const { a, b, befriend } = await fixture();
  const { id } = await befriend('a', 'b');
  await a.say(id, 'Still here');
  await db.script(readFileSync(new URL('../../supabase/migrations/0009_friend_chat.sql', import.meta.url), 'utf8'));
  assert.deepEqual(texts(await b.open(id)), ['Still here']);
});

nodeTest('the public key can neither read chats nor call their functions', async () => {
  for (const role of ['anon', 'authenticated']) {
    for (const [name, args] of [
      ['chat_read', { p_user: idOf('a'), p_chat: randomUUID() }],
      ['chat_send', { p_user: idOf('a'), p_chat: randomUUID(), p_client: randomUUID(), p_body: 'x' }],
      ['chat_overview', { p_user: idOf('a') }],
      ['chat_open', { p_chat: randomUUID(), p_a: idOf('a'), p_b: idOf('b') }],
      ['chat_close', { p_a: idOf('a'), p_b: idOf('b') }],
      ['chat_seen', { p_user: idOf('a'), p_chat: randomUUID(), p_upto: 1 }],
      ['chat_unread', { p_user: idOf('a') }],
      ['chat_watch', { p_chats: [randomUUID()] }],
      ['chat_allowed', { p_a: idOf('a'), p_b: idOf('b') }],
    ]) {
      assert.match((await db.rpc(name, args, role)).error.message, /permission denied/, `${role} ${name}`);
    }
    for (const table of ['friend_chats', 'friend_messages']) {
      await assert.rejects(db.script(`begin; set local role ${role}; select * from ${table};`), /permission denied/);
      await db.script('rollback');
    }
  }
  const rls = await db.query(
    `select relname from pg_class where relrowsecurity and relname in ('friend_chats', 'friend_messages')`);
  assert.equal(rls.length, 2);
});
