import assert from 'node:assert/strict';
import { createHash, randomUUID } from 'node:crypto';
import test from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { emptyFolder } from '../src/store/library.js';
import { createSupabaseStore } from '../src/store/supabase-store.js';
import { testDatabase } from './database.js';

const db = await testDatabase();
// From supabase/seed.sql.
await db.script(`
  insert into languages (code, name, native_name, sort_order) values ('en', 'English', 'English', 1);
  insert into proficiency_levels (code, label, rank, kind) values ('native', 'Native', 5, 'speaking');
  insert into interests (slug, label) values ('travel', 'Travel');
  insert into learning_goals (slug, label, sort_order) values ('travel', 'Travel', 1);
`);

function idOf(name) {
  const h = createHash('sha256').update(name).digest('hex');
  return [h.slice(0, 8), h.slice(8, 12), '4' + h.slice(13, 16), '8' + h.slice(17, 20), h.slice(20, 32)].join('-');
}
const [AINA, BEN, CARA, NADIA] = ['aina', 'ben', 'cara', 'nadia'].map(idOf);

/** Supabase Storage in memory: `files` maps "bucket/path" to its content. */
function fakeStorage(files) {
  return {
    getBucket: async () => ({ data: { public: false }, error: null }),
    from(bucket) {
      const under = (id) => [...files.keys()].filter((k) => k.startsWith(`${bucket}/${id}/`));
      return {
        async list(id, { limit, search = '' }) {
          const names = under(id).map((k) => k.split('/').at(-1)).filter((n) => n.includes(search));
          return { data: names.slice(0, limit).map((name) => ({ name })), error: null };
        },
        async download(path) {
          return { data: new Blob([files.get(`${bucket}/${path}`)]), error: null };
        },
        async upload(path, body) {
          files.set(`${bucket}/${path}`, String(body));
          return { data: {}, error: null };
        },
        async remove(paths) {
          return { data: paths.filter((p) => files.delete(`${bucket}/${p}`)), error: null };
        },
        getPublicUrl: (path) => ({ data: { publicUrl: `https://cdn.test/${path}` } }),
      };
    },
  };
}

/** The real store on a real database, with files and sign-ins in memory. */
async function fixture({ deleteUser } = {}) {
  await db.reset();
  await db.query('delete from auth.users');
  await db.query('delete from reports');
  for (const name of ['aina', 'ben', 'cara', 'nadia']) await db.addMember(idOf(name), name);
  await db.query(`update profiles set role = 'admin' where id = $1`, [NADIA]);
  const files = new Map();
  const removeUser = async (id) => {
    await db.query('delete from auth.users where id = $1', [id]);
    return { error: null };
  };
  const real = createSupabaseStore(
    {
      rpc: db.rpc,
      storage: fakeStorage(files),
      auth: { admin: { deleteUser: (id) => (deleteUser ?? removeUser)(id, removeUser) } },
    },
    { avatarBucket: 'avatars' },
  );
  const store = {
    ...real,
    getSession: db.store.getSession,
    canConnect: async (a, b) => (await db.rpc('chat_allowed', { p_a: a, p_b: b })).data,
    async getAccountStatus(id) {
      const [row] = await db.query('select status from profiles where id = $1', [id]);
      return row?.status ?? 'deleted';
    },
    async getProfile(id) {
      const [p] = await db.query('select display_name, status from profiles where id = $1', [id]);
      return {
        nickname: 'nick-' + p.display_name, displayName: p.display_name, status: p.status, avatarUrl: null,
        onboardingCompleted: true, interests: [],
        speaks: [{ languageId: 1, name: 'English', level: 'native' }],
        learning: [{ languageId: 2, name: 'Malay', level: 'beginner' }],
      };
    },
  };
  const released = [];
  const relay = {
    forCall: async (id) => ({ servers: [[], []], passwords: [id] }),
    release: async (passwords) => released.push(...passwords),
  };
  // "aina" is a session from this morning; "aina!" has just entered the password.
  const app = createApp({
    store,
    relay,
    watch: { everyMs: 20, maxMs: 1000 },
    verifyToken: async (token) => ({
      id: idOf(token.replace('!', '')),
      passwordAt: Date.now() - (token.endsWith('!') ? 5000 : 8 * 60 * 60 * 1000),
    }),
  });
  const call = (method, as, path, body) =>
    request(app)[method]('/api/v1/' + path).set('Authorization', 'Bearer ' + as).send(body);

  /** Aina and someone accept each other and talk for a minute. */
  async function talk(as, { hangUp = true } = {}) {
    const search = { mode: 'quick' };
    const mine = (await call('put', 'aina', 'match', search).expect(200)).body.ticket;
    const theirs = (await call('put', as, 'match', search).expect(200)).body.ticket;
    await call('put', 'aina', `match/${mine}/accept`).expect(200);
    const { sessionId } = (await call('put', as, `match/${theirs}/accept`).expect(200)).body;
    const media = { type: 'media', connected: true, sequence: 1, offset: 480 };
    for (const [who, ticket, event] of [
      ['aina', mine, { type: 'ready' }], [as, theirs, { type: 'ready' }],
      [as, theirs, { type: 'offer', sdp: 'v=0' }], ['aina', mine, { type: 'answer', sdp: 'v=0' }],
      ['aina', mine, media], [as, theirs, media],
    ]) await call('put', who, `match/${ticket}/events`, event).expect(204);
    await db.pass(60000);
    await db.query(`update match_tickets set expires_at = now() + interval '35 seconds'`);
    if (hangUp) {
      await call('delete', 'aina', `match/${mine}`).expect(204);
      await db.query('delete from match_tickets');
    }
    return { sessionId, mine, theirs };
  }

  /** Makes them friends, asked for by Aina. Resolves to the friendship. */
  async function befriend(as, sessionId) {
    await call('post', 'aina', 'friends', { sessionId }).expect(201);
    const [{ id }] = (await call('get', as, 'friends').expect(200)).body.contacts;
    await call('put', as, `friends/${id}`, { action: 'accept' }).expect(204);
    return id;
  }

  return { files, released, store, call, talk, befriend };
}

