import assert from 'node:assert/strict';
import test from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { HttpError } from '../src/errors.js';
import { databaseError, effectiveStatus } from '../src/store/supabase-store.js';
import { recordingNotifier } from './helpers.js';

const ADMIN = '6b1d6f9e-0000-4000-8000-0000000000a1';
const MEMBER = '6b1d6f9e-0000-4000-8000-000000000002';
const REPORT = '6b1d6f9e-0000-4000-8000-0000000000f1';
const REPORTER = '6b1d6f9e-0000-4000-8000-000000000003';


/** A store with one admin and one member that records every admin call. */
function fixture() {
  const calls = [];
  const report = { status: 'open' };
  const firstPublished = { food: '2026-12-01T00:00:00Z', 'getting-around': null };
  const record =
    (name, result) =>
    async (args) => {
      calls.push({ name, args });
      return typeof result === 'function' ? result(args) : result;
    };
  const store = {
    async getAdmin(id) {
      return id === ADMIN ? { id, displayName: 'Nadia', avatarUrl: null } : null;
    },
    adminOverview: record('overview', { users: { total: 2 } }),
    adminListUsers: record('listUsers', { total: 1, users: [{ id: MEMBER }] }),
    adminGetUser: record('getUser', (id) => (id === MEMBER ? { id } : null)),
    adminListReports: record('listReports', { total: 0, reports: [] }),
    adminGetReport: record('getReport', (id) => (id === REPORT ? { id } : null)),
    adminListSanctions: record('listSanctions', { total: 0, sanctions: [] }),
    adminSuspend: record('suspend', ({ userId, reportId }) => {
      if (userId === ADMIN) throw new HttpError(409, 'cannot_suspend_self', 'No.');
      if (reportId && ['open', 'reviewing'].includes(report.status)) report.status = 'resolved';
      return { id: 'sanction', endsAt: null };
    }),
    adminLiftSuspension: record('lift'),
    adminSetReportStatus: record('setReport', ({ status }) => {
      report.status = status;
    }),
    async getReportParties(id) {
      return id === REPORT ? { reporterId: REPORTER, status: report.status } : null;
    },
    async getMissionPublication(id) {
      if (!(id in firstPublished)) return null;
      const kind = id === 'food' ? 'mission' : 'deck';
      return { kind, title: id === 'food' ? 'Ordering food' : 'Getting around', firstPublishedAt: firstPublished[id] };
    },
    adminListMissions: record('listMissions', { items: [], languages: [] }),
    adminGetMission: record('getMission', (id) => (id === 'food' ? { id } : null)),
    adminSaveMission: record('saveMission', ({ id }) => id ?? 'new-mission'),
    adminSetMissionStatus: record('setMission', ({ id, status }) => {
      if (status === 'published') firstPublished[id] ??= new Date().toISOString();
    }),
    adminDeleteMission: record('deleteMission'),
  };
  const notify = recordingNotifier();
  const api = request(createApp({ store, notify, verifyToken: async (id) => ({ id, email: `${id}@test` }) }));
  const as = (id) => ({
    get: (path) => api.get(`/api/v1/admin${path}`).set('Authorization', `Bearer ${id}`),
    post: (path, body) => api.post(`/api/v1/admin${path}`).set('Authorization', `Bearer ${id}`).send(body),
    put: (path, body) => api.put(`/api/v1/admin${path}`).set('Authorization', `Bearer ${id}`).send(body),
    patch: (path, body) => api.patch(`/api/v1/admin${path}`).set('Authorization', `Bearer ${id}`).send(body),
    delete: (path, body) => api.delete(`/api/v1/admin${path}`).set('Authorization', `Bearer ${id}`).send(body),
  });
  return { api, calls, sent: notify.sent, admin: as(ADMIN), member: as(MEMBER) };
}

