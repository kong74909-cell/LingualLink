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
  AVATAR_BUCKET: z.string().default('avatars'),
  // Firebase service-account key for push notifications: the JSON itself, or
  // a path to the file. Leave both empty to run without notifications.
  FIREBASE_SERVICE_ACCOUNT: z.string().optional(),
  FIREBASE_SERVICE_ACCOUNT_FILE: z.string().optional(),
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
    avatarBucket: c.AVATAR_BUCKET,
    firebase: { json: c.FIREBASE_SERVICE_ACCOUNT, file: c.FIREBASE_SERVICE_ACCOUNT_FILE },
  };
}
