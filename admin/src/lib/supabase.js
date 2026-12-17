import { createClient } from '@supabase/supabase-js';

/** Sign-in only. All data comes from the LinguaLink API, never from Supabase directly. */
export function supabaseAuth() {
  const url = import.meta.env.VITE_SUPABASE_URL;
  const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
  if (!url || !key) {
    throw new Error(
      'Supabase is not configured. Fill in config/dev.json, or set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY.',
    );
  }
  const client = createClient(url, key, {
    auth: { persistSession: true, autoRefreshToken: true, storageKey: 'lingualink-admin' },
  });
  return {
    async session() {
      const { data } = await client.auth.getSession();
      return data.session;
    },
    onChange(callback) {
      const { data } = client.auth.onAuthStateChange((_event, session) => callback(session));
      return () => data.subscription.unsubscribe();
    },
    async signIn(email, password) {
      const { error } = await client.auth.signInWithPassword({ email, password });
      if (error) throw error;
    },
    async signOut() {
      await client.auth.signOut();
    },
    /** A current access token; getSession refreshes an expired one. */
    async token() {
      const { data } = await client.auth.getSession();
      return data.session?.access_token ?? null;
    },
  };
}