test('Only admins can use the admin API', async () => {
  const { api, admin, member, calls } = fixture();

  const anonymous = await api.get('/api/v1/admin/overview');
  assert.equal(anonymous.status, 401);

  const notAdmin = await member.get('/overview');
  assert.equal(notAdmin.status, 403);
  assert.equal(notAdmin.body.error.code, 'not_admin');
  const sneaky = await member.post(`/users/${ADMIN}/suspension`, { reason: 'spam', duration: '24h' });
  assert.equal(sneaky.status, 403);
  assert.equal(calls.length, 0);

  const me = await admin.get('/me');
  assert.equal(me.status, 200);
  assert.deepEqual(me.body, { id: ADMIN, displayName: 'Nadia', avatarUrl: null, email: `${ADMIN}@test` });
  assert.equal(me.headers['cache-control'], 'private, no-store');

  const overview = await admin.get('/overview');
  assert.equal(overview.status, 200);
  assert.equal(overview.body.users.total, 2);
});

test('Lists are paged and filtered', async () => {
  const { admin, calls } = fixture();

  const users = await admin.get('/users?q=%20aina%20&filter=suspended&page=3');
  assert.equal(users.status, 200);
  assert.deepEqual(users.body, { total: 1, users: [{ id: MEMBER }], page: 3, pageSize: 20 });
  assert.deepEqual(calls.at(-1).args, { query: 'aina', filter: 'suspended', limit: 20, offset: 40 });

  const reports = await admin.get('/reports?priority=high');
  assert.equal(reports.status, 200);
  assert.deepEqual(calls.at(-1).args, { status: 'open', priority: 'high', limit: 20, offset: 0 });

  const sanctions = await admin.get('/suspensions?filter=ended');
  assert.equal(sanctions.status, 200);
  assert.deepEqual(calls.at(-1).args, { filter: 'ended', limit: 20, offset: 0 });

  for (const bad of ['/users?filter=everyone', '/users?page=0', '/reports?status=deleted', '/suspensions?filter=x']) {
    const res = await admin.get(bad);
    assert.equal(res.status, 422, bad);
  }
});

test('Single records are found by id', async () => {
  const { admin } = fixture();
  assert.equal((await admin.get(`/users/${MEMBER}`)).status, 200);
  assert.equal((await admin.get(`/users/${ADMIN.replace('a1', 'ff')}`)).status, 404);
  assert.equal((await admin.get('/users/not-an-id')).status, 404);
  assert.equal((await admin.get(`/reports/${REPORT}`)).status, 200);
  assert.equal((await admin.get(`/reports/${MEMBER}`)).status, 404);
});

test('Suspensions name a reason and a duration and are made by the signed-in admin', async () => {
  const { admin, calls } = fixture();

  const missing = await admin.post(`/users/${MEMBER}/suspension`, { reason: 'spam' });
  assert.equal(missing.status, 422);
  const wrong = await admin.post(`/users/${MEMBER}/suspension`, { reason: 'rude', duration: '1y' });
  assert.equal(wrong.status, 422);
  const extra = await admin.post(`/users/${MEMBER}/suspension`, {
    reason: 'spam', duration: '7d', adminId: MEMBER,
  });
  assert.equal(extra.status, 422, 'the admin id comes from the token, never the body');
  assert.equal(calls.length, 0);

  const ok = await admin.post(`/users/${MEMBER}/suspension`, {
    reason: 'harassment', duration: '7d', note: '  Repeated messages  ', reportId: REPORT,
  });
  assert.equal(ok.status, 201);
  assert.deepEqual(calls.at(-1), {
    name: 'suspend',
    args: {
      adminId: ADMIN, userId: MEMBER, reason: 'harassment', duration: '7d',
      note: 'Repeated messages', reportId: REPORT,
    },
  });

  const self = await admin.post(`/users/${ADMIN}/suspension`, { reason: 'other', duration: '24h' });
  assert.equal(self.status, 409);
  assert.equal(self.body.error.code, 'cannot_suspend_self');

  const lift = await admin.delete(`/users/${MEMBER}/suspension`, { note: 'Appeal accepted' });
  assert.equal(lift.status, 204);
  assert.deepEqual(calls.at(-1), { name: 'lift', args: { adminId: ADMIN, userId: MEMBER, note: 'Appeal accepted' } });
  const liftWithoutNote = await admin.delete(`/users/${MEMBER}/suspension`);
  assert.equal(liftWithoutNote.status, 204);
});

