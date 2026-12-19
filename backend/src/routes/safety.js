import { Router } from 'express';
import { rateLimit } from 'express-rate-limit';
import { z } from 'zod';

import { HttpError } from '../errors.js';
import { parseBody } from '../validation.js';

/** Report reasons, matching the admin "Feedback & Reports" design. */
export const REPORT_REASONS = [
  'harassment',
  'unwanted_messages',
  'inappropriate',
  'spam',
  'promotion',
  'underage',
  'other',
];

// These put someone's safety at risk, so admins see them first.
const HIGH_PRIORITY = new Set(['harassment', 'inappropriate', 'underage']);

const reportBody = z.strictObject({
  sessionId: z.uuid(),
  reason: z.enum(REPORT_REASONS),
  details: z.string().trim().max(1000).optional(),
  block: z.boolean().optional(),
});

const blockBody = z.strictObject({ sessionId: z.uuid() });

/**
 * Reports and blocks always name a call, never an account id. The server
 * looks up who the other person in that call was, so the app never learns
 * another user's id and nobody can report someone they have not met.
 */
export function safetyRoutes(store, friends) {
  async function block(me,peer,sessionId) {
    const id = await store.addBlock(me,peer,sessionId);
    if (store.canConnect) await friends.disconnect(me,peer);
    return id;
  }
  const router = Router();
  router.use((_req, res, next) => {
    res.set('Cache-Control', 'private, no-store');
    next();
  });

  async function partnerIn(sessionId, userId) {
    const session = await store.getSession(sessionId);
    if (!session || !session.users.includes(userId)) {
      throw new HttpError(404, 'session_not_found', "We couldn't find that call.");
    }
    return session.users.find((id) => id !== userId);
  }

  router.post(
    '/reports',
    rateLimit({ windowMs: 60 * 60 * 1000, limit: 20, standardHeaders: 'draft-8', legacyHeaders: false }),
    async (req, res) => {
      const input = parseBody(reportBody, req.body);
      const reported = await partnerIn(input.sessionId, req.user.id);
      const id = await store.addReport({
        reporterId: req.user.id,
        reportedId: reported,
        sessionId: input.sessionId,
        reason: input.reason,
        details: input.details || null,
        priority: HIGH_PRIORITY.has(input.reason) ? 'high' : 'medium',
      });
      if (input.block) await block(req.user.id, reported, input.sessionId);
      res.status(201).json({ id, blocked: input.block === true });
    },
  );

  router.get('/blocks', async (req, res) => {
    res.json({ blocks: await store.listBlocks(req.user.id) });
  });

  router.put('/blocks', async (req, res) => {
    const { sessionId } = parseBody(blockBody, req.body);
    const blocked = await partnerIn(sessionId, req.user.id);
    res.json({ id: await block(req.user.id, blocked, sessionId) });
  });

  router.delete('/blocks/:id', async (req, res) => {
    const id = parseBody(z.uuid(), req.params.id);
    await store.removeBlock(req.user.id, id);
    res.status(204).end();
  });

  return router;
}
