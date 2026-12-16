# LinguaLink

LinguaLink is a language-exchange app built with Flutter for our Mobile
Application Development group assignment. Learners build a language profile,
get matched with fluent speakers or fellow learners, and practise speaking
face to face.

## What works today

The first module, **accounts and profiles**, is complete and runs against a
real Supabase backend:

- **Sign up and log in** with email and password, with clear error messages
  (wrong password, email already used, weak password, no connection, etc.).
  Email confirmation is supported when it is switched on in Supabase.
- **7-step onboarding**: account, about you (name, date of birth, country,
  short bio), languages you speak, languages you want to learn with your level,
  goals and weekly practice time, interests, and an optional profile photo
  (camera or gallery).
- **Home** greets you in the language you are learning and shows your weekly
  goal, languages and interests.
- **Profile** shows your details and links to *Language preferences* (edit
  everything from onboarding), *Account settings* (light, dark or system
  theme, email, community guidelines, log out) and *Privacy & safety*.
- Suspended accounts are blocked, and a friendly screen explains missing
  settings or an unreachable server.

**Still to build:** matching (Quick Match and preference match), video calls,
chat, learning missions and saved words, progress tracking, notifications and
the admin web panel. Their tabs (Match, Learn, Progress) are in the app and
say "Coming soon"; nothing in them is faked.

## Tech stack

| Part | Technology |
| --- | --- |
| Mobile app | Flutter 3.50.1 / Dart 3.14, BLoC (`flutter_bloc`), `go_router`, `supabase_flutter`, `dio` |
| API | Node.js 20+ with Express ([backend/](backend/README.md)) |
| Database, auth, files | Supabase: PostgreSQL with Row Level Security, Supabase Auth, Storage |
| Planned | Socket.IO (live matching and chat), Agora (video calls), Firebase Cloud Messaging, React admin panel, SQLite offline cache, `flutter_map` with OpenStreetMap |

All services above have free tiers; the project is designed to run at no cost.

## Project structure

```
lib/
  main.dart            App entry point
  app/                 Router, app widget and start-up
  core/                Config, theme, networking, secure storage,
                       validation and shared widgets (logo, buttons, chips...)
  features/
    auth/              Welcome, log in, sign up, session handling
    onboarding/        The profile steps, also used to edit the profile
    profile/           Profile data, API calls and the Profile tab
    home/              Home screen and bottom tabs
    settings/          Account settings
  main_design.dart     The clickable Figma prototype (design reference)
backend/               Express API (see backend/README.md)
supabase/              Database migrations and seed data
test/app/              Tests for the real app
test/frames_test.dart, test/widget_test.dart
                       Tests for the design prototype
assets/design/         Figma export used by the prototype
assets/icons/          Icons from the design
```

## Setting up

You need Flutter 3.50.1, Node.js 20 or later, Android Studio with an Android
emulator, and a free [Supabase](https://supabase.com) project.

1. **Database.** In the Supabase dashboard, open **SQL Editor** and run, in
   order: `supabase/migrations/0001_accounts.sql`, `supabase/seed.sql`,
   `supabase/migrations/0002_grants.sql`.
2. **Email sign-up.** Under **Authentication → Sign In / Providers → Email**,
   turn on **Enable Email provider**. For local testing you can turn off
   **Confirm email**; the app also handles confirmation when it is on.
3. **API.** Copy `backend/.env.example` to `backend/.env` and fill in
   `SUPABASE_URL` and the secret (service role) key, then:

   ```
   cd backend
   npm install
   npm run dev
   ```

   The API listens on `http://localhost:8080/api/v1`.
4. **App settings.** Copy `config/dev.example.json` to `config/dev.json` and
   fill in your Supabase URL and publishable (anon) key. Keep `API_BASE_URL`
   as `http://10.0.2.2:8080/api/v1`, which is how the Android emulator reaches
   your computer.
5. **Run the app:**

   ```
   flutter pub get
   flutter run --dart-define-from-file=config/dev.json
   ```

   In Android Studio, open **Run → Edit Configurations → main.dart** and put
   `--dart-define-from-file=config/dev.json` in **Additional run args**.
   Without it, the app opens a screen saying its settings are missing.

## Tests

```
flutter analyze
flutter test          # app and prototype tests
cd backend
npm test              # API tests; no Supabase project needed
```

## Security and privacy

- The Supabase secret (service role) key lives only in `backend/.env` and the
  server's environment. The app only holds the project URL and the
  publishable key, which are safe to ship.
- `backend/.env` and `config/*.json` (except the example) are ignored by Git.
  Never commit keys or passwords.
- Every table has Row Level Security. The app cannot write profile data
  directly; all changes go through the API, which validates them.
- Dates of birth are never shown to other users, photos are re-encoded to
  strip location metadata, and precise user locations are never made public.

## Design prototype

The original clickable prototype of the Figma design is kept as a reference.
It runs on local sample data only, so do not enter real account details in
it.

```
flutter run -d chrome -t lib/main_design.dart
```

- The grid button in the bottom-right corner opens the catalogue of Learner,
  Admin Web and Components boards. Pinch or use the mouse wheel to zoom long
  boards.
- Add `?screen=<frame id>` to the browser address to open a frame directly,
  for example `?screen=21:273` (learner welcome), `?screen=76:2077` (admin
  sign-in) or `?screen=73:895` (admin KPI overview).
- In the admin screens, press **Fill demo credentials** and then **Sign In**.

`assets/design/screens.json` stores the exported frames and component
variants that the prototype draws.

## Licences

The Noto Sans JP and KR font subsets in `assets/design` are under the SIL Open
Font License (`assets/design/OFL.txt`). The Inter font licence is in
`web/Inter-LICENSE.txt`.
