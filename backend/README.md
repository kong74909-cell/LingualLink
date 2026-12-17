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

## Endpoints

| Method | Path | Auth | Purpose |
| --- | --- | --- | --- |
| GET | /health | — | Liveness. `?deep=1` also queries the database. |
| GET | /reference | — | Languages, levels, interests, goals |
| GET | /users/me | user | The signed-in user's profile |
| PUT | /users/me/onboarding | user | Save the onboarding form (validated) |
| POST | /users/me/avatar | user | Upload a JPEG or PNG photo, 2 MB max (`avatar` field) |
| DELETE | /users/me/avatar | user | Remove the photo |
| GET, PUT | /learn | user | Learning records: missions, notes, words, progress |
| GET | /learn/missions | user | Published missions and vocabulary decks |
| PUT | /match | user | Join Quick Match or Preference Match; returns a ticket |
| GET | /match/:ticket | user | Long-poll for a partner, invitations and call events |
| PUT | /match/:ticket/accept | user | Accept the proposed partner |
| PUT | /match/:ticket/events | user | Send chat and WebRTC signalling to the partner |
| DELETE | /match/:ticket | user | Leave the queue or end the call |
| POST | /safety/reports | user | Report the other person in a call (optionally block them) |
| GET | /safety/blocks | user | People you blocked |
| PUT | /safety/blocks | user | Block the other person in a call |
| DELETE | /safety/blocks/:id | user | Unblock |
| GET | /admin/me | admin | The signed-in admin |
| GET | /admin/overview | admin | Numbers and recent actions for the Overview page |
| GET | /admin/users | admin | Members: `q`, `filter` (all, active, suspended, admins), `page` |
| GET | /admin/users/:id | admin | One member with reports and suspension history |
| POST | /admin/users/:id/suspension | admin | Suspend: `reason`, `duration` (24h, 7d, 30d, permanent), `note?`, `reportId?` |
| DELETE | /admin/users/:id/suspension | admin | Lift a suspension early (`note?`) |
| GET | /admin/reports | admin | Reports: `status` (open, resolved, dismissed, all), `priority`, `page` |
| GET | /admin/reports/:id | admin | One report with the call it names and its history |
| PATCH | /admin/reports/:id | admin | Set `status` (open, reviewing, resolved, dismissed) with a `note?` |
| GET | /admin/suspensions | admin | Suspensions: `filter` (all, temporary, permanent, ended), `page` |
| GET | /admin/missions | admin | Every mission and deck, drafts included, and the vocabulary languages |
| GET | /admin/missions/:id | admin | One mission with its words and change history |
| POST | /admin/missions | admin | Create a draft: `kind` (mission, deck), `title`, `level`, `minutes`, `objectives`, `questions`, `vocabulary` |
| PUT | /admin/missions/:id | admin | Save a mission's content (its kind cannot change) |
| PATCH | /admin/missions/:id | admin | Publish or unpublish: `status` (published, draft) |
| DELETE | /admin/missions/:id | admin | Delete a draft that was never published |

"admin" means a signed-in account whose `profiles.role` is `admin`; anyone
else gets `403 not_admin`. Admin changes run as one database transaction
each and are written to the append-only `admin_audit_log`.

Errors always look like `{ "error": { "code", "message", "details?" } }`.
