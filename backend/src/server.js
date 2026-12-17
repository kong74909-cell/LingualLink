import { createServer } from 'node:http';

import { createClient } from '@supabase/supabase-js';

import { createApp } from './app.js';
import { createTokenVerifier } from './auth.js';
import { loadConfig } from './config.js';
import { createNotifier, silentNotifier } from './notifications.js';
import { createFcmSender, loadFirebaseCredentials } from './push.js';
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

const app = createApp({ store, verifyToken, notify, corsOrigins: config.corsOrigins });

createServer(app).listen(config.port, () => {
  console.log(`LinguaLink API listening on http://localhost:${config.port}/api/v1`);
});
