import { friendChats } from './chats.js';
import { friendships, friendRoutes } from './routes/friends.js';
import { progressStore } from './store/progress.js';
import { learnRoutes } from './routes/learn.js';
import { createMatching } from './matching.js';
import { matchRoutes } from './routes/match.js';
import cors from 'cors';
import express from 'express';
import { rateLimit } from 'express-rate-limit';
import helmet from 'helmet';

import { requireAuth } from './auth.js';
import { adminRoutes } from './routes/admin.js';
import { announcementRoutes } from './routes/announcements.js';
import { errorHandler, notFound } from './errors.js';
import { referenceRoutes } from './routes/reference.js';
import { safetyRoutes } from './routes/safety.js';
import { userRoutes } from './routes/users.js';
import { silentNotifier } from './notifications.js';
import { createRelay } from './relay.js';
import { createSealer } from './sealer.js';

/**
 * Builds the Express app. `store` talks to the database, `verifyToken`
 * checks access tokens, `notify` sends push notifications and `relay` hands
 * out call relay passwords; tests pass in fakes for all of them. `sealer`
 * encrypts live matches and `chatSealer` the messages between friends: API
 * servers that share a database need the same ones.
 * `app.locals.matching.sweep()` should run now and then.
 */
export function createApp({
  store, verifyToken, notify = silentNotifier, relay = createRelay(), sealer = createSealer(),
  chatSealer = createSealer(), watch, corsOrigins = [],
}) {
  const app = express();
  app.set('trust proxy', 1); // Render and Azure put a proxy in front of the app.
  app.use(helmet());
  app.use(cors({ origin: corsOrigins.length ? corsOrigins : false }));
  app.use(express.json({ limit: '100kb' }));
  app.use(
    '/api/',
    rateLimit({ windowMs: 15 * 60 * 1000, limit: 600, standardHeaders: 'draft-8', legacyHeaders: false }),
  );

  const api = express.Router();
  const progress = progressStore(store);
  const matching = createMatching({ store, progress, notify, relay, sealer, watch });
  app.locals.matching = matching;
  // ?deep=1 also touches the database, which keeps a free Supabase project active.
  api.get('/health', async (req, res) => {
    if (req.query.deep !== undefined) await store.ping();
    res.json({ status: 'ok' });
  });
  api.use('/reference', referenceRoutes(store));
  api.use('/learn', requireAuth(verifyToken), learnRoutes(store,progress));
  api.use('/match', requireAuth(verifyToken), matchRoutes(store,matching));
  const friends = friendships(store,progress.contacts,(a,b)=>chats.forget(a,b));
  const chats = friendChats({ store, friends, sealer: chatSealer, notify, watch });
  api.use('/friends', requireAuth(verifyToken), friendRoutes(friends, chats));
  api.use('/safety', requireAuth(verifyToken), safetyRoutes(store, friends));
  api.use('/users', requireAuth(verifyToken), userRoutes(store));
  api.use('/announcements', requireAuth(verifyToken), announcementRoutes(store));
  api.use('/admin', requireAuth(verifyToken), adminRoutes(store, notify));

  app.use('/api/v1', api);
  app.use(notFound);
  app.use(errorHandler);
  return app;
}
