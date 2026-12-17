// Sends a test notification to every phone a member is signed in on, to
// check the Firebase setup without suspending anyone or publishing anything.
//
//   npm run push:test -- <member id>
//
// The member id is in the admin panel's address bar on their page
// (#/users/<id>). Uses backend/.env, like the API.
import { createClient } from '@supabase/supabase-js';

import { loadConfig } from '../src/config.js';
import { fcmMessage } from '../src/notifications.js';
import { createFcmSender, loadFirebaseCredentials, SendResult } from '../src/push.js';
import { createSupabaseStore } from '../src/store/supabase-store.js';

try {
  process.loadEnvFile();
} catch {
  /* no .env file */
}

const userId = process.argv[2] ?? '';
if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(userId)) {
  console.error('Usage: npm run push:test -- <member id from the admin panel>');
  process.exit(1);
}

const config = loadConfig();
const credentials = loadFirebaseCredentials(config.firebase);
if (!credentials) {
  console.error('Set FIREBASE_SERVICE_ACCOUNT_FILE in backend/.env first.');
  process.exit(1);
}
const supabase = createClient(config.supabaseUrl, config.serviceRoleKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});
const store = createSupabaseStore(supabase, config);
const sender = createFcmSender(credentials);

const tokens = await store.listPushTokens(userId);
if (tokens.length === 0) {
  console.log('This member has no phone registered. Sign in on the app and allow notifications first.');
  process.exit(1);
}
const message = {
  type: 'test',
  title: 'LinguaLink test',
  body: 'Push notifications are working.',
  tag: 'test',
};
for (const [i, token] of tokens.entries()) {
  const result = await sender.send(fcmMessage({ token }, message));
  if (result === SendResult.unregistered) await store.forgetPushToken(token);
  console.log(`Phone ${i + 1} of ${tokens.length}: ${result === SendResult.sent ? 'sent' : 'no longer registered, removed'}`);
}
