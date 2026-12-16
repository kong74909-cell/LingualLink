import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import request from 'supertest';

import { ageOn } from '../src/validation.js';
import { fakeStore, PNG_BYTES, testApp, USER, validOnboarding } from './helpers.js';

const auth = { Authorization: 'Bearer good-token' };

describe('public endpoints', () => {
  it('reports health', async () => {
    const { app } = testApp();
    const res = await request(app).get('/api/v1/health?deep=1');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body, { status: 'ok' });
  });

  it('serves reference lists without signing in', async () => {
    const { app } = testApp();
    const res = await request(app).get('/api/v1/reference');
    assert.equal(res.status, 200);
    assert.equal(res.body.languages.length, 3);
    assert.match(res.headers['cache-control'], /max-age=300/);
  });

  it('answers unknown paths with a JSON 404', async () => {
    const { app } = testApp();
    const res = await request(app).get('/api/v1/nope');
    assert.equal(res.status, 404);
    assert.equal(res.body.error.code, 'not_found');
  });
});

describe('authentication', () => {
  it('rejects requests without a token', async () => {
    const { app } = testApp();
    const res = await request(app).get('/api/v1/users/me');
    assert.equal(res.status, 401);
    assert.equal(res.body.error.code, 'unauthenticated');
  });

  it('rejects an invalid token', async () => {
    const { app } = testApp();
    const res = await request(app).get('/api/v1/users/me').set('Authorization', 'Bearer forged');
    assert.equal(res.status, 401);
    assert.equal(res.body.error.code, 'invalid_token');
  });

  it('returns the signed-in user profile', async () => {
    const { app } = testApp();
    const res = await request(app).get('/api/v1/users/me').set(auth);
    assert.equal(res.status, 200);
    assert.equal(res.body.id, USER.id);
    assert.equal(res.body.email, USER.email);
    assert.equal(res.body.onboardingCompleted, false);
  });
});

describe('PUT /users/me/onboarding', () => {
  it('saves a valid profile and returns it', async () => {
    const { app, store } = testApp();
    const res = await request(app).put('/api/v1/users/me/onboarding').set(auth).send(validOnboarding());
    assert.equal(res.status, 200);
    assert.equal(res.body.onboardingCompleted, true);
    assert.equal(store.saved.onboarding.displayName, 'Aina');
  });

  it('trims the name before saving', async () => {
    const { app, store } = testApp();
    await request(app)
      .put('/api/v1/users/me/onboarding')
      .set(auth)
      .send(validOnboarding({ displayName: '  Aina  ' }));
    assert.equal(store.saved.onboarding.displayName, 'Aina');
  });

  const rejected = [
    ['an under-18 user', { dateOfBirth: `${new Date().getUTCFullYear() - 17}-01-01` }, 'dateOfBirth'],
    ['an impossible date', { dateOfBirth: '2001-02-30' }, 'dateOfBirth'],
    ['no spoken language', { speaks: [] }, 'speaks'],
    ['a language both spoken and learned', { learning: [{ languageId: 1, level: 'beginner' }] }, 'learning'],
    ['a learning level used for a spoken language', { speaks: [{ languageId: 1, level: 'beginner' }] }, 'speaks.0.level'],
    ['fewer than 3 interests', { interestIds: [1, 2] }, 'interestIds'],
    ['an unknown exchange type', { exchangeType: 'random' }, 'exchangeType'],
    ['a one-letter name', { displayName: 'A' }, 'displayName'],
  ];
  for (const [label, change, field] of rejected) {
    it(`rejects ${label}`, async () => {
      const { app, store } = testApp();
      const res = await request(app)
        .put('/api/v1/users/me/onboarding')
        .set(auth)
        .send(validOnboarding(change));
      assert.equal(res.status, 422);
      assert.equal(res.body.error.code, 'invalid_input');
      assert.ok(
        res.body.error.details.some((d) => d.field === field),
        `expected an error on ${field}, got ${JSON.stringify(res.body.error.details)}`,
      );
      assert.equal(store.saved.onboarding, null);
    });
  }

  it('blocks suspended accounts', async () => {
    const { app } = testApp({ store: fakeStore({ status: 'suspended' }) });
    const res = await request(app).put('/api/v1/users/me/onboarding').set(auth).send(validOnboarding());
    assert.equal(res.status, 403);
    assert.equal(res.body.error.code, 'account_suspended');
  });

  it('rejects malformed JSON', async () => {
    const { app } = testApp();
    const res = await request(app)
      .put('/api/v1/users/me/onboarding')
      .set(auth)
      .set('Content-Type', 'application/json')
      .send('{"displayName":');
    assert.equal(res.status, 400);
    assert.equal(res.body.error.code, 'invalid_json');
  });
});

describe('profile photo', () => {
  it('accepts a PNG and returns its URL', async () => {
    const { app, store } = testApp();
    const res = await request(app)
      .post('/api/v1/users/me/avatar')
      .set(auth)
      .attach('avatar', PNG_BYTES, { filename: 'me.png', contentType: 'image/png' });
    assert.equal(res.status, 201);
    assert.match(res.body.avatarUrl, /\.png$/);
    assert.equal(store.saved.avatar.type, 'png');
  });

  it('checks the file bytes, not the claimed type', async () => {
    const { app, store } = testApp();
    const res = await request(app)
      .post('/api/v1/users/me/avatar')
      .set(auth)
      .attach('avatar', Buffer.from('<svg></svg>'), { filename: 'me.png', contentType: 'image/png' });
    assert.equal(res.status, 415);
    assert.equal(store.saved.avatar, null);
  });

  it('rejects photos over 2 MB', async () => {
    const { app } = testApp();
    const big = Buffer.concat([PNG_BYTES, Buffer.alloc(2 * 1024 * 1024)]);
    const res = await request(app)
      .post('/api/v1/users/me/avatar')
      .set(auth)
      .attach('avatar', big, { filename: 'me.png', contentType: 'image/png' });
    assert.equal(res.status, 413);
    assert.equal(res.body.error.code, 'file_too_large');
  });

  it('requires a file', async () => {
    const { app } = testApp();
    const res = await request(app).post('/api/v1/users/me/avatar').set(auth);
    assert.equal(res.status, 400);
  });

  it('removes the photo', async () => {
    const { app, store } = testApp();
    const res = await request(app).delete('/api/v1/users/me/avatar').set(auth);
    assert.equal(res.status, 204);
    assert.equal(store.saved.removed, true);
  });
});

describe('ageOn', () => {
  it('counts a birthday that has not happened yet this year', () => {
    const today = new Date(Date.UTC(2026, 11, 16));
    assert.equal(ageOn('2008-12-16', today), 18);
    assert.equal(ageOn('2008-12-17', today), 17);
  });
});
