# LinguaLink API

Express REST API for the LinguaLink app and admin panel. Data lives in Supabase
(PostgreSQL, Auth and Storage). The app signs in with Supabase Auth and sends
its access token to this API as `Authorization: Bearer <token>`.

## Set up

1. In Supabase, open **SQL Editor** and run `../supabase/migrations/0001_accounts.sql`,
   then `../supabase/seed.sql`, then the other files in `../supabase/migrations`
   in number order (0002 to 0020).
2. Copy `.env.example` to `.env` and fill in `SUPABASE_URL` and
   `SUPABASE_SERVICE_ROLE_KEY`.
3. Install and run (Node 20 or later):

   ```
   npm install
   npm run dev
   ```

   The API listens on `http://localhost:8080/api/v1`. From the Android
   emulator that address is `http://10.0.2.2:8080/api/v1`.
4. Push notifications (optional): set `FIREBASE_SERVICE_ACCOUNT_FILE` to the
   path of a Firebase service-account key, kept outside the project. On a
   host, put the key's JSON in `FIREBASE_SERVICE_ACCOUNT` instead. Without
   either, the API runs and sends no notifications. To check the setup,
   `npm run push:test -- <member id>` sends a test notification to every
   phone that member is signed in on.
5. Call relay (optional): set `CLOUDFLARE_TURN_KEY_ID` and
   `CLOUDFLARE_TURN_KEY_API_TOKEN` from Cloudflare → **Realtime → TURN
   Server → Create**. Then run `npm run relay:check` and open
   <http://127.0.0.1:8790> in Chrome or Edge (see [Call relay](#call-relay)).

## Notifications

The API sends them through Firebase Cloud Messaging's HTTP v1 API, signing
in with the service-account key (`src/push.js`). What is sent, and when
(`src/notifications.js`):

| When | To | Message |
| --- | --- | --- |
| A partner joins someone's search | The member who was waiting | "Partner found", expires after the 24 seconds there are to accept |
| An admin suspends an account, or lifts a suspension | That member | "Account suspended" / "Welcome back" |
| An admin rejects an appeal (an approved one lifts the suspension, as above) | That member | "Appeal reviewed", without the decision |
| An admin warns a member | That member | "A message about your account", without saying that it is a warning, or why |
| An admin resolves or dismisses a report, or warns or suspends from it | The reporter | "Report reviewed", without the outcome |
| A member asks to be friends; the same member's requests are announced once an hour at most | The one who is asked | "New friend request", without the name |
| A friend request is accepted, or both have asked each other; a rejected one is not announced | The one who asked first | "Friend request accepted", without the name |
| A friend sends a message | The other friend; the app shows nothing while a chat is open | "New message", without the text or the name |
| A mission or deck is published for the first time | Topic `missions` (every signed-in phone) | "New mission" / "New vocabulary deck" and its title |
| An admin sends an announcement | Topic `announcements` (every signed-in phone) | Its title and the first 200 characters, for up to 3 days if the phone is off |

None of these messages is kept. The bell in the app does not depend on them: it
reads the same events from the tables they are in, so it also works without
Firebase.

Sending never delays or fails the request that caused it: an error is logged,
and phone tokens Firebase no longer knows are deleted.

## Call relay

Most calls connect phone to phone. Some networks block that, so the API can
hand each call a TURN relay that carries the audio and video instead
(`src/relay.js`):

- Only when both people accept, the API asks Cloudflare for **one password
  per person**. The relay key never leaves the API.
- Passwords expire after 4 hours and are cancelled when the call ends.
  Cloudflare stops billing a cancelled password at once, though in testing
  it kept accepting one for 3 to over 5 minutes.
- If Cloudflare does not answer within 4 seconds, the call starts anyway and
  connects directly where it can.
- Cloudflare offers the relay over UDP, TCP and TLS, including port 443, which
  firewalls that allow web browsing also allow. Port 53 addresses are dropped,
  because phones refuse them.