const exists = async (id) => (await db.query('select 1 from auth.users where id = $1', [id])).length === 1;

/** The tables with a row that mentions this id in any column. */
async function mentions(id) {
  const tables = await db.query(
    `select relname as name from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' order by 1`);
  const found = [];
  for (const { name } of tables) {
    const rows = await db.query(`select 1 from public.${name} t where t::text like '%' || $1 || '%' limit 1`, [id]);
    if (rows.length) found.push(name);
  }
  return found;
}

test('deleting an account leaves nothing of the member behind', async () => {
  const { files, call, talk, befriend } = await fixture();
  const first = await talk('ben');
  const friendship = await befriend('ben', first.sessionId);
  await call('post', 'aina', `friends/${friendship}/messages`, { text: 'Hi!', clientId: randomUUID() }).expect(201);
  const second = await talk('cara');
  await call('post', 'cara', 'friends', { sessionId: second.sessionId }).expect(201); // never answered
  await call('put', 'aina', 'learn', { type: 'checkin' });
  files.set(`avatars/${AINA}/old.png`, 'left over');
  files.set(`avatars/${AINA}/new.png`, 'photo');
  files.set(`avatars/${BEN}/his.png`, 'photo');

  // What the rest of the app would have written, one row in every table that
  // belongs to a member.
  const [{ id: suspension }] = await db.query(
    `insert into account_sanctions (user_id, reason, duration, ends_at, created_by)
     values ($1, 'spam', '24h', now(), $2) returning id`, [AINA, NADIA]);
  const [report] = await db.query(
    `insert into reports (reporter_id, reported_id, reason) values ($1, $2, 'spam') returning id`, [BEN, AINA]);
  for (const [sql, ...values] of [
    [`insert into user_languages (user_id, language_id, kind, level_code)
      select $1, id, 'speaks', 'native' from languages`, AINA],
    ['insert into user_interests (user_id, interest_id) select $1, id from interests', AINA],
    [`insert into user_goals (user_id, goal_slug) values ($1, 'travel')`, AINA],
    ['insert into user_blocks (blocker_id, blocked_id) values ($1, $2), ($2, $1)', AINA, CARA],
    [`insert into suspension_appeals (sanction_id, user_id, message) values ($1, $2, 'Sorry')`, suspension, AINA],
    [`insert into push_tokens (token, user_id, platform) values ('${'t'.repeat(40)}', $1, 'android')`, AINA],
    [`insert into practice_results (user_id, session_id, partner_name, languages, utc_offset, segments)
      values ($1, gen_random_uuid(), 'Ben', '{Malay}', 480, '[]')`, AINA],
    [`insert into account_warnings (id, user_id, reason, message, created_by)
      values (gen_random_uuid(), $1, 'spam', 'No links.', $2)`, AINA, NADIA],
    [`insert into admin_audit_log (admin_id, action, target_user_id, report_id) values ($1, 'suspend', $2, $3)`,
      NADIA, AINA, report.id],
  ]) await db.query(sql, values);
  await db.rpc('learning_stats_save', { p_user: AINA, p_lessons: {}, p_days: {}, p_only_new: false });
  await db.rpc('member_location_save', { p_user: AINA, p_city: 'Kuala Lumpur', p_country: 'Malaysia', p_lat: 3.1, p_lon: 101.7 });

  // A table added later has to be in the list above, or this test proves nothing about it.
  const owned = await db.query(
    `select distinct conrelid::regclass::text as name from pg_constraint
      where contype = 'f' and confrelid = 'profiles'::regclass and confdeltype = 'c' order by 1`);
  const before = await mentions(AINA);
  assert.deepEqual(owned.map((t) => t.name).filter((t) => !before.includes(t)), []);
  const logged = (await db.query('select count(*)::int as n from admin_audit_log'))[0].n;

  await call('delete', 'aina!', 'users/me').expect(204);

  assert.equal(await exists(AINA), false);
  assert.deepEqual(await mentions(AINA), []);
  assert.deepEqual([...files.keys()].filter((path) => path.includes(AINA)), []);
  assert.ok(![...files.values()].some((content) => content.includes(AINA)));

  // The admins' record of what they did stays, without the name.
  assert.equal((await db.query('select count(*)::int as n from admin_audit_log'))[0].n, logged);
  // Everyone else keeps what is theirs.
  assert.equal(await exists(BEN), true);
  assert.ok(files.has(`avatars/${BEN}/his.png`));
  assert.deepEqual((await call('get', 'ben', 'friends').expect(200)).body.contacts, []);
  assert.deepEqual((await call('get', 'cara', 'friends').expect(200)).body.contacts, []);
  await call('get', 'ben', `friends/${friendship}/messages`).expect(403);
  const { history } = (await call('get', 'ben', 'learn').expect(200)).body;
  assert.deepEqual(history.map((c) => c.partner), ['nick-aina']);
});

