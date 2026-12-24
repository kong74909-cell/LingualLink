import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import { generateKeyPair, SignJWT } from 'jose';

import { createTokenVerifier } from '../src/auth.js';
import { loadConfig } from '../src/config.js';

const supabaseUrl = 'https://example.supabase.co';
const jwtSecret = 'test-secret-that-is-long-enough-1234567890';
const key = new TextEncoder().encode(jwtSecret);

function token({ issuer = `${supabaseUrl}/auth/v1`, audience = 'authenticated', role = 'authenticated', expires = '5m', amr } = {}) {
  return new SignJWT({ role, email: 'aina@example.com', amr })
    .setProtectedHeader({ alg: 'HS256' })
    .setSubject('user-1')
    .setIssuer(issuer)
    .setAudience(audience)
    .setIssuedAt()
    .setExpirationTime(expires)
    .sign(key);
}

describe('createTokenVerifier with a shared secret', () => {
  const verify = createTokenVerifier({ supabaseUrl, jwtSecret });

  it('accepts a valid user token', async () => {
    assert.deepEqual(await verify(await token()), { id: 'user-1', email: 'aina@example.com', passwordAt: null });
  });

  it('knows when the password was last entered', async () => {
    const passwordAt = async (amr) => (await verify(await token({ amr }))).passwordAt;
    assert.equal(await passwordAt([{ method: 'password', timestamp: 1000 }]), 1000000);
    assert.equal(await passwordAt([{ method: 'password', timestamp: 1000 }, { method: 'password', timestamp: 2000 }]), 2000000);
    // Opening a link from an email is not entering a password.
    assert.equal(await passwordAt([{ method: 'otp', timestamp: 1000 }]), null);
    assert.equal(await passwordAt(['password']), null);
    assert.equal(await passwordAt('password'), null);
  });

  it('reads it from a token that only Supabase can check too, once it has', async (t) => {
    t.mock.method(globalThis, 'fetch', async () => Response.json({ keys: [] }));
    const old = createTokenVerifier({
      supabaseUrl,
      fetchUser: async () => ({ id: 'user-1', email: 'aina@example.com' }),
    });
    const { privateKey } = await generateKeyPair('ES256');
    const unknown = await new SignJWT({ amr: [{ method: 'password', timestamp: 1000 }] })
      .setProtectedHeader({ alg: 'ES256' })
      .sign(privateKey);
    assert.deepEqual(await old(unknown), { id: 'user-1', email: 'aina@example.com', passwordAt: 1000000 });
  });

  it('rejects an expired token', async () => {
    const expired = await new SignJWT({ role: 'authenticated' })
      .setProtectedHeader({ alg: 'HS256' })
      .setSubject('user-1')
      .setIssuer(`${supabaseUrl}/auth/v1`)
      .setAudience('authenticated')
      .setIssuedAt(Math.floor(Date.now() / 1000) - 7200)
      .setExpirationTime(Math.floor(Date.now() / 1000) - 3600)
      .sign(key);
    await assert.rejects(verify(expired));
  });

  it('rejects a token from another project', async () => {
    await assert.rejects(verify(await token({ issuer: 'https://other.supabase.co/auth/v1' })));
  });

  it('rejects the anonymous role', async () => {
    await assert.rejects(verify(await token({ role: 'anon' })));
  });

  it('rejects a token signed with another secret', async () => {
    const forged = await new SignJWT({ role: 'authenticated' })
      .setProtectedHeader({ alg: 'HS256' })
      .setSubject('user-1')
      .setIssuer(`${supabaseUrl}/auth/v1`)
      .setAudience('authenticated')
      .setExpirationTime('5m')
      .sign(new TextEncoder().encode('another-secret-that-is-also-long-123456'));
    await assert.rejects(verify(forged));
  });
});

describe('loadConfig', () => {
  it('explains which settings are missing', () => {
    assert.throws(() => loadConfig({}), /SUPABASE_URL.*SUPABASE_SERVICE_ROLE_KEY/);
  });

  it('treats empty values as unset and splits CORS origins', () => {
    const config = loadConfig({
      SUPABASE_URL: 'https://example.supabase.co/',
      SUPABASE_SERVICE_ROLE_KEY: 'x'.repeat(40),
      SUPABASE_JWT_SECRET: '',
      CORS_ORIGINS: 'http://localhost:5173, https://admin.example.com',
    });
    assert.equal(config.supabaseUrl, 'https://example.supabase.co');
    assert.equal(config.jwtSecret, undefined);
    assert.deepEqual(config.corsOrigins, ['http://localhost:5173', 'https://admin.example.com']);
    assert.equal(config.port, 8080);
  });
});
