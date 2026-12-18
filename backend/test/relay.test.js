import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { createRelay, DEFAULT_STUN } from '../src/relay.js';

const KEY = 'key0123456789abcdef';
const TOKEN = 'secret-token-0123456789abcdef';
const BASE = `https://rtc.live.cloudflare.com/v1/turn/keys/${KEY}/credentials`;

function cloudflareReply(n) {
  return {
    iceServers: [
      { urls: ['stun:stun.cloudflare.com:3478', 'stun:stun.cloudflare.com:53'] },
      {
        urls: [
          'turn:turn.cloudflare.com:3478?transport=udp',
          'turn:turn.cloudflare.com:53?transport=udp',
          'turns:turn.cloudflare.com:443?transport=tcp',
        ],
        username: `user-${n}`,
        credential: `password-${n}`,
      },
    ],
  };
}

function fakeCloudflare(answer = (n) => ({ status: 201, body: cloudflareReply(n) })) {
  const calls = [];
  const logs = [];
  let issued = 0;
  const fetch = async (url, init) => {
    calls.push({ url, ...init });
    if (url.endsWith('/revoke')) return new Response(null, { status: 204 });
    const { status, body, error } = answer(++issued);
    if (error) throw error;
    return new Response(JSON.stringify(body), { status });
  };
  const log = { error: (m) => logs.push(m) };
  const relay = createRelay({ cloudflare: { keyId: KEY, apiToken: TOKEN }, fetch, log });
  return { relay, calls, logs };
}

test('Each person gets their own relay password, and the key only goes to Cloudflare', async () => {
  const { relay, calls } = fakeCloudflare();
  assert.equal(relay.kind, 'cloudflare');
  const { servers, passwords } = await relay.forCall('session-1');
  assert.deepEqual([...passwords].sort(), ['user-1', 'user-2']);

  assert.equal(calls.length, 2);
  for (const call of calls) {
    assert.equal(call.url, `${BASE}/generate-ice-servers`);
    assert.equal(call.method, 'POST');
    assert.equal(call.headers.authorization, `Bearer ${TOKEN}`);
    assert.deepEqual(JSON.parse(call.body), { ttl: 4 * 60 * 60 });
  }
  assert.equal(servers.length, 2);
  const turn = servers.map((list) => list.find((s) => s.username));
  assert.deepEqual(turn.map((s) => s.username).sort(), ['user-1', 'user-2']);
  // Port 53 is dropped: phones and browsers refuse it.
  assert.deepEqual(turn[0].urls, ['turn:turn.cloudflare.com:3478?transport=udp', 'turns:turn.cloudflare.com:443?transport=tcp']);
  assert.deepEqual(servers[0][0].urls, ['stun:stun.cloudflare.com:3478']);
  assert.ok(!JSON.stringify(servers).includes(TOKEN) && !JSON.stringify(servers).includes(KEY));

  // Hanging up cancels both passwords.
  assert.deepEqual(await relay.release(passwords), [true, true]);
  const revoked = calls.slice(2);
  assert.deepEqual(revoked.map((c) => c.url).sort(), [`${BASE}/user-1/revoke`, `${BASE}/user-2/revoke`]);
  assert.ok(revoked.every((c) => c.method === 'POST' && c.headers.authorization === `Bearer ${TOKEN}`));
});

test('When Cloudflare fails, the call still gets STUN, and the log never shows the key', async () => {
  const timeout = Object.assign(new Error('The operation was aborted due to timeout'), { name: 'TimeoutError' });
  const failures = [
    [{ status: 401, body: { error: 'nope' } }, 'Cloudflare answered 401'],
    [{ status: 201, body: { iceServers: 'wrong' } }, 'an unexpected reply'],
    [{ status: 201, body: { iceServers: [{ urls: 'stun:stun.cloudflare.com:3478' }] } }, 'a reply without a relay password'],
    [{ error: timeout }, 'no answer within 4 s'],
    [{ error: new TypeError('fetch failed') }, 'network error'],
  ];
  for (const [answer, reason] of failures) {
    const { relay, logs } = fakeCloudflare(() => answer);
    const { servers, passwords } = await relay.forCall('session-2');
    assert.deepEqual(servers, [[{ urls: DEFAULT_STUN }], [{ urls: DEFAULT_STUN }]]);
    assert.deepEqual(passwords, []);
    assert.equal(logs.length, 2);
    assert.match(logs[0], new RegExp(`Relay password not issued \\(${reason}`));
    assert.ok(logs.every((m) => !m.includes(TOKEN)));
  }

  // One person can still get a password when the other does not.
  const { relay } = fakeCloudflare((n) => (n === 1 ? { status: 503, body: {} } : { status: 201, body: cloudflareReply(n) }));
  const { servers } = await relay.forCall('session-3');
  assert.deepEqual(servers[0], [{ urls: DEFAULT_STUN }]);
  assert.equal(servers[1][1].username, 'user-2');
});

test('Without a relay calls get STUN; coturn passwords follow its REST scheme', async () => {
  const plain = createRelay();
  assert.equal(plain.kind, 'none');
  const { servers, passwords } = await plain.forCall('s');
  assert.deepEqual(servers, [[{ urls: DEFAULT_STUN }], [{ urls: DEFAULT_STUN }]]);
  assert.deepEqual(await plain.release(passwords), []);

  const secret = 'coturn-shared-secret';
  const coturn = createRelay({
    stunUrl: 'stun:stun.example.com:3478',
    coturn: { urls: ['turn:relay.example.com:3478', 'turns:relay.example.com:5349'], secret },
    now: () => 1_000_000,
  });
  assert.equal(coturn.kind, 'coturn');
  const [first, second] = (await coturn.forCall('session-4')).servers;
  const username = `${1000 + 4 * 60 * 60}:session-4`;
  assert.deepEqual(first, [
    { urls: 'stun:stun.example.com:3478' },
    {
      urls: ['turn:relay.example.com:3478', 'turns:relay.example.com:5349'],
      username,
      credential: createHmac('sha1', secret).update(username).digest('base64'),
    },
  ]);
  assert.deepEqual(second, first);
});
