import { z } from 'zod';

const schema = z.object({
  PORT: z.coerce.number().int().positive().default(8080),
  SUPABASE_URL: z.url(),
  // The service_role key (or a new-style sb_secret_ key). Server only.
  SUPABASE_SERVICE_ROLE_KEY: z.string().min(20),
  // Only for projects that still sign tokens with the legacy JWT secret.
  SUPABASE_JWT_SECRET: z.string().min(20).optional(),
  // Comma-separated web origins allowed to call the API (the admin panel).
  CORS_ORIGINS: z.string().default(''),
  // How many proxies the host puts in front of the API. Too low and everyone
  // seems to have the address of the proxy; too high and it can be made up.
  TRUST_PROXY: z.coerce.number().int().min(0).max(5).default(1),
  AVATAR_BUCKET: z.string().default('avatars'),
  // Firebase service-account key for push notifications: the JSON itself, or
  // a path to the file. Leave both empty to run without notifications.
  FIREBASE_SERVICE_ACCOUNT: z.string().optional(),
  FIREBASE_SERVICE_ACCOUNT_FILE: z.string().optional(),
  // Call relay for networks that block direct connections (optional).
  // Cloudflare Realtime TURN: dashboard → Realtime → TURN Server → Create.
  CLOUDFLARE_TURN_KEY_ID: z.string().trim().regex(/^[A-Za-z0-9_-]{8,128}$/).optional(),
  CLOUDFLARE_TURN_KEY_API_TOKEN: z.string().trim().regex(/^[A-Za-z0-9_-]{16,512}$/).optional(),
  // Or a self-hosted coturn server with a REST shared secret.
  STUN_URL: z.string().trim().regex(/^stun:\S+$/).optional(),
  TURN_URLS: z.string().optional(),
  TURN_SECRET: z.string().min(16).optional(),
}).superRefine((c, ctx) => {
  for (const [a, b] of [['CLOUDFLARE_TURN_KEY_ID', 'CLOUDFLARE_TURN_KEY_API_TOKEN'], ['TURN_URLS', 'TURN_SECRET']]) {
    if (!c[a] !== !c[b]) ctx.addIssue({ code: 'custom', path: [c[a] ? b : a], message: `Set together with ${c[a] ? a : b}.` });
  }
});

export function loadConfig(env = process.env) {
  // Treat empty values in .env as "not set".
  const present = Object.fromEntries(
    Object.entries(env).filter(([, value]) => value !== ''),
  );
  const parsed = schema.safeParse(present);
  if (!parsed.success) {
    const names = [...new Set(parsed.error.issues.map((i) => i.path.join('.')))];
    throw new Error(
      `Missing or invalid settings: ${names.join(', ')}. ` +
        'Copy backend/.env.example to backend/.env and fill it in.',
    );
  }
  const c = parsed.data;
  return {
    port: c.PORT,
    supabaseUrl: c.SUPABASE_URL.replace(/\/+$/, ''),
    serviceRoleKey: c.SUPABASE_SERVICE_ROLE_KEY,
    jwtSecret: c.SUPABASE_JWT_SECRET,
    corsOrigins: c.CORS_ORIGINS.split(',')
      .map((s) => s.trim())
      .filter(Boolean),
    trustProxy: c.TRUST_PROXY,
    avatarBucket: c.AVATAR_BUCKET,
    firebase: { json: c.FIREBASE_SERVICE_ACCOUNT, file: c.FIREBASE_SERVICE_ACCOUNT_FILE },
    relay: {
      stunUrl: c.STUN_URL,
      cloudflare: c.CLOUDFLARE_TURN_KEY_ID
        ? { keyId: c.CLOUDFLARE_TURN_KEY_ID, apiToken: c.CLOUDFLARE_TURN_KEY_API_TOKEN }
        : undefined,
      coturn: c.TURN_URLS
        ? { urls: c.TURN_URLS.split(',').map((s) => s.trim()).filter(Boolean), secret: c.TURN_SECRET }
        : undefined,
    },
  };
}
