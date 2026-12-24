import { Router } from 'express';
import { z } from 'zod';
import { HttpError } from '../errors.js';
import { searchEntry } from '../matching.js';
import { MISSION_ID } from '../missions.js';
import { EXCHANGE_TYPES, parseBody } from '../validation.js';

const request = z.discriminatedUnion('mode', [
  z.strictObject({ mode: z.literal('quick'), lesson:z.string().regex(MISSION_ID).optional(), languageId: z.int().positive().optional() }),
  z.strictObject({
    mode: z.literal('preference'),
    languageId: z.int().positive(),
    exchange: z.enum(EXCHANGE_TYPES),
    level: z.enum(['any', 'fluent', 'beginner', 'intermediate', 'advanced']),
    topics: z.array(z.int().positive()).max(50),
  }),
]);

const callEvent = z.discriminatedUnion('type', [
  z.strictObject({ type: z.literal('chat'), text: z.string().trim().min(1).max(1000) }),
  z.strictObject({ type: z.literal('ready') }),
  z.strictObject({ type: z.literal('media'), connected:z.boolean(), sequence:z.int().positive(),
    offset:z.int().min(-720).max(840) }),
  z.strictObject({ type: z.literal('offer'), sdp: z.string().min(1).max(64000) }),
  z.strictObject({ type: z.literal('answer'), sdp: z.string().min(1).max(64000) }),
  z.strictObject({
    type: z.literal('ice'),
    candidate: z.string().min(1).max(2048),
    mid: z.string().max(64).nullable(),
    index: z.int().nonnegative().nullable(),
  }),
]);

export function matchRoutes(store, matching) {
  const router = Router();
  router.use((_req,res,next) => { res.set('Cache-Control','no-store'); next(); });

  router.param('ticket', (_req,_res,next,ticket) => {
    if (!z.uuid().safeParse(ticket).success) throw new HttpError(422, 'invalid_ticket', 'Invalid ticket.');
    next();
  });

  router.put('/', async (req,res) => {
    const input = parseBody(request,req.body);
    const profile = await store.getProfile(req.user.id,req.user.email);
    res.json(await matching.join(req.user.id, searchEntry(profile,input)));
  });

  router.get('/status', async (_req,res) => {
    res.json(await matching.status());
  });

  router.get('/:ticket', async (req,res) => {
    const after = Number(req.query.after || 0);
    if (!Number.isInteger(after) || after < 0 || after > 2147483647) {
      throw new HttpError(422, 'invalid_cursor', 'Invalid event cursor.');
    }
    const answer = await matching.poll(req.user.id, req.params.ticket, { since: req.query.since, after, res });
    if (!res.destroyed) res.json(answer);
  });

  router.put('/:ticket/accept', async (req,res) => {
    if (await store.getAccountStatus(req.user.id) !== 'active') {
      await matching.leave(req.user.id, req.params.ticket);
      throw new HttpError(403,'inactive','An active account is required.');
    }
    res.json(await matching.accept(req.user.id, req.params.ticket));
  });

  router.put('/:ticket/events', async (req,res) => {
    await matching.publish(req.user.id, req.params.ticket, parseBody(callEvent,req.body));
    res.status(204).end();
  });

  router.delete('/:ticket', async (req,res) => {
    await matching.leave(req.user.id, req.params.ticket);
    res.status(204).end();
  });
  return router;
}
