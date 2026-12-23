import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { createSupabaseStore } from '../src/store/supabase-store.js';
import { testDatabase } from './database.js';

const db = await testDatabase();
const aina = randomUUID();
await db.addMember(aina, 'Aina');

let status = 'active';
let outdated = false;
// The profile and account come from Supabase's own clients; the location runs
// on the real SQL.
const profile = {
  id: aina, display_name: 'Aina', country: 'Japan', status: 'active', onboarding_completed_at: '2026-12-01',
  user_languages: [], user_interests: [], user_goals: [],
};
const supabase = {
  rpc: (name, args) => outdated && name.startsWith('member_location')
    ? { data: null, error: { code: 'PGRST202', message: `Could not find the function public.${name}` } }
    : db.rpc(name, args),
  from: () => {
    const query = { select: () => query, eq: () => query, maybeSingle: async () => ({ data: profile, error: null }) };
    return query;
  },
  auth: { admin: { getUserById: async () => ({ data: { user: { user_metadata: { nickname: 'Mochi' } } }, error: null }) } },
  storage: { from: () => ({}) },
};
const store = { ...createSupabaseStore(supabase, { avatarBucket: 'avatars' }), getAccountStatus: async () => status };
const app = createApp({ store, verifyToken: async (id) => ({ id, email: null }) });
const call = (method, body) => {
  const sent = request(app)[method]('/api/v1/users/me/location').set('Authorization', `Bearer ${aina}`);
  return body ? sent.send(body) : sent;
};
const shown = async () => (await request(app).get('/api/v1/users/me').set('Authorization', `Bearer ${aina}`).expect(200)).body.location;
const kl = { city: 'Kuala Lumpur', country: 'Malaysia', lat: 3.1412345, lon: 101.6865432 };

test('A member shows a city, changes it and takes it back', async () => {
  assert.equal(await shown(), null);
  const { body } = await call('put', kl).expect(200);
  assert.deepEqual({ ...body.location, updatedAt: undefined },
    { city: 'Kuala Lumpur', country: 'Malaysia', lat: 3.1, lon: 101.7, updatedAt: undefined });
  assert.ok(Date.now() - Date.parse(body.location.updatedAt) < 60_000);
  assert.deepEqual(await shown(), body.location);

  await call('put', { country: 'Japan', lat: 35.68, lon: 139.69 }).expect(200);
  assert.equal((await shown()).city, null);
  // Only the latest one is kept.
  assert.equal((await db.query('select count(*)::int as n from member_locations'))[0].n, 1);

  await call('delete').expect(204);
  assert.equal(await shown(), null);
  await call('delete').expect(204);
});

test('An exact position cannot be stored, not even by the API itself', async () => {
  await store.saveLocation(aina, kl);
  const [row] = await db.query('select lat::text, lon::text from member_locations');
  assert.deepEqual(row, { lat: '3.1', lon: '101.7' });
  await store.removeLocation(aina);
});

test('Only names of places are shown to strangers', async () => {
  for (const city of ["St. John's", 'Washington, D.C.', 'São Paulo', '東京', 'கோலாலம்பூர்', 'Aix-en-Provence']) {
    assert.equal((await call('put', { ...kl, city }).expect(200)).body.location.city, city);
  }
  // The country still shows when the city is not a name.
  for (const city of ['call 012 345 6789', 'www.example.com', '<b>KL</b>', 'x'.repeat(61), '', 7, null]) {
    assert.equal((await call('put', { ...kl, city }).expect(200)).body.location.city, null, String(city));
  }
  for (const bad of [{ country: 'visit spam.com' }, { country: '' }, { lat: 91 }, { lon: -181 }, { lat: '3' }, { address: '1 Jalan Raja' }]) {
    assert.ok([400, 422].includes((await call('put', { ...kl, ...bad })).status), JSON.stringify(bad));
  }
  await call('delete').expect(204);
});

test('A suspended member can only take the city back', async () => {
  await call('put', kl).expect(200);
  status = 'suspended';
  await call('put', kl).expect(403);
  await call('delete').expect(204);
  status = 'active';
  await request(app).put('/api/v1/users/me/location').send(kl).expect(401);
});

test('Everything else works before the migration has been run', async () => {
  outdated = true;
  assert.equal(await shown(), null);
  assert.equal((await call('put', kl).expect(503)).body.error.code, 'database_outdated');
  outdated = false;
});

test('Only the API can read locations, they go with the account, and the file can run twice', async () => {
  await call('put', kl).expect(200);
  await db.script(readFileSync(new URL('../../supabase/migrations/0012_member_locations.sql', import.meta.url), 'utf8'));
  assert.equal((await shown()).city, 'Kuala Lumpur');
  for (const role of ['anon', 'authenticated']) {
    assert.equal((await db.rpc('member_location', { p_user: aina }, role)).error?.code, '42501');
    const [{ open }] = await db.query(`select has_table_privilege($1, 'member_locations', 'select') as open`, [role]);
    assert.equal(open, false);
  }
  await db.query('delete from auth.users where id = $1', [aina]);
  assert.equal((await db.query('select count(*)::int as n from member_locations'))[0].n, 0);
});