test('Report status changes are validated', async () => {
  const { admin, calls } = fixture();
  const bad = await admin.patch(`/reports/${REPORT}`, { status: 'deleted' });
  assert.equal(bad.status, 422);
  const long = await admin.patch(`/reports/${REPORT}`, { status: 'resolved', note: 'x'.repeat(1001) });
  assert.equal(long.status, 422);

  const ok = await admin.patch(`/reports/${REPORT}`, { status: 'dismissed', note: 'Not a rule break' });
  assert.equal(ok.status, 204);
  assert.deepEqual(calls.at(-1).args, {
    adminId: ADMIN, reportId: REPORT, status: 'dismissed', note: 'Not a rule break',
  });
});

const mission = {
  kind: 'mission',
  title: '  Small talk at work ',
  level: 'beginner',
  minutes: 10,
  objectives: ['Greet a colleague', 'Ask about their weekend', 'Close the chat politely'],
  questions: ['How was your weekend?'],
  vocabulary: { ja: [{ term: '同僚', reading: 'dōryō', meaning: 'colleague' }, { term: '週末', meaning: 'weekend' }] },
};

test('Missions are validated before they are saved', async () => {
  const { admin, member, calls } = fixture();
  const message = async (body) => (await admin.post('/missions', body)).body.error.message;

  assert.equal((await member.post('/missions', mission)).status, 403);
  assert.equal(await message({ ...mission, objectives: ['One', 'Two', 'Go'] }), 'Each objective needs at least 3 characters.');
  assert.equal(await message({ ...mission, objectives: ['First', 'Second'] }), 'A mission has exactly 3 objectives.');
  assert.equal(await message({ ...mission, questions: [] }), 'Add at least one suggested question.');
  assert.equal(await message({ ...mission, minutes: 61 }), 'Keep it to 60 minutes or less.');
  assert.equal(
    await message({ ...mission, vocabulary: { ja: [{ term: '駅', meaning: 'station' }, { term: '駅', meaning: 'stop' }] } }),
    'A word is listed twice for ja.',
  );
  assert.equal(await message({ kind: 'deck', title: 'Getting around', level: 'beginner', minutes: 5 }),
    'A vocabulary deck needs words in at least one language.');
  // Publishing has its own route, and a deck has no objectives.
  assert.equal((await admin.post('/missions', { ...mission, status: 'published' })).status, 422);
  const { objectives: _o, questions: _q, ...deck } = mission;
  assert.equal((await admin.post('/missions', { ...deck, kind: 'deck', objectives: [] })).status, 422);
  assert.equal(calls.length, 0);

  const created = await admin.post('/missions', mission);
  assert.equal(created.status, 201);
  assert.deepEqual(created.body, { id: 'new-mission' });
  assert.deepEqual(calls.at(-1).args, {
    adminId: ADMIN,
    id: null,
    mission: {
      ...mission,
      title: 'Small talk at work',
      vocabulary: { ja: [{ term: '同僚', reading: 'dōryō', meaning: 'colleague' }, { term: '週末', reading: '', meaning: 'weekend' }] },
    },
  });
  const savedDeck = await admin.post('/missions', { ...deck, kind: 'deck' });
  assert.equal(savedDeck.status, 201);
});