`npm run relay:check` gets two passwords as a call does, then serves a page on
this computer where two connections talk through the relay only, once per
address, sending a test picture and a message. At the end it cancels the
passwords, as hanging up does, and checks Cloudflare confirmed it. It takes
about a minute.

## Several API servers

The API keeps no match state of its own, so you can run as many copies as you
need behind a load balancer, without sticky sessions, and restart them one by
one. They only need the same `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`.
`supabase/migrations/0007_match_queue.sql` holds the rules:

- **Pairing** happens inside one database function under one lock, so two
  servers can never give the same person two partners, and two people who
  search at the same moment cannot miss each other.
- **Waiting requests** (`src/watch.js`) are woken at once by changes made on
  the same server. Each server also asks the database twice a second whether
  anything changed elsewhere, in one query for everyone waiting on it, and
  only while someone is.
- **Chat, call signals and relay passwords** are encrypted with a key derived
  from the Supabase secret key (`src/sealer.js`). After replacing that key,
  restart every server; calls in progress at that moment will not go on.
- **Messages between friends** (`src/chats.js`) are stored encrypted with a
  second key derived from the same secret. After replacing it, older messages
  can no longer be read and the app says so in their place.
- **Finished calls** wait in `practice_results` until a server has added them
  to both people's Progress. A server that stops halfway loses nothing:
  another one adds the call within about a minute.
- **Learn and Progress files** are changed by one server at a time, through a
  lock that runs out after 20 seconds if its server stops.
- **Cleaning up**: every server looks for abandoned matches every 30 seconds
  (`match_sweep`).

Limits on how often something may be asked (`src/limits.js`) are counted by
each server for itself: 1,500 requests in 15 minutes per member, 6,000 per
address, and fewer for messages, friend requests, reports and appeals.

## Put the API online

