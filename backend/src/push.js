import { readFileSync } from 'node:fs';

import { importPKCS8, SignJWT } from 'jose';
import { z } from 'zod';

const TOKEN_URL = 'https://oauth2.googleapis.com/token';
const SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

// The fields of a Firebase service-account key that sending needs.
const credentialsSchema = z.object({
  type: z.literal('service_account'),
  project_id: z.string().regex(/^[a-z0-9-]+$/),
  private_key_id: z.string().min(1),
  private_key: z.string().startsWith('-----BEGIN PRIVATE KEY-----'),
  client_email: z.email(),
});

/**
 * Reads the Firebase service-account key from FIREBASE_SERVICE_ACCOUNT (the
 * JSON itself, for hosts such as Render) or FIREBASE_SERVICE_ACCOUNT_FILE (a
 * path, for local development). Returns null when neither is set: the API
 * then runs without push notifications.
 */
export function loadFirebaseCredentials({ json, file }) {
  if (!json && !file) return null;
  let text = json;
  if (!text) {
    try {
      text = readFileSync(file, 'utf8');
    } catch {
      throw new Error(`FIREBASE_SERVICE_ACCOUNT_FILE: cannot read ${file}.`);
    }
  }
  let value;
  try {
    value = JSON.parse(text);
  } catch {
    throw new Error('The Firebase service-account key is not valid JSON.');
  }
  const parsed = credentialsSchema.safeParse(value);
  if (!parsed.success) {
    throw new Error(
      'The Firebase service-account key is incomplete. Download a new one from ' +
        'Firebase → Project settings → Service accounts → Generate new private key.',
    );
  }
  return parsed.data;
}

/** What Firebase said about one message. */
export const SendResult = Object.freeze({ sent: 'sent', unregistered: 'unregistered' });

function errorCode(body) {
  const details = body?.error?.details ?? [];
  return details.find((d) => d?.errorCode)?.errorCode ?? body?.error?.status ?? '';
}

/**
 * Sends messages through Firebase Cloud Messaging (HTTP v1 API).
 * `fetch` and `now` are swappable for tests.
 */
export function createFcmSender(credentials, { fetch = globalThis.fetch, now = Date.now } = {}) {
  const endpoint = `https://fcm.googleapis.com/v1/projects/${credentials.project_id}/messages:send`;
  let key;
  let cached = null; // { token, expiresAt }

  async function accessToken({ renew = false } = {}) {
    if (!renew && cached && cached.expiresAt > now() + 60_000) return cached.token;
    key ??= await importPKCS8(credentials.private_key, 'RS256');
    const issuedAt = Math.floor(now() / 1000);
    const assertion = await new SignJWT({ scope: SCOPE })
      .setProtectedHeader({ alg: 'RS256', typ: 'JWT', kid: credentials.private_key_id })
      .setIssuer(credentials.client_email)
      .setAudience(TOKEN_URL)
      .setIssuedAt(issuedAt)
      .setExpirationTime(issuedAt + 3600)
      .sign(key);
    const response = await fetch(TOKEN_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        assertion,
      }),
    });
    const body = await response.json().catch(() => ({}));
    if (!response.ok || !body.access_token) {
      cached = null;
      throw new Error(`Firebase sign-in failed (${response.status} ${body.error ?? ''}).`);
    }
    cached = { token: body.access_token, expiresAt: now() + (body.expires_in ?? 3600) * 1000 };
    return cached.token;
  }

  async function post(message, token) {
    return fetch(endpoint, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ message }),
    });
  }

  return {
    /**
     * Sends one message (to a `token` or a `topic`). Resolves to
     * SendResult.unregistered when the phone's token is no longer valid, so
     * the caller can forget it; throws on any other failure.
     */
    async send(message) {
      let response = await post(message, await accessToken());
      if (response.status === 401) {
        response = await post(message, await accessToken({ renew: true }));
      }
      if (response.ok) return SendResult.sent;
      const body = await response.json().catch(() => ({}));
      const code = errorCode(body);
      const badToken =
        code === 'UNREGISTERED' ||
        (code === 'INVALID_ARGUMENT' && message.token && /registration token/i.test(body?.error?.message ?? ''));
      if (badToken) return SendResult.unregistered;
      throw new Error(`Firebase refused a notification (${response.status} ${code}).`);
    },
  };
}
