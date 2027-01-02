# LinguaLink

LinguaLink is a language-exchange app for Android. Learners are matched with a
partner, practise by video call and chat, and learn between calls with short
lessons in English, Mandarin, Malay and Japanese.

We built it for our Mobile Application Development group assignment, together
with an API and an admin website.

**[Download the latest APK](https://github.com/kong74909-cell/LingualLink/releases/latest)**
(Android 7.0 or later). Open it on the phone and allow installing from this
source when Android asks. The first start can take about a minute.

## Features

- **Account:** email or Google login, password reset, a language profile with a
  photo, and account deletion
- **Matching:** Quick Match, or Preference Match by language, level and topic;
  both people must accept
- **Calls:** video, voice, live chat and a shared conversation mission
- **Learn:** lessons, daily quests, pronunciation practice and word cards
- **Progress:** weekly goal, streak, charts and call history
- **Friends and notifications:** friend requests, chat and push notifications
- **Location:** country by GPS, and nearby places to practise in Malaysia
- **Offline:** lessons and progress work without a connection and upload later
- **Safety:** report, block, warnings, suspensions and appeals
- **Settings:** light or dark theme, in English, 中文 or Bahasa Melayu
- **Admin website:** members, reports, appeals, content, announcements and
  statistics

## Tech stack

| Part | Technology |
| --- | --- |
| Mobile app | Flutter, BLoC, `go_router`, SQLite, WebRTC |
| API | Node.js, Express |
| Database, login, files | Supabase (PostgreSQL) |
| Admin website | React, Vite |
| Notifications | Firebase Cloud Messaging |
| Maps | OpenStreetMap |

## Project structure

```
lib/        Flutter app, one folder per feature in lib/features
backend/    API
admin/      Admin website
supabase/   Database migrations and starting content
assets/     Icons, fonts and the list of nearby places
```

## Run it locally

You need Flutter 3.50.1, Node.js 20 or later, Android Studio with an emulator,
and your own free Supabase project.

1. **Database.** In the Supabase SQL Editor, run
   `supabase/migrations/0001_accounts.sql`, then `supabase/seed.sql`, then the
   other migrations in number order.
2. **Login.** In Supabase, turn on the Email provider and add
   `lingualink://auth/reset` and `lingualink://auth/callback` to the redirect
   URLs. Google login is optional.
3. **API.** Copy `backend/.env.example` to `backend/.env` and fill it in, then:

   ```
   cd backend
   npm install
   npm run dev
   ```

4. **App.** Copy `config/dev.example.json` to `config/dev.json` and fill it in,
   then, in a second terminal in the project folder:

   ```
   flutter pub get
   flutter run --dart-define-from-file=config/dev.json
   ```

Notifications, the call relay and putting the API online are explained in
[backend/README.md](backend/README.md).

### Admin panel

The [LinguaLink admin panel](https://kong74909-cell.github.io/LingualLink/)
is a separate website for accounts with the admin role. Overview and Statistics
show membership, calls, lesson activity and reports. Administrators can search
for members in Manage Users, view account details and select the warning
triangle to issue a warning or suspend an account. They can also lift
suspensions. In Feedback & Reports, the Reports tab lists member reports
by priority and the Appeals tab lets administrators review suspension appeals
and reply to members. Approving an appeal lifts the suspension immediately.

Administrators can create and publish conversation missions and vocabulary
decks, edit course material directly and send announcements to all members.
Settings shows the administrator's profile and lets them customise their
sidebar name, font, text size and notification badges for reports and appeals.
These preferences are saved in the current browser. A separate control pauses
matching for maintenance while allowing calls in progress to continue.

The audit log records moderation and platform changes. Administrators can
view recent entries in Overview but cannot edit or delete them through the
panel. The panel provides no access to private chats or calls.

#### Local setup

Give an existing account the admin role in the Supabase SQL Editor:

```sql
update public.profiles set role = 'admin'
where id = (select id from auth.users where email = 'you@example.com');
```

Then, with the API running, start the website:

```
cd admin
npm install
npm run dev
```

### Course content

Edit words and sentences on the admin website, which checks these rules:

- A word may appear only once per unit in each language.
- Put a space between the tiles of a sentence in every language, and give one
  reading per tile. Leave out the final full stop.
- Never change the `id` of a unit, because progress is stored under it.

## Security

- Never commit keys or passwords. `backend/.env` and `config/*.json` are ignored
  by Git, except the example.
- Secret keys stay on the server. The app and the admin website only hold
  Supabase's publishable key.
- All changes go through the API, which checks the login and the input. Row
  Level Security is on for every table.
- Calls are never recorded, chats are encrypted before they are stored, and
  other members never see an exact location.

## Licences

Places and maps © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright),
under the Open Database License. The Inter and Noto Sans fonts are under the SIL
Open Font License ([Inter](web/Inter-LICENSE.txt), [Noto Sans](assets/design/OFL.txt)).