Phones can only use the app when they can reach the API. `../render.yaml` puts
it on [Render](https://render.com), with HTTPS. Everything else stays where it
is: accounts, lessons and chats are in Supabase, so nothing is moved.

1. Push the code to GitHub, and run every migration it needs in Supabase.
2. Sign up at Render. In the dashboard choose **New → Blueprint**, connect
   GitHub, choose this repository and the branch to run.
3. Render reads `render.yaml` and asks for five values. They are the same as in
   `backend/.env`, except for the Firebase key:

   | Name | Value |
   | --- | --- |
   | `SUPABASE_URL` | As in `.env` |
   | `SUPABASE_SERVICE_ROLE_KEY` | As in `.env`. The same key, or friends' older messages can no longer be read |
   | `FIREBASE_SERVICE_ACCOUNT` | Everything **inside** the service-account file, not its path |
   | `CLOUDFLARE_TURN_KEY_ID` | As in `.env` |
   | `CLOUDFLARE_TURN_KEY_API_TOKEN` | As in `.env` |

   Paste them only there. Never put them in `render.yaml`, in Git or in a chat.
4. Choose **Deploy Blueprint**. When it says *Live*, open
   `https://<name>.onrender.com/api/v1/health?deep=1`: it shows
   `{"status":"ok"}` when the API is up and reaches the database. The log says
   whether notifications and the call relay are on.
5. Check that everyone has an address of their own. Open that address on two
   networks, such as Wi-Fi and mobile data, and compare `pk=` in the
   `RateLimit-Policy` header (browser → developer tools → Network). When they
   are the same, `TRUST_PROXY` in `render.yaml` is too low. It is 3 on Render,
   as measured on 24 December 2026; Render does not document it.
6. Build the app with the new address. Copy `config/dev.json` to
   `config/release.json` (ignored by Git too), set `API_BASE_URL` to the new
   `https://` address ending in `/api/v1`, and run this in the project folder:

   ```
   flutter build apk --release --dart-define-from-file=config/release.json
   ```

   The file is `build/app/outputs/flutter-apk/app-release.apk`. It is signed
   with the debug key of the computer that built it, so phones can only update
   it with an APK from the same computer.

- **Updating:** a push changes nothing by itself. Run new migrations first,
  then press **Manual Deploy → Deploy latest commit**.
- **Free plan:** the API sleeps after 15 minutes without requests, and the next
  request waits about a minute. Meanwhile the app shows what it has saved. To
  keep it awake, for a demonstration say, change the plan under **Settings** or
  open the health address a few minutes before.
- **Region:** `frankfurt`, because the database is in Ireland. Render cannot
  change it later. Next to the database matters more than next to the phones,
  because one request often asks the database several times.
- The API on your own computer keeps working next to it, on the same data. Run
  the same version on both.

### Put the admin panel online

The admin panel in `../admin` is only files, so
[GitHub Pages](https://docs.github.com/pages) shows them for free and it never
sleeps. Its data comes from the API, which does.
[`admin-panel.yml`](../.github/workflows/admin-panel.yml) tests, builds and
publishes it.

1. The **owner** of the repository opens **Settings → Pages** and chooses
   **GitHub Actions** under *Source*. This is needed once.
2. Under **Settings → Secrets and variables → Actions → Variables**, add
   `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY`: the same as
   `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` in `../config/dev.json`. Never
   use the secret key: everyone can read what is in a website.
3. Under **Actions → Admin panel**, press **Run workflow**. When it is green,
   the panel is at `https://<owner>.github.io/<repository>/`.
4. Open it and sign in with an admin account.

- **Updating:** a push to `main` that changes `admin/` publishes the panel by
  itself. Update the API first when the panel needs something new from it.
- **Another address:** put it in `CORS_ORIGINS` in `render.yaml`, without the
  folder (`https://<owner>.github.io`). The API answers no other website, and
  the panel would say it cannot reach the API. The API's own address is in
  `admin-panel.yml`.
- **Who gets in:** everyone can open the sign-in page, but the API checks the
  admin role on every request. Give admin accounts long passwords that are used
  nowhere else. All Pages websites of one owner share their saved sign-ins, so
  do not publish other people's code under the same account.

## Test

The automated tests are kept by the team and are not part of this repository.
They need no Supabase project. Matching, calls and Progress run against real
PostgreSQL inside the test process ([PGlite](https://pglite.dev), a
development-only package) with every file in `supabase/migrations`, once with
one API server and once with two that share the database. Appeals,
statistics, member locations, announcements, notifications, warnings and account deletion run
against the same SQL with one server. The other tests use an in-memory store.
All use fake tokens.

A new table that belongs to a member needs `on delete cascade` to `profiles`,
so that deleting an account leaves the member's id nowhere.

## Endpoints

| Method | Path | Auth | Purpose |
| --- | --- | --- | --- |
| GET | /health | — | Liveness. `?deep=1` also queries the database. |
| GET | /reference | — | Languages, levels, interests, goals |
| GET | /users/me | user | The signed-in user's profile |
| DELETE | /users/me | user | Delete the account and everything in it. Needs an access token from a password login at most 10 minutes ago (403 `password_needed`). Not for admins (409 `cannot_delete_admin`) or while suspended. If it fails it can be tried again |
| PUT | /users/me/onboarding | user | Save the onboarding form (validated) |
| POST | /users/me/avatar | user | Upload a JPEG or PNG photo, 2 MB max (`avatar` field) |
| DELETE | /users/me/avatar | user | Remove the photo |
| GET | /users/me/suspension | user | Why and until when the account is suspended, and its appeal: `suspension` is null when it is not |
| POST | /users/me/suspension/appeal | user | Appeal the running suspension, once: `message` (1–1000 characters). 10 an hour at most |
| GET | /users/me/warnings | user | Warnings the member has not confirmed, the oldest first: `id`, `reason`, `message`, `sentAt` |
| POST | /users/me/warnings/:id/acknowledgement | user | "I understand". Safe to repeat: the first time counts |
| PUT | /users/me/location | user | Show a city to partners: `city` (or null), `country`, `lat` and `lon`, which are rounded to one decimal (about 11 km). Replaces the last one |
| DELETE | /users/me/location | user | Stop showing the city and delete it |
| PUT | /users/me/push-token | user | Register this phone for notifications: `token`, `platform?` (android, ios) |
| DELETE | /users/me/push-token | user | Stop notifications to this phone: `token` |
| GET, PUT | /learn | user | Learning records: lessons, XP, missions, notes, words, progress. A finished lesson is `type: lesson` with `lesson` (`ja:food:2`), `mistakes` and an `attempt` id; a locked one answers 409. Course words said correctly are `type: spoken` with `unit` (`ja:food`) and `words`; each gives 1 XP once. Recordings are never sent. `?offset=` is the phone's minutes ahead of UTC. `?day=` (2026-12-24) is the date of a change made offline: used if it is at most 7 days ago, else today, and never for `checkin`. The last 200 attempts are remembered, so a lesson sent again counts once |
| GET | /learn/missions | user | Published missions and vocabulary decks |
| GET | /learn/course | user | Units, words and sentences of the practice lessons |
| PUT | /match | user | Join Quick Match or Preference Match; returns a ticket. Answers 409 `matching_paused` with the message for members while admins have paused matching |
| GET | /match/status | user | `paused`, and the `message` for members while it is |
| GET | /match/:ticket | user | Long-poll for a partner, invitations and call events |
| PUT | /match/:ticket/accept | user | Accept the proposed partner |
| PUT | /match/:ticket/events | user | Send chat and WebRTC signalling to the partner |
| DELETE | /match/:ticket | user | Leave the queue or end the call |
| GET | /friends | user | Friends and requests: `received`, `sent` or `friends`, and since when (`at`); real names, the last message and the unread count only for friends; `new` marks a friend who accepted since the member last looked |
| POST | /friends | user | Send a request to the other person in a call: `sessionId`. `state` in the answer is `sent`, or `friends` when they had asked already |
| PUT | /friends/:id | user | `action`: accept, reject, cancel, remove, or `seen` to take the `new` mark off |
| GET | /friends/call/:sessionId | user | For the summary of a call: `none`, `sent`, `received` or `friends`, and the `id` of the request or friendship |
| GET | /friends/unread | user | For the badges: unread messages from friends (`unread`), requests to answer (`requests`) and the member's own requests that were accepted since they last looked (`accepted`) |
| GET | /friends/:id/messages | user | Chat with a friend: the newest 50 messages; `?before=` an id for older ones; `?after=` an id marks messages up to it as read and waits up to 20 seconds for new ones, or not at all with `&wait=0` |
| POST | /friends/:id/messages | user | Send `text` (1–1000 characters) with a `clientId` (UUID); the same one is saved once. 60 a minute at most |
| GET | /notifications | user | Everything under the bell in the app, the newest first (`src/inbox.js`): `notifications`, each with an `id`, a `type` and a time `at`, and `seenAt`, up to when the member has read them |
| PUT | /notifications/seen | user | The member has read everything up to `at` |
| POST | /notifications/dismissals | user | Stop showing `items`, 100 at most: the `id` and `at` of each. A newer one with the same `id` shows again |
| GET | /announcements | user | What the admins announced, the newest first, without the withdrawn ones. Only for apps up to 1.6.0, whose bell shows nothing else |
| POST | /safety/reports | user | Report the other person in a call (optionally block them) |
| GET | /safety/blocks | user | People you blocked |
| PUT | /safety/blocks | user | Block the other person in a call |
| DELETE | /safety/blocks/:id | user | Unblock |
| GET | /admin/me | admin | The signed-in admin |
| GET | /admin/overview | admin | Numbers and recent actions for the Overview page |
| GET | /admin/statistics | admin | Totals per day for the Statistics page: `days` (7, 30, 84) and `offset` (the admin's minutes ahead of UTC). `uncounted` is how many older members' lessons are not included yet; ask again to count more |
| GET | /admin/users | admin | Members: `q`, `filter` (all, active, suspended, admins), `page`, `sort` (name, role, status, reports, warnings, joined), `dir` (asc, desc). `warnings` is how many each has had, or null before 0014 has been run |
| GET | /admin/users/:id | admin | One member with reports, warnings and suspension history |
| POST | /admin/users/:id/warnings | admin | Warn: `id` (a UUID made by the panel; the same one is sent once), `reason` (any but underage), `message` (1–1000 characters, the member reads it), `reportId?`, which is then resolved |
| POST | /admin/users/:id/suspension | admin | Suspend: `reason`, `duration` (24h, 7d, 30d, permanent), `note?`, `reportId?` |
| DELETE | /admin/users/:id/suspension | admin | Lift a suspension early (`note?`) |
| GET | /admin/reports | admin | Reports: `status` (open, resolved, dismissed, all), `priority`, `page`, `sort` (reason, priority, received, status), `dir` |
| GET | /admin/reports/:id | admin | One report with the call it names and its history |
| PATCH | /admin/reports/:id | admin | Set `status` (open, reviewing, resolved, dismissed) with a `note?` |
| GET | /admin/suspensions | admin | Suspensions: `filter` (all, temporary, permanent, ended), `page`, `sort` (name, reason, duration, suspended, ends, status), `dir` |
| GET | /admin/appeals | admin | Appeals: `filter` (pending, approved, rejected, all), `page`, `sort` (name, reason, duration, suspended, sent, earlier, status), `dir`, and how many there are of each |
| GET | /admin/appeals/:id | admin | One appeal with its suspension, the member and earlier suspensions |
| PATCH | /admin/appeals/:id | admin | Decide: `decision` (approved lifts the suspension, rejected keeps it) with a `reply?` the member can read |
| GET | /admin/missions | admin | Every mission and deck, drafts included, and the vocabulary languages |
| GET | /admin/missions/:id | admin | One mission with its words and change history |
| POST | /admin/missions | admin | Create a draft: `kind` (mission, deck), `title`, `level`, `minutes`, `objectives`, `questions`, `vocabulary` |
| PUT | /admin/missions/:id | admin | Save a mission's content (its kind cannot change) |
| PATCH | /admin/missions/:id | admin | Publish or unpublish: `status` (published, draft) |
| DELETE | /admin/missions/:id | admin | Delete a draft that was never published |
| GET | /admin/content | admin | Every word, sentence, mission and deck with its text, flags and check in each language |
| PUT | /admin/content/reviews | admin | Mark up to 100 texts in one language: `language`, `status` (`ok`, `change` or `none`), `note` (needed for `change`), `items` (`kind`, `id`, `version`). `409 content_changed` if a text is not the one that was read |
| PUT | /admin/content/:kind/:id | admin | Correct a `word` or `sentence`, for example `/admin/content/word/food:3`, with the `version` that was read. `422 content_rule` says which rule in "Course content" it would break |
| GET | /admin/content/:kind/:id/history | admin | What a `word`, `sentence` or `mission` was before each of its last 20 changes |
| GET | /admin/announcements | admin | Every announcement with who sent or withdrew it, and how many members there are: `page` |
| POST | /admin/announcements | admin | Send to every member: `id` (a UUID made by the panel; the same one is sent once), `title` (80 characters), `body` (1000) |
| POST | /admin/announcements/:id/withdrawal | admin | Stop showing an announcement in the app |
| GET | /admin/settings/matching | admin | Whether matching is paused, the message, who changed it and when, and how many members are searching and calls are going on |
| PUT | /admin/settings/matching | admin | Pause or resume matching: `paused`, `message` (300 characters; empty for the standard one). Pausing stops searches, never a call |

"admin" means a signed-in account whose `profiles.role` is `admin`; anyone
else gets `403 not_admin`. Admin changes run as one database transaction
each and are written to the append-only `admin_audit_log`. Checks of the
content are kept in `content_reviews` instead, with who made them and when.

Errors always look like `{ "error": { "code", "message", "details?" } }`.
