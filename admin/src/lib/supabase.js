import { AuthClient } from '@supabase/supabase-js';

/**
 * Sign-in only. All data comes from the LinguaLink API, never from Supabase
 * directly, so the rest of Supabase's client is not part of the download.
 */
export function supabaseAuth({
  url = import.meta.env.VITE_SUPABASE_URL,
  key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY,
} = {}) {
  if (!url || !key) {
    throw new Error(
      'Supabase is not configured. Fill in config/dev.json, or set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY.',
    );
  }
  const client = new AuthClient({
    url: `${url.replace(/\/+$/, '')}/auth/v1`,
    headers: { apikey: key, Authorization: `Bearer ${key}` },
    storageKey: 'lingualink-admin',
    persistSession: true,
    autoRefreshToken: true,
    // Admins sign in with the form, never through a link.
    detectSessionInUrl: false,
  });
  return {
    async session() {
      const { data } = await client.getSession();
      return data.session;
    },
    onChange(callback) {
      const { data } = client.onAuthStateChange((_event, session) => callback(session));
      return () => data.subscription.unsubscribe();
    },
    async signIn(email, password) {
      const { error } = await client.signInWithPassword({ email, password });
      if (error) throw error;
    },
    async signOut() {
      await client.signOut();
    },
    /** A current access token; getSession refreshes an expired one. */
    async token() {
      const { data } = await client.getSession();
      return data.session?.access_token ?? null;
    },
  };
}