test('a report outlives the account of the person who made it', async () => {
  const { call } = await fixture();
  const [{ id }] = await db.query(
    `insert into reports (reporter_id, reported_id, reason, details, priority)
     values ($1, $2, 'harassment', 'Insulted me.', 'high') returning id`, [AINA, BEN]);
  await call('delete', 'aina!', 'users/me').expect(204);

  const list = (await db.rpc('admin_list_reports', { p_status: 'open', p_priority: null, p_limit: 20, p_offset: 0 })).data;
  assert.deepEqual(list.reports.map((r) => [r.id, r.reporter.id, r.reported.id]), [[id, null, BEN]]);
  const one = (await db.rpc('admin_get_report', { p_report: id })).data;
  assert.deepEqual([one.details, one.reporter.displayName, one.reporter.reportsMade], ['Insulted me.', null, 0]);
  const decided = await db.rpc('admin_warn', {
    p_admin: NADIA, p_user: BEN, p_id: randomUUID(), p_reason: 'harassment', p_message: 'Stop.', p_report: id,
  });
  assert.equal(decided.error, null);
  assert.equal((await db.query('select status from reports where id = $1', [id]))[0].status, 'resolved');
});

test('deleting during a call ends it for the partner, who keeps the minutes', async () => {
  const { call, talk, released } = await fixture();
  const { theirs, sessionId } = await talk('ben', { hangUp: false });
  const waiting = call('get', 'ben', `match/${theirs}`).query({ since: 'confirmed', after: 0 }).then((r) => r.body);
  await call('delete', 'aina!', 'users/me').expect(204);
  await waiting;
  assert.equal((await call('get', 'ben', `match/${theirs}`)).body.state, 'left');
  assert.deepEqual(released, [sessionId]);
  const { history } = (await call('get', 'ben', 'learn').expect(200)).body;
  assert.equal(history.length, 1);
  assert.ok(history[0].ms >= 60000);
});

test('deleting needs the password, entered just now', async () => {
  const { call } = await fixture();
  const { body } = await call('delete', 'aina', 'users/me').expect(403);
  assert.equal(body.error.code, 'password_needed');
  assert.equal(await exists(AINA), true);
});

