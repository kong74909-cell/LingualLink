import { existsSync, readFileSync } from 'node:fs';

import react from '@vitejs/plugin-react';
import { defineConfig, loadEnv } from 'vite';

import { contentPolicy } from './src/lib/content-policy.js';

/**
 * The Supabase URL and publishable key are the same public values the Flutter
 * app uses, so they are read from config/dev.json (git-ignored). Set
 * VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY to override them, and
 * VITE_API_URL when the API is not served from this site's /api/v1.
 * Never put the service-role (secret) key here: everything in this bundle is
 * public.
 */
function appConfig() {
  const file = new URL('../config/dev.json', import.meta.url);
  return existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : {};
}

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), 'VITE_');
  const app = appConfig();
  const supabaseUrl = env.VITE_SUPABASE_URL || app.SUPABASE_URL || '';
  return {
    // GitHub Pages serves the panel from a folder, /LingualLink/.
    base: './',
    plugins: [
      react(),
      {
        name: 'content-policy',
        apply: 'build',
        transformIndexHtml: () => [
          {
            tag: 'meta',
            attrs: {
              'http-equiv': 'Content-Security-Policy',
              content: contentPolicy({ supabaseUrl, apiUrl: env.VITE_API_URL }),
            },
            injectTo: 'head-prepend',
          },
          // The first question to the API waits for the scripts; the connection need not.
          ...(/^https:/.test(env.VITE_API_URL ?? '')
            ? [{ tag: 'link', attrs: { rel: 'preconnect', href: new URL(env.VITE_API_URL).origin, crossorigin: true } }]
            : []),
        ],
      },
    ],
    define: {
      'import.meta.env.VITE_SUPABASE_URL': JSON.stringify(supabaseUrl),
      'import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY': JSON.stringify(
        env.VITE_SUPABASE_PUBLISHABLE_KEY || app.SUPABASE_PUBLISHABLE_KEY || '',
      ),
    },
    server: {
      port: 5173,
      strictPort: true,
      // In development the local API answers /api, so no CORS setup is needed.
      proxy: { '/api': env.VITE_API_PROXY || 'http://localhost:8080' },
    },
    test: {
      environment: 'jsdom',
      setupFiles: './src/test/setup.js',
    },
  };
});
