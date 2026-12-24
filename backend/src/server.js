import { createServer } from 'node:http';

import { createClient } from '@supabase/supabase-js';

import { createApp } from './app.js';
import { createTokenVerifier } from './auth.js';
import { loadConfig } from './config.js';
import { createNotifier, silentNotifier } from './notifications.js';
import { createFcmSender, loadFirebaseCredentials } from './push.js';
import { createRelay } from './relay.js';
import { createSealer } from './sealer.js';
import { createSupabaseStore } from './store/supabase-store.js';

// Local development reads backend/.env; hosts such as Render set real env vars.
try {
  process.loadEnvFile();
} catch {
  /* no .env file */
}

const config = loadConfig();
const supabase = createClient(config.supabaseUrl, config.serviceRoleKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});

const verifyToken = createTokenVerifier({
  supabaseUrl: config.supabaseUrl,
  jwtSecret: config.jwtSecret,
  fetchUser: async (token) => {
    const { data, error } = await supabase.auth.getUser(token);
    return error ? null : data.user;
  },
});

const store = createSupabaseStore(supabase, config);
const firebase = loadFirebaseCredentials(config.firebase);
if (!firebase) {
  console.log('Push notifications are off: set FIREBASE_SERVICE_ACCOUNT_FILE in backend/.env to turn them on.');
}
const notify = firebase ? createNotifier({ store, sender: createFcmSender(firebase) }) : silentNotifier;

const relay = createRelay(config.relay);
console.log({
  cloudflare: 'Calls can use the Cloudflare TURN relay when a direct connection is blocked.',
  coturn: 'Calls can use your coturn relay when a direct connection is blocked.',
  none: 'No call relay: set CLOUDFLARE_TURN_KEY_ID in backend/.env so calls work on strict networks.',
}[relay.kind]);

// Every API server has the Supabase secret key, so they can all read a match.
const sealer = createSealer(config.serviceRoleKey);
// A new secret key means friends can no longer read their older messages.
const chatSealer = createSealer(config.serviceRoleKey, 'lingualink friend chat v1');
const app = createApp({
  store, verifyToken, notify, relay, sealer, chatSealer,
  corsOrigins: config.corsOrigins, trustProxy: config.trustProxy,
});

// Ends matches whose people have both gone, including those of a server that
// stopped. A problem is logged once, not every time.
let sweepProblem;
async function sweep() {
  try {
    await app.locals.matching.sweep();
    sweepProblem = undefined;
  } catch (error) {
    if (error.message !== sweepProblem) console.error(`Could not clear old matches: ${error.message}`);
    sweepProblem = error.message;
  }
}
void sweep();
setInterval(sweep, 30 * 1000).unref();

createServer(app).listen(config.port, () => {
  console.log(`LinguaLink API listening on http://localhost:${config.port}/api/v1`);
});
