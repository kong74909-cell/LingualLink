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
    assert.deepEqual(res.body.languages.map((l) => l.code), ['en', 'ms', 'ja', 'ko']);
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
    ['a language to learn listed twice', { learning: [{ languageId: 5, level: 'beginner' }, { languageId: 5, level: 'advanced' }] }, 'learning'],
    ['a language to learn without practice lessons', { learning: [{ languageId: 6, level: 'beginner' }] }, 'learning'],
    ['an unknown language to learn', { learning: [{ languageId: 99, level: 'beginner' }] }, 'learning'],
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

  it('lets a member keep a language chosen before it needed practice lessons', async () => {
    const { app, store } = testApp();
    const korean = { languageId: 6, level: 'beginner' };
    const japanese = { languageId: 5, level: 'beginner' };
    const save = (learning) =>
      request(app).put('/api/v1/users/me/onboarding').set(auth).send(validOnboarding({ learning }));
    store.saved.onboarding = validOnboarding({ learning: [korean] });
    await save([{ ...korean, level: 'advanced' }, japanese]).expect(200);
    await save([japanese]).expect(200);
    // Once it has been removed it cannot come back.
    await save([japanese, korean]).expect(422);
    assert.deepEqual(store.saved.onboarding.learning, [japanese]);
  });

  it('lets a member learn a language they speak', async () => {
    const { app, store } = testApp();
    const learning = [{ languageId: 1, level: 'advanced' }];
    await request(app).put('/api/v1/users/me/onboarding').set(auth).send(validOnboarding({ learning })).expect(200);
    assert.deepEqual(store.saved.onboarding.learning, learning);
    assert.equal(store.saved.onboarding.speaks[0].languageId, 1);
  });

  it('lets members speak languages without practice lessons', async () => {
    const { app } = testApp();
    const speaks = [{ languageId: 6, level: 'native' }];
    await request(app)
      .put('/api/v1/users/me/onboarding')
      .set(auth)
      .send(validOnboarding({ speaks }))
      .expect(200);
  });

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

describe('push notification tokens', () => {
  const token = 'fcm-token_' + 'a1:B2-c3'.repeat(20);

  it('saves the phone, for suspended accounts too', async () => {
    const { app, store } = testApp({ store: fakeStore({ status: 'suspended' }) });
    const res = await request(app).put('/api/v1/users/me/push-token').set(auth).send({ token });
    assert.equal(res.status, 204);
    assert.deepEqual(store.saved.pushTokens.get(token), { userId: USER.id, platform: 'android' });
  });

  it('refuses anything that is not a token', async () => {
    const { app, store } = testApp();
    for (const body of [{}, { token: 'short' }, { token: `${token} <script>` }, { token, platform: 'web' }, { token, userId: 'x' }]) {
      const res = await request(app).put('/api/v1/users/me/push-token').set(auth).send(body);
      assert.equal(res.status, 422, JSON.stringify(body));
    }
    assert.equal(store.saved.pushTokens.size, 0);
    const anonymous = await request(app).put('/api/v1/users/me/push-token').send({ token });
    assert.equal(anonymous.status, 401);
  });

  it('removes only the signed-in member\'s phone', async () => {
    const { app, store } = testApp();
    store.saved.pushTokens.set(token, { userId: 'someone-else', platform: 'android' });
    await request(app).delete('/api/v1/users/me/push-token').set(auth).send({ token }).expect(204);
    assert.equal(store.saved.pushTokens.size, 1);
    await request(app).put('/api/v1/users/me/push-token').set(auth).send({ token }).expect(204);
    await request(app).delete('/api/v1/users/me/push-token').set(auth).send({ token }).expect(204);
    assert.equal(store.saved.pushTokens.size, 0);
  });
});

describe('ageOn', () => {
  it('counts a birthday that has not happened yet this year', () => {
    const today = new Date(Date.UTC(2026, 11, 16));
    assert.equal(ageOn('2008-12-16', today), 18);
    assert.equal(ageOn('2008-12-17', today), 17);
  });
});
