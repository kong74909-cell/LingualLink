# LinguaLink API

Express REST API for the LinguaLink app and admin panel. Data lives in Supabase
(PostgreSQL, Auth and Storage). The app signs in with Supabase Auth and sends
its access token to this API as `Authorization: Bearer <token>`.

## Set up

1. In Supabase, open **SQL Editor** and run `../supabase/migrations/0001_accounts.sql`,
   then `../supabase/seed.sql`, then `../supabase/migrations/0002_grants.sql`.
2. Copy `.env.example` to `.env` and fill in `SUPABASE_URL` and
   `SUPABASE_SERVICE_ROLE_KEY`.
3. Install and run (Node 20 or later):

   ```
   npm install
   npm run dev
   ```

   The API listens on `http://localhost:8080/api/v1`. From the Android
   emulator that address is `http://10.0.2.2:8080/api/v1`.

## Test

```
npm test
```

Tests use an in-memory store and fake tokens, so they need no Supabase project.

## Endpoints so far

| Method | Path | Auth | Purpose |
| --- | --- | --- | --- |
| GET | /health | — | Liveness. `?deep=1` also queries the database. |
| GET | /reference | — | Languages, levels, interests, goals |
| GET | /users/me | user | The signed-in user's profile |
| PUT | /users/me/onboarding | user | Save the onboarding form (validated) |
| POST | /users/me/avatar | user | Upload a JPEG or PNG photo, 2 MB max (`avatar` field) |
| DELETE | /users/me/avatar | user | Remove the photo |

Errors always look like `{ "error": { "code", "message", "details?" } }`.
