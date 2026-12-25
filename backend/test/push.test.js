import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import test from 'node:test';

import { importSPKI, jwtVerify } from 'jose';

import { createNotifier, fcmMessage, MESSAGES, MISSIONS_TOPIC } from '../src/notifications.js';
import { createFcmSender, loadFirebaseCredentials, SendResult } from '../src/push.js';

// A throwaway key pair: the tests never reach Google.
const { privateKey, publicKey } = generateKeyPairSync('rsa', {
  modulusLength: 2048,
  privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  publicKeyEncoding: { type: 'spki', format: 'pem' },
});

const credentials = {
  type: 'service_account',
  project_id: 'lingualink-test',
  private_key_id: 'key-1',
  private_key: privateKey,
  client_email: 'sender@lingualink-test.iam.gserviceaccount.com',
};

const json = (status, body) => new Response(JSON.stringify(body), { status });

/** Plays Google: hands out access tokens and answers sends from `replies`. */
function fakeGoogle(replies = []) {
  const requests = [];
  let issued = 0;
  async function fetch(url, init) {
    requests.push({ url, init });
    if (url === 'https://oauth2.googleapis.com/token') {
      issued += 1;
      return json(200, { access_token: `access-${issued}`, expires_in: 3600 });
    }
    return replies.shift() ?? json(200, { name: 'projects/lingualink-test/messages/1' });
  }
  return { fetch, requests, sends: () => requests.filter((r) => r.url.includes('fcm.googleapis.com')) };
}

test('The service-account key is read from the environment and checked', () => {
  assert.equal(loadFirebaseCredentials({}), null, 'no key: notifications are off');
  assert.deepEqual(loadFirebaseCredentials({ json: JSON.stringify({ ...credentials, extra: 1 }) }), credentials);
  assert.throws(() => loadFirebaseCredentials({ json: '{nope' }), /not valid JSON/);
  assert.throws(
    () => loadFirebaseCredentials({ json: JSON.stringify({ ...credentials, private_key: 'x' }) }),
    /incomplete/,
  );
  assert.throws(() => loadFirebaseCredentials({ file: 'Z:/missing/key.json' }), /cannot read/);
});

test('Messages are sent with a signed, cached access token', async () => {
  const google = fakeGoogle();
  let clock = Date.UTC(2026, 11, 17);
  const sender = createFcmSender(credentials, { fetch: google.fetch, now: () => clock });

  assert.equal(await sender.send({ token: 'phone-1', notification: { title: 'Hi' } }), SendResult.sent);
  const [signIn, send] = google.requests;
  const assertion = new URLSearchParams(signIn.init.body.toString()).get('assertion');
  const { payload, protectedHeader } = await jwtVerify(assertion, await importSPKI(publicKey, 'RS256'), {
    issuer: credentials.client_email,
    audience: 'https://oauth2.googleapis.com/token',
    currentDate: new Date(clock),
  });
  assert.equal(payload.scope, 'https://www.googleapis.com/auth/firebase.messaging');
  assert.equal(protectedHeader.kid, 'key-1');
  assert.equal(send.url, 'https://fcm.googleapis.com/v1/projects/lingualink-test/messages:send');
  assert.equal(send.init.headers.Authorization, 'Bearer access-1');
  assert.deepEqual(JSON.parse(send.init.body), { message: { token: 'phone-1', notification: { title: 'Hi' } } });

  await sender.send({ token: 'phone-2' });
  assert.equal(google.requests.length, 3, 'the access token is reused');
  clock += 3600 * 1000;
  await sender.send({ token: 'phone-3' });
  assert.equal(google.sends().at(-1).init.headers.Authorization, 'Bearer access-2', 'and renewed before it expires');
});