test('admin and suspended accounts are not deleted', async () => {
  const { call, files } = await fixture();
  files.set(`avatars/${NADIA}/photo.png`, 'photo');
  const admin = await call('delete', 'nadia!', 'users/me').expect(409);
  assert.equal(admin.body.error.code, 'cannot_delete_admin');
  assert.ok(files.has(`avatars/${NADIA}/photo.png`));
  await db.query(`update profiles set status = 'suspended' where id = $1`, [AINA]);
  const suspended = await call('delete', 'aina!', 'users/me').expect(403);
  assert.equal(suspended.body.error.code, 'account_suspended');
  assert.deepEqual([await exists(NADIA), await exists(AINA)], [true, true]);
});

test('if the last step fails the member can try again', async () => {
  let fail = true;
  const { call, talk, befriend } = await fixture({
    deleteUser: async (id, remove) => (fail ? { error: { message: 'unavailable', status: 503 } } : remove(id)),
  });
  await befriend('ben', (await talk('ben')).sessionId);
  await call('delete', 'aina!', 'users/me').expect(500);
  assert.equal(await exists(AINA), true);
  // Their files are not left locked.
  await call('get', 'aina', 'friends').expect(200);
  fail = false;
  await call('delete', 'aina!', 'users/me').expect(204);
  assert.equal(await exists(AINA), false);
});

test('two friends can both delete their accounts', async () => {
  for (const order of [['aina!', 'ben!'], ['ben!', 'aina!']]) {
    const { call, talk, files } = await fixture();
    const { sessionId } = await talk('ben');
    // Asked, taken back: one of them keeps a pointer to the other.
    await call('post', 'aina', 'friends', { sessionId }).expect(201);
    const [{ id }] = (await call('get', 'aina', 'friends')).body.contacts;
    await call('put', 'aina', `friends/${id}`, { action: 'cancel' }).expect(204);
    for (const member of order) await call('delete', member, 'users/me').expect(204);
    assert.deepEqual([...files.keys()], []);
  }
});

test('an access token from before the deletion can bring nothing back', async () => {
  const { call, files } = await fixture();
  await call('delete', 'aina!', 'users/me').expect(204);
  const again = await call('delete', 'aina!', 'users/me').expect(401);
  assert.equal(again.body.error.code, 'account_deleted');
  await call('put', 'aina', 'learn', { type: 'checkin' }).expect(403);
  const { error } = await db.rpc('library_open', { p_user: AINA, p_holder: randomUUID() });
  assert.equal(error.message, 'account_deleted');
  assert.deepEqual([...files.keys()], []);
  assert.deepEqual(await mentions(AINA), []);
});

test('asking for the profile of a deleted account says so', async () => {
  const query = (data, error) => ({
    select() { return this; }, eq() { return this; },
    maybeSingle: async () => ({ data, error: null }),
    upsert: async () => ({ error }),
  });
  const store = createSupabaseStore(
    { from: () => query(null, { code: '23503', message: 'foreign key' }), storage: { from: () => ({}) } },
    { avatarBucket: 'avatars' },
  );
  await assert.rejects(store.getProfile(AINA, 'aina@example.com'), { status: 401, code: 'account_deleted' });
  assert.equal(await store.getAccountStatus(AINA), 'deleted');
});

test('a database without 0015 deletes nothing', async () => {
  const { call, store } = await fixture();
  const old = createSupabaseStore(
    { rpc: async () => ({ data: null, error: { code: 'PGRST202', message: 'no function' } }), storage: { from: () => ({}) } },
    { avatarBucket: 'avatars' },
  );
  store.startDeletion = old.startDeletion;
  const { body } = await call('delete', 'aina!', 'users/me').expect(503);
  assert.equal(body.error.code, 'database_outdated');
  assert.equal(await exists(AINA), true);
});

test("emptying a folder takes all of one member's files and never the whole bucket", async () => {
  const files = new Map([[`avatars/${BEN}/a.png`, '']]);
  for (let i = 0; i < 250; i += 1) files.set(`avatars/${AINA}/${i}.png`, '');
  const bucket = fakeStorage(files).from('avatars');
  await emptyFolder(bucket, AINA);
  assert.deepEqual([...files.keys()], [`avatars/${BEN}/a.png`]);
  for (const id of ['', '..', 'avatars', undefined]) await assert.rejects(emptyFolder(bucket, id), /member id/);
  const stuck = { ...bucket, remove: async () => ({ data: [], error: null }) };
  await assert.rejects(emptyFolder(stuck, BEN), /Could not delete/);
});
