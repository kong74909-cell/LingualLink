import { accountDeletion } from './accounts.js';
import { friendChats } from './chats.js';
import { friendships, friendRoutes } from './routes/friends.js';
import { progressStore } from './store/progress.js';
import { learnRoutes } from './routes/learn.js';
import { createMatching } from './matching.js';
import { matchRoutes } from './routes/match.js';
import { createInbox } from './inbox.js';
import { notificationRoutes } from './routes/notifications.js';
import cors from 'cors';
import express from 'express';
import helmet from 'helmet';

import { requireAuth } from './auth.js';
import { adminRoutes } from './routes/admin.js';
import { announcementRoutes } from './routes/announcements.js';
import { errorHandler, notFound } from './errors.js';
import { perAddress, perMember } from './limits.js';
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
 * servers that share a database need the same ones. `trustProxy` is how many
 * proxies the host puts in front of the app.
 * `app.locals.matching.sweep()` should run now and then.
 */
export function createApp({
  store, verifyToken, notify = silentNotifier, relay = createRelay(), sealer = createSealer(),
  chatSealer = createSealer(), watch, corsOrigins = [], trustProxy = 1,
}) {
  const app = express();
  app.set('trust proxy', trustProxy);
  app.use(helmet());
  // Browsers ask before each kind of request from another site; they may
  // remember the answer for two hours.
  app.use(cors({ origin: corsOrigins.length ? corsOrigins : false, maxAge: 7200 }));
  app.use(express.json({ limit: '100kb' }));
  app.use('/api/', perAddress({ identifier: 'address', minutes: 15, limit: 6000 }));

  const api = express.Router();
  // A call with a lively chat can take a request a second.
  const signedIn = [
    requireAuth(verifyToken),
    perMember({ identifier: 'member', minutes: 15, limit: 1500 }),
  ];
  const progress = progressStore(store);
  const matching = createMatching({ store, progress, notify, relay, sealer, watch });
  app.locals.matching = matching;
  // ?deep=1 also touches the database, which keeps a free Supabase project active.
  api.get('/health', async (req, res) => {
    if (req.query.deep !== undefined) await store.ping();
    res.json({ status: 'ok' });
  });
  api.use('/reference', referenceRoutes(store));
  api.use('/learn', signedIn, learnRoutes(store,progress));
  api.use('/match', signedIn, matchRoutes(store,matching));
  const friends = friendships(store,progress.contacts,(a,b)=>chats.forget(a,b),notify);
  const chats = friendChats({ store, friends, sealer: chatSealer, notify, watch });
  api.use('/friends', signedIn, friendRoutes(friends, chats));
  api.use('/safety', signedIn, safetyRoutes(store, friends));
  api.use('/users', signedIn, userRoutes(store, accountDeletion({ store, progress, friends, matching })));
  api.use('/notifications', signedIn, notificationRoutes(createInbox({ store, friends, chats })));
  // For the app before 1.7, whose bell shows nothing else.
  api.use('/announcements', signedIn, announcementRoutes(store));
  api.use('/admin', signedIn, adminRoutes(store, notify));

  app.use('/api/v1', api);
  app.use(notFound);
  app.use(errorHandler);
  return app;
}
