import { Router } from 'express';

import { dismissSchema, seenSchema } from '../inbox.js';
import { parseBody } from '../validation.js';

/** The bell on Home: everything there is to tell one member. */
export function notificationRoutes(inbox) {
  const router = Router();
  router.get('/', async (req, res) => {
    res.set('Cache-Control', 'private, no-store');
    res.json(await inbox.list(req.user.id));
  });
  router.put('/seen', async (req, res) => {
    await inbox.seen(req.user.id, parseBody(seenSchema, req.body));
    res.status(204).end();
  });
  router.post('/dismissals', async (req, res) => {
    await inbox.dismiss(req.user.id, parseBody(dismissSchema, req.body));
    res.status(204).end();
  });
  return router;
}
