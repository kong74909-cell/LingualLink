import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import request from 'supertest';

import { createApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { perAddress, perMember } from '../src/limits.js';

const verifyToken = async (id) => ({ id, email: null });
const app = (options) =>
  createApp({ store: { listBlocks: async () => [], ping: async () => {} }, verifyToken, ...options });
const blocks = (server, member) =>
  request(server).get('/api/v1/safety/blocks').set('Authorization', `Bearer ${member}`);

/** What is left of a limit, and whose it is, from the RateLimit headers. */
function left(res, name) {
  const mine = (header) => (res.headers[header] ?? '').split(', ').find((h) => h.startsWith(`"${name}"`));
  return {
    remaining: Number(/r=(\d+)/.exec(mine('ratelimit'))?.[1]),
    whose: /pk=:([^:]+):/.exec(mine('ratelimit-policy'))?.[1],
  };
}

test('Members behind one address each have a limit of their own', async () => {
  const server = app();
  await blocks(server, 'aina').expect(200);
  const second = left(await blocks(server, 'aina').expect(200), 'member');
  const other = left(await blocks(server, 'sam').expect(200), 'member');
  assert.equal(second.remaining, 1498);
  assert.equal(other.remaining, 1499);
  assert.notEqual(second.whose, other.whose);
});

test('A limit that is used up answers like every other error', async () => {
  const server = express();
  server.use((req, _res, next) => {
    req.user = { id: req.get('member') };
    next();
  });
  server.use(perMember({ identifier: 'test', minutes: 1, limit: 1 }));
  server.get('/', (_req, res) => res.json({ ok: true }));
  const as = (member) => request(server).get('/').set('member', member);
  await as('aina').expect(200);
  const res = await as('aina').expect(429);
  assert.equal(res.body.error.code, 'too_many_requests');
  assert.match(res.body.error.message, /Wait a few minutes/);
  await as('sam').expect(200);
});

test('The health check of the host is never refused', async () => {
  const server = express();
  server.use('/api/', perAddress({ identifier: 'address', minutes: 1, limit: 1 }));
  server.use((_req, res) => res.json({ status: 'ok' }));
  for (let i = 0; i < 3; i++) await request(server).get('/api/v1/health').expect(200);
  // This one asks the database, so it counts.
  await request(server).get('/api/v1/health?deep=1').expect(200);
  await request(server).get('/api/v1/health?deep=1').expect(429);
  await request(server).get('/api/v1/health').expect(200);
});

test('The number of proxies decides whose address counts', async () => {
  const whose = async (server, forwarded) =>
    left(await request(server).get('/api/v1/health?deep=1').set('X-Forwarded-For', forwarded).expect(200), 'address').whose;
  const phones = ['203.0.113.7, 10.0.0.1', '203.0.113.8, 10.0.0.1'];
  // One too few: everyone has the address of the last proxy.
  const one = app();
  assert.equal(await whose(one, phones[0]), await whose(one, phones[1]));
  const two = app({ trustProxy: 2 });
  assert.notEqual(await whose(two, phones[0]), await whose(two, phones[1]));
  // Something made up in front of the real address changes nothing.
  assert.equal(await whose(two, `198.51.100.1, ${phones[0]}`), await whose(two, phones[0]));
});

test('The host sets the number of proxies', () => {
  const env = { SUPABASE_URL: 'https://example.supabase.co', SUPABASE_SERVICE_ROLE_KEY: 'x'.repeat(24) };
  assert.equal(loadConfig(env).trustProxy, 1);
  assert.equal(loadConfig({ ...env, TRUST_PROXY: '3' }).trustProxy, 3);
  assert.throws(() => loadConfig({ ...env, TRUST_PROXY: 'yes' }), /TRUST_PROXY/);
});

test('Only the admin panel’s own address may call the API from a browser', async () => {
  const panel = 'https://admin.example';
  const server = app({ corsOrigins: [panel] });
  const preflight = (origin) =>
    request(server)
      .options('/api/v1/admin/overview')
      .set({ Origin: origin, 'Access-Control-Request-Method': 'PATCH', 'Access-Control-Request-Headers': 'authorization' });
  const allowed = await preflight(panel).expect(204);
  assert.equal(allowed.headers['access-control-allow-origin'], panel);
  assert.equal(allowed.headers['access-control-allow-headers'], 'authorization');
  assert.match(allowed.headers['access-control-allow-methods'], /PATCH/);
  assert.equal(allowed.headers['access-control-max-age'], '7200');
  const other = await preflight('https://elsewhere.example');
  assert.equal(other.headers['access-control-allow-origin'], undefined);
  const none = await request(app()).get('/api/v1/health').set('Origin', panel).expect(200);
  assert.equal(none.headers['access-control-allow-origin'], undefined);
});