test('Firebase answers are turned into results', async () => {
  const unregistered = json(404, {
    error: { status: 'NOT_FOUND', details: [{ '@type': 'type.googleapis.com/google.firebase.fcm.v1.FcmError', errorCode: 'UNREGISTERED' }] },
  });
  const badToken = json(400, { error: { status: 'INVALID_ARGUMENT', message: 'The registration token is not a valid FCM registration token' } });
  const badMessage = json(400, { error: { status: 'INVALID_ARGUMENT', message: 'Invalid value at message.android.ttl' } });
  const google = fakeGoogle([json(401, {}), json(200, {}), unregistered, badToken, badMessage, json(503, {})]);
  const sender = createFcmSender(credentials, { fetch: google.fetch });

  assert.equal(await sender.send({ token: 'a' }), SendResult.sent, 'a refused access token is renewed once');
  assert.equal(google.sends()[1].init.headers.Authorization, 'Bearer access-2');
  assert.equal(await sender.send({ token: 'b' }), SendResult.unregistered);
  assert.equal(await sender.send({ token: 'c' }), SendResult.unregistered);
  await assert.rejects(sender.send({ token: 'd' }), /refused a notification \(400 INVALID_ARGUMENT\)/);
  await assert.rejects(sender.send({ topic: 'missions' }), /503/);
});

test('Each notification reaches every phone of its member, and dead phones are forgotten', async () => {
  const sent = [];
  const forgotten = [];
  const logged = [];
  const store = {
    async listPushTokens(userId) {
      return userId === 'aina' ? ['phone-1', 'old-phone'] : [];
    },
    async forgetPushToken(token) {
      forgotten.push(token);
    },
  };
  const sender = {
    async send(message) {
      sent.push(message);
      if (message.token === 'old-phone') return SendResult.unregistered;
      if (message.topic) throw new Error('Firebase is down');
      return SendResult.sent;
    },
  };
  const notify = createNotifier({ store, sender, log: { error: (m) => logged.push(m) } });

  notify.partnerFound('aina', 'Malay', 23_400);
  notify.accountRestored('nobody');
  notify.missionPublished({ id: 'travel', kind: 'mission', title: 'Planning a Trip' });
  await notify.settled();

  const to = (target) => sent.find((m) => (m.token ?? m.topic) === target);
  assert.deepEqual(sent.map((m) => m.token ?? m.topic).sort(), ['missions', 'old-phone', 'phone-1']);
  assert.deepEqual(to('phone-1'), {
    token: 'phone-1',
    notification: {
      title: 'Partner found',
      body: 'Someone is ready to practise Malay with you. Open LinguaLink to accept.',
    },
    data: { type: 'match_found' },
    android: {
      priority: 'HIGH',
      ttl: '23s',
      notification: { tag: 'match', channel_id: 'lingualink_updates', icon: 'ic_notification', color: '#A3E635' },
    },
  });
  assert.deepEqual(to(MISSIONS_TOPIC).data, { type: 'mission', missionId: 'travel' });
  assert.equal(to(MISSIONS_TOPIC).notification.body, 'Planning a Trip');
  assert.deepEqual(forgotten, ['old-phone']);
  assert.deepEqual(logged, ['Notification not sent: Firebase is down'], 'a failure is logged, never thrown');
});

test('Notifications never name a partner or say what happened to a report', () => {
  const texts = [
    MESSAGES.partnerFound('Malay'),
    MESSAGES.accountSuspended(),
    MESSAGES.accountRestored(),
    MESSAGES.appealReviewed(),
    MESSAGES.reportReviewed(),
    MESSAGES.friendMessage('chat-1'),
    MESSAGES.friendRequested(),
    MESSAGES.friendAccepted(),
  ].map((m) => `${m.title} ${m.body}`);
  for (const text of texts) assert.doesNotMatch(text, /suspended them|blocked|dismissed|resolved|rejected/i);
  assert.equal(MESSAGES.missionPublished({ id: 'x', kind: 'deck', title: 'Getting around' }).title, 'New vocabulary deck');
  assert.equal(fcmMessage({ topic: 't' }, MESSAGES.reportReviewed()).android.ttl, undefined);
});
