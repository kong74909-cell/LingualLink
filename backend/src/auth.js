import { createRemoteJWKSet, decodeJwt, errors, jwtVerify } from 'jose';

import { HttpError } from './errors.js';

/**
 * When the member last typed their password in this session, in milliseconds,
 * or null. A renewed token keeps the time of the sign-in it came from.
 */
function passwordTime({ amr }) {
  const times = (Array.isArray(amr) ? amr : [])
    .filter((m) => m?.method === 'password' && Number.isFinite(m.timestamp))
    .map((m) => m.timestamp * 1000);
  return times.length ? Math.max(...times) : null;
}

/**
 * Checks Supabase Auth access tokens.
 *
 * New Supabase projects sign tokens with asymmetric keys published at
 * /auth/v1/.well-known/jwks.json, so tokens are checked locally with no extra
 * request. Projects on the legacy shared secret either set SUPABASE_JWT_SECRET
 * or fall back to asking Supabase Auth about the token (fetchUser).
 */
export function createTokenVerifier({ supabaseUrl, jwtSecret, fetchUser }) {
  const issuer = `${supabaseUrl}/auth/v1`;
  const secret = jwtSecret ? new TextEncoder().encode(jwtSecret) : null;
  const jwks = secret ? null : createRemoteJWKSet(new URL(`${issuer}/.well-known/jwks.json`));
  const options = { issuer, audience: 'authenticated' };

  return async function verifyToken(token) {
    let payload;
    try {
      ({ payload } = await jwtVerify(token, secret ?? jwks, options));
    } catch (err) {
      const legacyToken =
        err instanceof errors.JWKSNoMatchingKey || err instanceof errors.JOSEAlgNotAllowed;
      if (!secret && legacyToken && fetchUser) {
        const user = await fetchUser(token);
        if (!user) throw err;
        // Supabase has just said that this token is genuine.
        return { id: user.id, email: user.email ?? null, passwordAt: passwordTime(decodeJwt(token)) };
      }
      throw err;
    }
    if (payload.role !== 'authenticated' || typeof payload.sub !== 'string') {
      throw new Error('Not a signed-in user token');
    }
    return { id: payload.sub, email: payload.email ?? null, passwordAt: passwordTime(payload) };
  };
}

export function requireAuth(verifyToken) {
  return async (req, _res, next) => {
    const match = /^Bearer\s+(.+)$/i.exec(req.get('authorization') ?? '');
    if (!match) {
      return next(new HttpError(401, 'unauthenticated', 'Sign in to continue.'));
    }
    try {
      req.user = await verifyToken(match[1]);
      return next();
    } catch {
      return next(
        new HttpError(401, 'invalid_token', 'Your session has expired. Sign in again.'),
      );
    }
  };
}
