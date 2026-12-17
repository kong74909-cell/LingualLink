import assert from 'node:assert/strict';
import test from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { HttpError } from '../src/errors.js';
import { databaseError, effectiveStatus } from '../src/store/supabase-store.js';

const ADMIN = '6b1d6f9e-0000-4000-8000-0000000000a1';
const MEMBER = '6b1d6f9e-0000-4000-8000-000000000002';
const REPORT = '6b1d6f9e-0000-4000-8000-0000000000f1';

/** A store with one admin and one member that records every admin call. */
function fixture() {
  const calls = [];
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
    adminSuspend: record('suspend', ({ userId }) => {
      if (userId === ADMIN) throw new HttpError(409, 'cannot_suspend_self', 'No.');
      return { id: 'sanction', endsAt: null };
    }),
    adminLiftSuspension: record('lift'),
    adminSetReportStatus: record('setReport'),
  };
  const api = request(createApp({ store, verifyToken: async (id) => ({ id, email: `${id}@test` }) }));
  const as = (id) => ({
    get: (path) => api.get(`/api/v1/admin${path}`).set('Authorization', `Bearer ${id}`),
    post: (path, body) => api.post(`/api/v1/admin${path}`).set('Authorization', `Bearer ${id}`).send(body),
    patch: (path, body) => api.patch(`/api/v1/admin${path}`).set('Authorization', `Bearer ${id}`).send(body),
    delete: (path, body) => api.delete(`/api/v1/admin${path}`).set('Authorization', `Bearer ${id}`).send(body),
  });
  return { api, calls, admin: as(ADMIN), member: as(MEMBER) };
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
