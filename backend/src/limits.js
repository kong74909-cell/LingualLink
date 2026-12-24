import { rateLimit } from 'express-rate-limit';

const MINUTE = 60 * 1000;
const TOO_MANY = {
  code: 'too_many_requests',
  message: 'Too many requests. Wait a few minutes and try again.',
};

function limiter({ minutes, limit, error = TOO_MANY, ...options }) {
  return rateLimit({
    windowMs: minutes * MINUTE,
    limit,
    standardHeaders: 'draft-8',
    legacyHeaders: false,
    message: { error },
    ...options,
  });
}

/**
 * Counts what each member does. Phones on the same Wi-Fi share an address, so
 * counting addresses would let one of them use up the limit of the others.
 * Goes after requireAuth.
 */
export function perMember(options) {
  return limiter({ ...options, keyGenerator: (req) => req.user.id });
}

/**
 * Counts everything from one address, also from people who are not signed in.
 * It is high, because a whole classroom can share one. The host's own health
 * check asks every few seconds and must always get an answer.
 */
export function perAddress(options) {
  return limiter({
    ...options,
    skip: (req) => req.path === '/v1/health' && req.query.deep === undefined,
  });
}