test('Missions are edited, published and deleted by id', async () => {
  const { admin, calls } = fixture();
  assert.equal((await admin.get('/missions')).status, 200);
  assert.equal((await admin.get('/missions/food')).body.id, 'food');
  assert.equal((await admin.get('/missions/gone')).body.error.code, 'mission_not_found');
  assert.equal((await admin.get('/missions/Not%20an%20id')).status, 404);

  assert.equal((await admin.put('/missions/food', mission)).status, 204);
  assert.equal(calls.at(-1).args.id, 'food');
  assert.equal((await admin.put('/missions/BAD', mission)).status, 404);

  assert.equal((await admin.patch('/missions/food', { status: 'archived' })).status, 422);
  assert.equal((await admin.patch('/missions/food', { status: 'published' })).status, 204);
  assert.deepEqual(calls.at(-1), { name: 'setMission', args: { adminId: ADMIN, id: 'food', status: 'published' } });

  assert.equal((await admin.delete('/missions/new-mission')).status, 204);
  assert.deepEqual(calls.at(-1), { name: 'deleteMission', args: { adminId: ADMIN, id: 'new-mission' } });
});

test('Members hear about decisions on their account, and reporters when their report is closed', async () => {
  const { admin, sent } = fixture();

  await admin.post(`/users/${ADMIN}/suspension`, { reason: 'other', duration: '24h' }).expect(409);
  assert.deepEqual(sent, [], 'nothing is sent when the change is refused');

  await admin.post(`/users/${MEMBER}/suspension`, { reason: 'spam', duration: '7d', reportId: REPORT }).expect(201);
  assert.deepEqual(sent.splice(0), [['accountSuspended', MEMBER], ['reportReviewed', REPORTER]]);
  await admin.post(`/users/${MEMBER}/suspension`, { reason: 'spam', duration: '7d', reportId: REPORT }).expect(201);
  assert.deepEqual(sent.splice(0), [['accountSuspended', MEMBER]], 'a closed report is not announced twice');
  await admin.delete(`/users/${MEMBER}/suspension`).expect(204);
  assert.deepEqual(sent.splice(0), [['accountRestored', MEMBER]]);

  await admin.patch(`/reports/${REPORT}`, { status: 'open' }).expect(204);
  await admin.patch(`/reports/${REPORT}`, { status: 'reviewing' }).expect(204);
  assert.deepEqual(sent, [], 'only closing a report is announced');
  await admin.patch(`/reports/${REPORT}`, { status: 'dismissed' }).expect(204);
  await admin.patch(`/reports/${REPORT}`, { status: 'resolved' }).expect(204);
  assert.deepEqual(sent.splice(0), [['reportReviewed', REPORTER]]);

  await admin.patch('/missions/food', { status: 'published' }).expect(204);
  assert.deepEqual(sent, [], 'a mission published before is not announced again');
  await admin.patch('/missions/getting-around', { status: 'draft' }).expect(204);
  await admin.patch('/missions/getting-around', { status: 'published' }).expect(204);
  await admin.patch('/missions/getting-around', { status: 'draft' }).expect(204);
  await admin.patch('/missions/getting-around', { status: 'published' }).expect(204);
  assert.deepEqual(sent, [
    ['missionPublished', { id: 'getting-around', kind: 'deck', title: 'Getting around' }],
  ]);
});

test('Timed suspensions end by themselves', () => {
  const now = new Date('2026-12-17T12:00:00Z');
  assert.equal(effectiveStatus({ status: 'active' }, now), 'active');
  assert.equal(effectiveStatus({ status: 'suspended', suspended_until: null }, now), 'suspended');
  assert.equal(
    effectiveStatus({ status: 'suspended', suspended_until: '2026-12-18T12:00:00Z' }, now),
    'suspended',
  );
  assert.equal(
    effectiveStatus({ status: 'suspended', suspended_until: '2026-12-17T11:59:59Z' }, now),
    'active',
  );
});

test('A missing migration is reported as such, not as a crash', (t) => {
  t.mock.method(console, 'error', () => {});
  for (const code of ['42703', 'PGRST202', 'PGRST205']) {
    const err = databaseError({ code, message: 'missing' });
    assert.ok(err instanceof HttpError, code);
    assert.equal(err.status, 503);
    assert.equal(err.code, 'database_outdated');
  }
  const other = databaseError({ code: '23514', message: 'check failed' });
  assert.ok(!(other instanceof HttpError));
  assert.equal(other.message, 'Database error: check failed');
});
