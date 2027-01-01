# LinguaLink

LinguaLink is a language-exchange app for Android. Learners build a language
profile, get matched with fluent speakers or fellow learners, and practise face
to face by video call and chat. Between calls they learn with short lessons in
English, Mandarin, Malay and Japanese.

We built it with Flutter for our Mobile Application Development group
assignment, together with an API and an admin website.

| | |
| --- | --- |
| **Status** | Complete, version 1.7.0 |
| **Android app** | [Download LinguaLink-1.7.0.apk](https://github.com/kong74909-cell/LingualLink/releases/download/v1.7.0/LinguaLink-1.7.0.apk) · [all releases](https://github.com/kong74909-cell/LingualLink/releases) |
| **Admin panel** | <https://kong74909-cell.github.io/LingualLink/> (for accounts with the admin role) |
| **API** | <https://lingualink-api-hctl.onrender.com/api/v1/health> |

**Install the app:** open the APK on an Android phone, allow installing from
this source when Android asks, then sign up. The API runs on a free plan that
sleeps when nobody uses it, so the first start can take about a minute. There is
no version for iPhone.

## Features

| | |
| --- | --- |
| **Account** | Sign-up and login by email or with Google, password reset by email, a seven-step profile with camera or gallery photo, and account deletion |
| **Matching** | Quick Match and Preference Match by language, exchange type, level and topic; the call starts only when both accept |
| **Calls** | Video and voice with live chat, camera and microphone controls, and a relay for networks that block direct calls |
| **Learn** | 18 units, 180 words and 72 sentences in each of four languages, daily quests, XP and stars, and pronunciation practice by voice |
| **Conversation missions** | Topics with objectives, notes and vocabulary to do with a partner, and your own word cards |
| **Progress** | Weekly goal, streak, charts and call history, always the same numbers as Learn |
| **Friends** | Requests after a call with notifications for both sides, and a chat with unread counts |
| **Location** | Your country by GPS, your city if you choose to show it, and a map with the distance to your partner |
| **Nearby facilities** | The nearest libraries, language schools, cafés and community centres in Malaysia, on a map and in a list, with directions |
| **Offline** | Lessons, words and progress work without a connection and upload later |
| **Notifications** | Partner found, new messages, announcements, and news about your account or reports, all kept under the bell on Home until you dismiss them |
| **Safety** | Reports, blocks, warnings, suspensions with an appeal, and nicknames until you become friends |
| **Settings** | Light and dark theme, and the app in English, 中文 or Bahasa Melayu |
| **Admin panel** | Overview, statistics, members, reports, warnings, suspensions, appeals, missions, a check of the course content, announcements, settings and an audit log |

New in 1.7.0: the bell on Home keeps everything there is to tell you in one
list, from messages and friend requests to new missions, reports and
announcements, and what you have read can be dismissed. Version 1.6.0 brought
Google login, a confirmation email that opens the app, a short guide for a
member's first time, the mission in view during a call, and lessons joined by a
path in Learn. In version 1.5.0 the chat in a call could be
closed for bigger videos, and your partner's video no longer stayed empty now
and then. Version 1.4.1 brought half
the download size, a faster start, no more processor use while an open page has
nothing to do, and the LinguaLink logo as its icon; 1.4.0 brought notifications
for friend requests, a new friends page, and nearby facilities that only list places suited to practising. In version 1.3.0 admins
could first check and correct the course content, and pause matching for
maintenance with a message in the app. Version 1.2.0 brought nearby facilities;
1.1.1 brought account deletion, the country by GPS, learning a language you
already speak, and a Quick Match that looks first for the kind of partner you
chose.

[PROGRESS.md](PROGRESS.md) has the project log, the manual tests and ideas for
later.

## Features in detail

### Accounts and profile

- **Sign up and log in** with Google, or with email and password, with clear
  error messages (wrong password, email already used, weak password, no
  connection, etc.). A new Google member goes straight to the profile steps,
  which ask for the nickname and date of birth. Email confirmation is supported
  when it is switched on in Supabase: the link opens the app and logs in.
- **First-time guide.** The first time a member opens the app on a phone, a
  short guide explains each tab and asks them to tap the next one. It can be
  skipped, and seen again from *Account settings*.
- **Forgot password?** emails a link that opens the app on its *Reset
  password* page. A link that has expired or was already used says so and
  offers a new one, and closing the app on that page does not lose the
  reset. Signed-in members change their password in *Account settings* after
  entering the current one.
- **7-step onboarding**: account, about you (name, nickname, date of birth,
  country, short bio), languages you speak, languages you want to learn with your level,
  goals and weekly practice time, interests, and an optional profile photo
  (camera or gallery). Interests are 3 to 10, or none with *Skip for now*;
  *Preference Match* and the profile then offer to add them. Only languages with practice in Learn can be chosen to
  learn: English, Mandarin, Malay and Japanese. The API checks this too. A
  member who chose another language earlier keeps it until they remove it. A
  language you speak can be learned too, to refresh the basics or go further:
  it starts at Advanced, which opens every lesson below it.
- **Country.** Tapping *Country*, when signing up and in *Edit profile*, finds
  the country you are in with the phone's location. Only the country is saved.
  A list to choose from appears only when the phone cannot tell, for example
  without permission or a signal, so everybody can finish signing up. It stays
  the same until you tap it again.
- **Home** greets you in the language you are learning and shows what to do
  next: find a partner, the next lesson, this week's streak and goal, today's
  quests, a word of the day to hear, say and keep, a mission, and your
  languages. The *Weekly goal*, *Learning* and *Interests* cards open Progress,
  Learn and the page for your interests. Pull down to refresh.
- **Match** starts a *Quick Match* or a *Preference Match*, or a match in one
  of your languages. Below are missions to do with a partner, your last three
  calls, and the community guidelines.
- **Profile** is in five parts, each with its own way to change it: your details
  (*Edit profile*: name, nickname, date of birth, country, bio), *Languages &
  goals*, *Interests*, *Connections* (friends and requests) and *Settings*:
  *Account settings* (light, dark or system theme, app language, notifications,
  password, email, community guidelines, log out) and *Privacy & safety*. Tap
  the photo to change it.
- **App language.** The app starts in English. Once logged in, a member can
  switch to 中文 or Bahasa Melayu in *Account settings*, and every screen
  changes at once. The choice is kept on the phone for that account, so the
  welcome, login and sign-up pages stay in English. Missions and decks written
  in the admin panel, and notifications that Android shows while the app is
  closed, are in English only.
- **Nicknames and friends.** Partners see only your nickname, country,
  languages and interests in matching, calls, chat and history, and your city
  if you choose to show it; accounts without a nickname show as *LinguaLink
  member*. After a call, **Add friend** in the summary or
  in Progress history sends a request. The other member gets a notification and
  a red badge on Profile, and the one who asked gets both once it is accepted.
  The summary and the friends list show how far a request is: waiting, to be
  answered, or friends. When both people ask each other they are friends at
  once. From then on both see each other's real name and photo under *Friends &
  requests*, until either removes or blocks the other. A rejected request
  disappears without a message.
- **Chat with friends.** Tap a friend to open the chat. Messages arrive by
  themselves while it is open, are kept for next time, and show as unread on
  the friend, in Profile and on the Profile tab until they are read. A message
  that could not be sent stays in the chat to try again. Long press a message
  to save a word from it, and report or block the friend from the ⋮ menu.
  Removing or blocking a friend deletes the messages for both people. Each
  chat keeps its newest 1,000 messages.
- **Suspended accounts** are blocked and only see one page: the reason, since
  when and until when. There they can **appeal** once per suspension and later
  read the decision and the reply of the moderators. The page never shows who
  reported them or the admins' internal note.
- **Warnings** from the moderators fill the screen with the reason, the date and
  what the moderators wrote, until the member presses **I understand**. They
  wait until a call, a search or a chat is closed. Pressed without a
  connection, the app tells the API later. A warning limits nothing, and the
  member never sees who sent it or who reported them.
- **Delete account** in *Account settings* deletes the account for good, at
  once. The page first says what goes and what stays, then asks for the
  password and once more to be sure. The profile, photo, city, lessons, words,
  call history, friends and both sides of every chat are deleted; a call that
  is going on ends. People you practised with keep the call, with your
  nickname, in their own history. Reports you made stay with the admins
  without your name, so leaving does not protect someone you reported. Admin
  accounts lose their admin role first, and suspended members wait until the
  suspension is over, or a new account would be a way around it.
- A friendly screen explains missing settings or an unreachable server.

### Matching

- **Quick Match** searches with every language you are learning and also lets
  you help a learner of a language you speak. **Preference Match** is for one
  language, with a mutual exchange, one-way practice with an open Quick Match
  speaker, or a fellow learner.
- *Who do you want to practise with?* in the profile decides whom Quick Match
  looks for first, and what Preference Match starts with. *Open to all* takes
  whoever has waited longest. Nobody only helps while both could practise.
- The exchange type you choose comes first, but does not keep apart two people
  learning the same language: without a better partner they meet as fellow
  learners. To meet fluent speakers only, choose *Fluent* as the partner level.
  Someone who asks for a fellow learner always gets one. Selected topics
  require at least one overlap.
- Both partners see how they would practise and must accept within 24 seconds.
  Either person can leave.
- For local testing, point two signed-in devices at the same API, or at two
  APIs that use the same Supabase project. Try two learners of the same
  language, or two users who speak each other's target language.
- Searches, invitations and live calls are kept in the database, so several
  API servers can share them and a restart does not lose them. They expire
  after 35 seconds without a heartbeat; the app keeps trying for 20 seconds
  when it cannot reach the API. See
  [Several API servers](backend/README.md#several-api-servers).

### Calls

- **Live chat and video** open after both partners accept. Messages are temporary
  and travel through the authenticated API. Tap **Join video** on both devices
  to grant camera and microphone access and connect via WebRTC. Use HTTPS for
  deployed API traffic. Calls connect phone to phone where they can. On
  networks that block that, such as some campus, office and mobile networks,
  they go through a Cloudflare TURN relay (step 6 of setup), over TLS on
  port 443 if necessary. Each person gets their own relay password per call,
  cancelled when the call ends.
- **The chat can be closed** with its arrow, the Chat button or a swipe down on
  its title. The two videos then sit one above the other (side by side when
  the phone is held sideways), and the Chat button counts new messages.
- **View mission** opens the mission in the place of the chat, so both videos
  stay in view. The objectives can be ticked there during the call.
- **In the background** nobody is seen or heard: the app releases the camera
  and mutes the microphone, and turns on again what was on when you return.
- **Session summary** opens after every call, whether you press **End call**,
  press back, or your partner hangs up first. It shows the connected video
  time, the mission objectives you have ticked (you can tick more there) and
  the new words you saved during the call, then reloads Progress. A call that
  never connected video says so and adds no speaking time.

### Learn

- **Learn → Missions** is a path of short practice lessons for English,
  Mandarin, Malay and Japanese, written by the team. Each language has three
  levels (Beginner, Intermediate, Advanced) of six units, and each unit has
  two word lessons, a sentence lesson and a checkpoint. Only the unit being
  worked on is unfolded; a tap on any unit folds or unfolds it.
  - Exercises: choose the meaning or the word, match pairs, put a sentence in
    order and fill in a blank. From Intermediate on, readings are hidden until
    the answer, and learners also type words (English, Malay) or choose their
    reading (Mandarin, Japanese). A wrong answer comes back until it is right.
  - The level in the profile decides the start. Lessons open one after
    another, and a level opens when the one before it is finished. Levels below
    the learner's own are open for review. The API checks this again.
  - A lesson earns 10 XP and a checkpoint 20, with 5 more for no mistakes;
    practising again earns 5. Three stars mean no mistakes, two mean one or
    two. Three **daily quests** start again every day, and a lesson keeps the
    streak going.
  - Meanings are shown in the first of the four languages the learner speaks,
    and can be changed at the top of Learn, for Vocabulary too.
- **Learn → Vocabulary → Course words** is pronunciation practice for the 180
  words of each course language, one level at a time. *Say the next words*, or
  the microphone of a unit or of a single word, opens it:
  - The app says the word, at normal speed or slowly, and the learner says it
    back. A word is done only when the phone understood it; it can be skipped,
    and comes back next time. What the phone heard instead is shown.
  - Speech is recognised by the phone's own service (Google on most phones),
    which may use the internet. The app receives only text. LinguaLink keeps
    which words were said correctly, never a recording.
  - Words that sound the same count as the same ("two" and "too", 是 and 事,
    雨 and 飴), but a wrong Mandarin tone does not (买 and 卖). It checks whether
    a word can be understood; it does not grade an accent.
  - Every word gives 1 XP, once.
- Vocabulary also has the admins' vocabulary decks. **My words** keeps the
  learner's own cards: bookmarked words, words added by hand and chat
  messages, with search, reveal, edit and removal.
- Under the lessons, **Speak with a partner** offers conversation missions of
  the same level, the finished ones last,
  with objectives, discussion prompts, private notes and vocabulary for all 16
  profile languages. Admins publish missions and decks from the admin panel;
  the app ships with five missions and one deck. Launch partner
  practice from a mission to share its topic. During a call, open the mission
  or long press a chat message to make a flashcard. Languages without
  practice lessons still have all of this. Pull down to refresh across devices.
  The authenticated API saves each account's library in a private Supabase
  Storage bucket named `lingualink-learn`. The server creates it on first
  write if missing. Keep this bucket private with no client access policies.
  Writes are serialized per account within one API process.

### Progress

- **Progress** starts with this week: how far the weekly goal is, the streak and
  the check-in. Below are a chart, the totals of all time, one learning language
  at a time, and the latest 100 calls (*See all* on Match opens the page there).
  A language has the same numbers as Learn, because both pages read the same
  record: lessons of the current level, words said, mission objectives, XP and
  saved words. Choosing a language chooses it in Learn too. The chart switches
  between speaking time and XP, and compares a week with the one before; tap a
  bar for everything done that day.
  The goal uses the current profile setting. Task completion reflects all
  three checked objectives per language, independent of proficiency level.
  Manual check-in, a lesson, a course word said correctly, checking an
  objective, saving a word or a connected call marks a day once. A missed full calendar day breaks the current streak.
  Dates use the device offset at the time of check-in or call connection.
  Calls count only overlapping WebRTC connectivity, including silent time.
  The API stores the totals when a match ends. Older undated activity cannot
  be assigned to past days. No audio, video or message content is stored
  in progress history.

### Location

- **Where your partner is.** When two people match, both see the country of
  the other's profile with its flag, on the match page, under the name in the
  call and in the summary. Under *Your location* in Profile, **Show my city**
  adds the city the phone is in. If your partner shows theirs, the match page
  puts them on a map, and if you show yours too, it draws both of you and says
  about how many kilometres are between you. Someone who is abroad shows both:
  *Kuala Lumpur, Malaysia* and *From Japan*. The phone's location is used only
  when you press this button or *Country*, never by itself; **Update** looks again and
  **Stop showing my city** deletes it. LinguaLink saves the city and an area
  about 11 km wide, not the exact position.
- **Nearby facilities.** The card on Home finds the nearest public places to
  practise at: libraries, language schools, community centres and cafés. They
  stand on a map and in a list by kind, the nearest three of each first, with
  the distance in a straight line and a sign for places known to have Wi-Fi.
  You can show one kind in full, open a place for its address and opening
  hours, and press **Get directions** to open it in the phone's map app.
  Without the location you can choose one of 19 towns.
  - The list has about 4,600 places in Malaysia from OpenStreetMap and is part
    of the app. The phone searches it by itself, so the search works without a
    connection and the location never leaves the phone. Map pictures that were
    not seen before need a connection.
  - Places that do not suit practising are left out by their name, such as
    ordinary schools, event halls, food stalls and tea counters. Nobody has
    visited the places, so a café can still be loud or full.
  - The list is as complete as OpenStreetMap, and a place may have closed.
    See [Nearby facilities](#nearby-facilities) to get a newer one.

### Offline

- **Without a connection** the app opens with what it saved last: the profile,
  lessons, words, missions and progress. A line above the tabs says how old it
  is and how many changes wait to be uploaded.
  - Lessons, pronunciation practice, saved words, notes and objectives work as
    usual and are kept on the phone. The app looks for the connection every 20
    seconds and when it is opened again, then sends them in order. Each change
    is written to the phone before it is sent, so closing the app while the
    server is slow loses nothing. When loading takes longer than 10 seconds,
    the saved content can be used until the server answers. Each change counts
    once, for the day it was done if that was at most 7 days ago, otherwise
    for the day it arrives.
  - Matching, calls, friends, editing the profile and the manual check-in need
    a connection. So do logging in and the first start.
  - Logging out deletes everything from the phone, and warns first if
    something is not uploaded yet. If a session ends by itself, only those
    changes stay, for the next login of the same member.
  - The data is in a SQLite database that only the app can read
    (`lib/core/storage/offline_store.dart`).

### Safety

- **Report and block** from the session summary. A report needs a reason
  (harassment, unwanted messages, inappropriate content, spam, promotion,
  seems under 18, or something else), can include details and can block the
  person at the same time. Reports and blocks name the call, never an
  account: the API checks you were in that call and works out who the other
  person was, so the app never sees other users' ids. Blocked people are
  never matched with you, in either direction, and are not told. See and
  undo blocks in **Profile → Privacy & safety**. Reports wait in the
  database with a priority and an *open* status for the admin panel.

### Notifications and announcements

- **Notifications** through Firebase Cloud Messaging, also when the app is
  closed:
  - **Partner found** goes to the member who was waiting when a partner joins
    their search, and expires with the chance to accept (24 seconds).
  - **Account suspended** or **lifted** goes to the member when an admin
    changes their account; the app then reloads it. **Appeal reviewed** goes
    to them when an appeal is rejected, without saying so on a locked screen.
  - **A message about your account** goes to a member who was warned. It does
    not say that it is a warning, or why.
  - **Report reviewed** goes to the reporter when their report is resolved
    or dismissed, without saying what happened.
  - **New mission** or **new vocabulary deck** goes to everyone the first
    time it is published.
  - **New message** goes to a member when a friend writes to them; a tap opens
    that chat.
  - **New friend request** goes to the member who is asked, and **Friend
    request accepted** to the one who asked; a tap opens the friends list. The
    same person's requests are announced once an hour at most.
  - **Announcements** go to everyone, with their title and first lines; a tap
    opens the page under the bell, and so does one on **Report reviewed**.

  While the app is open they appear as a short message inside it instead,
  with a button to the Learn tab for new missions and decks, to the chat for
  a new message, to the friends list for a request or its answer, or to the
  announcement (not during a call or in a chat). Partner found
  shows no message then, because the search page shows the partner and a
  message would cover the buttons of the call. Android 13 and
  later asks for permission first, *Account settings* has a switch to turn
  them off, and logging out stops them on that phone. Notifications never
  include partner names or chat text, because they can show on a locked
  screen.
- **The bell on Home** opens a page with everything there is to tell a member,
  newest first and also without a connection: announcements, new missions,
  friend requests and their answers, chats with unread messages, reviewed
  reports, warnings, rejected appeals and lifted suspensions.
  - Its number counts what is new. Opening the page counts as reading it, on
    every phone of the member, and what was new stays marked while it is open.
  - A tap opens the chat, the friends list or the Learn tab.
  - The cross on a card dismisses it, and **Clear read** dismisses all that are
    not marked as new. This only takes them off the page: a friend request still
    waits for its answer, and a chat keeps its unread messages. A newer message
    in the same chat shows again.
  - A chat that was read, a request that was answered and an announcement that
    was withdrawn go by themselves. What is about one member goes after 30 days.
  - The page is in the app's language. What an admin wrote, such as an
    announcement, is in English.

### Admin website

- **Admin panel** ([admin/](admin/)), online at
  <https://kong74909-cell.github.io/LingualLink/>, a React website for the LinguaLink
  team, styled on the Figma *Admin Web* board. Admins sign in with their
  LinguaLink account; only accounts with the admin role get in.
  - **Overview:** total users and new sign-ups, members who practised in the
    last 24 hours, open and urgent reports, suspended accounts, the top
    language pairs and report reasons of the last 7 days, and the latest
    admin actions.
  - **Statistics:** new users, calls and finished lessons per day for the last
    7 or 30 days, or per week for 12 weeks, each compared with the same time
    before; active users; calls going on now; the most learned languages; and
    how far learners are in each course. Point at a column to read it, or press
    **Show tables** for the same numbers in tables. It shows totals only, never
    one member's activity.
  - **Manage Users:** search by name or email; filter active, suspended or
    admins; see how often each member was warned; open a member to see their
    languages, call count, reports, warnings and suspension history.
  - **Feedback & Reports:** the queue of open reports, most urgent first.
    Open a report to see both people and the call it names (when, how long,
    which languages and mission), then mark it in review, resolve or dismiss
    it with a note, reopen it, or warn or suspend the reported member. A report
    from someone who has deleted their account since says *Deleted account* and
    can still be decided.
  - **Warnings:** press **Warn member** on a member or a report, choose a reason
    and write what the member will read. The member's page keeps every warning,
    with who sent it and when the member read it. Warning from a report resolves
    the report. A warning cannot be changed or taken back. Admins and suspended
    members cannot be warned, and someone who seems under 18 is suspended
    instead.
  - **Suspensions:** suspend for 24 hours, 7 days, 30 days or permanently,
    with a reason and an internal note; lift a suspension early. A timed
    suspension ends by itself. Suspended members cannot match, call or edit
    their profile.
  - **Appeals:** what suspended members wrote, the oldest first, next to the
    suspension with its note and report, the member's reports and their
    earlier suspensions. Approving lifts the suspension at once; rejecting
    keeps it. Either way the admin can write a reply. An appeal whose
    suspension ended, was lifted or was replaced meanwhile shows as *Closed*
    under *All*. The menu shows how many are waiting.
  - **Missions:** create conversation missions (three objectives, up to five
    suggested questions) and vocabulary decks, write words per language as
    `word / reading / meaning`, save drafts and publish them. Learners only
    see published content, and get changes the next time Learn reloads.
    A published mission can be unpublished but not deleted, so learners'
    progress on it stays valid, and one mission always stays published.
  - **Course Content:** read every word, sentence, mission and deck, one language
    at a time, and mark each as fine or as needing a change, with a note. Each
    check says who made it and when. Words from a short list, links and numbers
    are flagged for an admin to judge; nothing is hidden by itself. Words,
    readings and sentences can be corrected here, and earlier versions are kept.
  - **Announcements:** write a title and a text for every member, see how the
    notification and the page will look, then confirm. An announcement cannot
    be edited once it is sent, only withdrawn: it disappears from the app and
    stays in this list. A notification that has arrived stays on the phone.
  - **Settings:** pause matching during maintenance, with a message for members in
    English (or the standard one), and resume it. The panel first
    says how many members are searching and calling. While matching is paused
    nobody can start a new match and searches are stopped; calls go on, and an
    invitation already sent can still be accepted. The Match page shows the
    message and checks again every 30 seconds.
  - **Tables:** press a column to sort by it, once more for the other
    direction, and a third time for the usual order. In a narrow window a table
    scrolls sideways while its buttons stay in view.
  - **Moving around:** a page that was open before shows at once and is brought
    up to date behind it; what the panel remembers is only in that tab's memory
    and gone after a change, a reload or signing out. The filter, order and page
    of a list are in the address, so **Back** returns to the same place. The
    lists load again when an admin comes back to the tab after a minute.
  - **Windows:** closing one with unsaved text asks first. When the API was
    asleep, the panel says that it may need a minute to start.
  - Every admin action is written to an audit log in the same database
    transaction. The API can add to the log but cannot change or delete it.

The design's *Chat Flag Queue* is left out on purpose: chat is encrypted, and
call chat is deleted once delivered, so there is nothing for admins to read.

## Tech stack

| Part | Technology |
| --- | --- |
| Mobile app | Flutter 3.50.1 / Dart 3.14, BLoC (`flutter_bloc`), `go_router`, `supabase_flutter`, `dio` |
| API | Node.js 20+ with Express ([backend/](backend/README.md)) |
| Database, auth, files | Supabase: PostgreSQL with Row Level Security, Supabase Auth, Storage |
| Notifications | Firebase Cloud Messaging (`firebase_messaging` in the app; the API calls FCM's HTTP v1 API directly) |
| Call relay | Cloudflare Realtime TURN (1,000 GB a month free), or a self-hosted coturn server |
| Admin panel | React 19 with Vite, `@supabase/supabase-js` for sign-in only, `lucide-react` icons ([admin/](admin/)) |
| Pronunciation | `flutter_tts` plays a word and `speech_to_text` hears the learner, both with the phone's own free services; no account or key |
| Maps and location | `flutter_map` with OpenStreetMap, `geolocator` for the phone's position; no account or key. Maps © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright) |
| Offline | SQLite (`sqflite`) for saved content and changes that wait to be uploaded |

All services above have free tiers; the project is designed to run at no cost.

## Project structure

```
lib/
  main.dart            App entry point
  app/                 Router, app widget and start-up
  core/                Config, theme, networking, secure storage,
                       validation and shared widgets (logo, buttons, chips...)
    language/          App language and its Chinese and Malay texts
  features/
    auth/              Welcome, log in, sign up, session handling
    chat/              Chat between friends and its unread count
    onboarding/        The profile steps, also used to edit the profile
    profile/           Profile data, API calls and the Profile tab
    guide/             The guide for a member's first time in the app
    home/              Home screen and bottom tabs
    location/          The phone's location, the shared map, and where members are
    notifications/     The bell on Home and its page, and push notifications
    places/            Nearby facilities: the search, the map and the list
    settings/          Account settings
  main_design.dart     The clickable Figma prototype (design reference)
backend/               Express API (see backend/README.md)
admin/                 Admin panel website (React + Vite)
supabase/              Database migrations and seed data
render.yaml            Settings for putting the API online
assets/design/         Figma export used by the prototype
assets/icons/          Icons from the design
assets/places-my.json  The places of Nearby facilities, from OpenStreetMap
tool/places.mjs        Gets a newer list of these places
```

## Setting up

You need Flutter 3.50.1, Node.js 20 or later, Android Studio with an Android
emulator, and a free [Supabase](https://supabase.com) project.

1. **Database.** In the Supabase dashboard, open **SQL Editor** and run, in
   order: `supabase/migrations/0001_accounts.sql`, `supabase/seed.sql`,
   `supabase/migrations/0002_grants.sql`, `supabase/migrations/0003_safety.sql`,
   `supabase/migrations/0004_admin.sql`, `supabase/migrations/0005_missions.sql`,
   `supabase/migrations/0006_push_tokens.sql`,
   `supabase/migrations/0007_match_queue.sql`,
   `supabase/migrations/0008_courses.sql`,
   `supabase/migrations/0009_friend_chat.sql`,
   `supabase/migrations/0010_appeals.sql`,
   `supabase/migrations/0011_statistics.sql`,
   `supabase/migrations/0012_member_locations.sql`,
   `supabase/migrations/0013_announcements.sql`,
   `supabase/migrations/0014_warnings.sql`,
   `supabase/migrations/0015_account_deletion.sql`,
   `supabase/migrations/0016_learn_spoken_languages.sql`,
   `supabase/migrations/0017_matching_pause.sql`,
   `supabase/migrations/0018_course_review.sql`,
   `supabase/migrations/0019_admin_lists.sql`,
   `supabase/migrations/0020_notifications.sql`.
2. **Email sign-up.** Under **Authentication → Sign In / Providers → Email**,
   turn on **Enable Email provider**. For local testing you can turn off
   **Confirm email**; the app also handles confirmation when it is on.
   - Under **Authentication → URL Configuration → Redirect URLs**, add
     `lingualink://auth/reset` (password resets) and
     `lingualink://auth/callback` (email confirmation and Google), so that
     these links open the app.
   - Supabase's own email service only sends to members of the project's team,
     and only 2 emails an hour. For everybody else, connect an email service
     under **Authentication → SMTP Settings** *before* turning on **Confirm
     email**. Otherwise nobody outside the team can finish signing up.
   - **Google login (optional).** In the
     [Google Cloud console](https://console.cloud.google.com/auth/clients),
     create an OAuth client of the type **Web application**. As its authorized
     redirect URI, use the callback URL that Supabase shows under
     **Authentication → Sign In / Providers → Google**. Enter the client ID and
     secret on that Supabase page and enable it. While it is off, the button
     says that Google login is not available yet. The app asks Google only for
     the name, email and photo, so everybody can log in, also while the Google
     app is still in testing.
3. **API.** Copy `backend/.env.example` to `backend/.env` and fill in
   `SUPABASE_URL` and the secret (service role) key, then:

   ```
   cd backend
   npm install
   npm run dev
   ```

   The API listens on `http://localhost:8080/api/v1`. `npm install` is only
   needed the first time; see [Running the app](#running-the-app) for every
   time after that.
4. **App settings.** Copy `config/dev.example.json` to `config/dev.json` and
   fill in your Supabase URL and publishable (anon) key. Keep `API_BASE_URL`
   as `http://10.0.2.2:8080/api/v1`, which is how the Android emulator reaches
   your computer.
5. **Notifications (optional).** In the [Firebase console](https://console.firebase.google.com),
   create a project (Analytics can stay off) and add an Android app with the
   package name `com.example.lingual_link`.
   - Download `google-services.json` into `android/app/`. Git ignores it, and
     without it the app still builds, with notifications off.
   - Under **Project settings → Service accounts**, choose **Generate new
     private key** and save the file outside the project folder. Put its path
     in `backend/.env` as `FIREBASE_SERVICE_ACCOUNT_FILE`. It is a secret,
     like the Supabase secret key.
   - To check the setup, sign in on the app, then run
     `npm run push:test -- <member id>` in `backend/`. The member id is in
     the admin panel's address bar on that member's page.
6. **Call relay (optional).** In the [Cloudflare dashboard](https://dash.cloudflare.com),
   open **Realtime → TURN Server** and choose **Create**. Not *Serverless
   SFU*: its App ID and secret look the same but do not work here. Put the
   key ID and its secret in `backend/.env` as `CLOUDFLARE_TURN_KEY_ID` and
   `CLOUDFLARE_TURN_KEY_API_TOKEN`; the secret is shown only once. Without
   them, calls still work wherever a direct connection is possible.
   - To check the setup, run `npm run relay:check` in `backend/` and open
     <http://127.0.0.1:8790> in Chrome or Edge. Every row should say Pass
     (the last row is information only).
7. **Run the app:**

   ```
   flutter pub get
   flutter run --dart-define-from-file=config/dev.json
   ```

   In Android Studio, open **Run → Edit Configurations → main.dart** and put
   `--dart-define-from-file=config/dev.json` in **Additional run args**.
   Without it, the app opens a screen saying its settings are missing.

### An APK for other phones

The emulator reaches the API on your own computer, but other phones cannot.

1. Put the API online: see [Put the API online](backend/README.md#put-the-api-online).
2. Copy `config/dev.json` to `config/release.json` and set `API_BASE_URL` to the
   new address. The team's is `https://lingualink-api-hctl.onrender.com/api/v1`.
   Git ignores this file too.
3. Build it:

   ```
   flutter build apk --release --dart-define-from-file=config/release.json
   ```

   The file is `build/app/outputs/flutter-apk/app-release.apk`. It works on
   phones and emulators. Add `--target-platform android-arm64` for a smaller
   file that only fits phones.

A release only accepts an address that starts with `https://`; otherwise it
opens a screen that says so. It is signed with the debug key of the computer
that built it, so a phone can only update it with an APK from the same
computer. Google Play needs a signing key and an application ID of your own.

## Running the app

The app needs the API to be running while you use it. Each time you work on
the project:

1. **Start the API** in its own terminal and leave that terminal open:

   ```
   cd backend
   npm run dev
   ```

   Wait for `LinguaLink API listening on http://localhost:8080/api/v1`. The
   server restarts by itself when you change files under `backend/src`.
   Press `Ctrl+C` to stop it.
2. **Check it** (optional): open <http://localhost:8080/api/v1/health?deep=1>
   in a browser. It should show `{"status":"ok"}`, which means the API is up
   and can reach the database.
3. **Start the emulator** from Android Studio's Device Manager.
4. **Run the app** with the `main.dart` run configuration in Android Studio,
   or from a second terminal in the project folder:

   ```
   flutter run --dart-define-from-file=config/dev.json
   ```

### If the app does not start

| What you see | Cause | Fix |
| --- | --- | --- |
| The app opens on "Can't reach LinguaLink. Check your internet connection." | The API is not running, so nothing answers at `10.0.2.2:8080` | Start it with `npm run dev` (step 3), then press **Try again** |
| The build fails with `Error when reading '.../Pub/Cache/...': The system cannot find the path specified`, followed by many errors such as `BlocProvider`, `GoRoute` or `Dio` not found | Packages are missing from your local Pub cache | Run `flutter pub get`, then run the app again |
| "LinguaLink needs its settings" | The app was started without `config/dev.json` | Add `--dart-define-from-file=config/dev.json` (see step 7 above) |
| Quick Match shows "Something went wrong on our side." and the API log says `Could not find the table 'public.user_blocks'` | The safety migration has not been run | Run `supabase/migrations/0003_safety.sql` in the Supabase SQL Editor |
| The app shows "Something went wrong on our side." everywhere and the API log says `column profiles.suspended_until does not exist` | The admin migration has not been run | Run `supabase/migrations/0004_admin.sql` in the Supabase SQL Editor |
| Learn shows "LinguaLink had a problem. Try again in a moment." above the missions, and the admin Missions page says "The LinguaLink database needs an update." | The missions migration has not been run | Run `supabase/migrations/0005_missions.sql` in the Supabase SQL Editor |
| Quick Match and saving in Learn fail, and the API log says `Could not clear old matches` or `Could not look for finished calls` | The shared matchmaking migration has not been run | Run `supabase/migrations/0007_match_queue.sql` in the Supabase SQL Editor |
| Learn says "The practice lessons could not be loaded." | The courses migration has not been run | Run `supabase/migrations/0008_courses.sql` in the Supabase SQL Editor, then press **Retry** |
| Opening a chat with a friend shows "LinguaLink had a problem. Try again in a moment." | The friend chat migration has not been run | Run `supabase/migrations/0009_friend_chat.sql` in the Supabase SQL Editor, then press **Try again** |
| A suspended member sees "LinguaLink had a problem. Try again in a moment." instead of the reason, or the admin Appeals page asks for a database update | The appeals migration has not been run | Run `supabase/migrations/0010_appeals.sql` in the Supabase SQL Editor, then press **Check again** or **Try again** |
| The admin Statistics page asks for a database update | The statistics migration has not been run | Run `supabase/migrations/0011_statistics.sql` in the Supabase SQL Editor, then press **Try again** |
| **Show my city** in Profile shows "LinguaLink had a problem. Try again in a moment." | The member locations migration has not been run. Countries work without it | Run `supabase/migrations/0012_member_locations.sql` in the Supabase SQL Editor, then press it again |
| A member's page in the admin panel asks for a database update, and **Warn member** is missing | The warnings migration has not been run. Everything else works without it | Run `supabase/migrations/0014_warnings.sql` in the Supabase SQL Editor, then open the member again |
| **Delete account** says "LinguaLink had a problem. Try again in a moment." | The account deletion migration has not been run, so nothing was deleted | Run `supabase/migrations/0015_account_deletion.sql` in the Supabase SQL Editor, then press it again |
| Saving a language in both *Languages you speak* and *Languages you want to learn* says "LinguaLink had a problem. Try again in a moment." | The migration that allows it has not been run. The profile stays as it was | Run `supabase/migrations/0016_learn_spoken_languages.sql` in the Supabase SQL Editor, then save again |
| The admin Announcements page asks for a database update | The announcements migration has not been run | Run `supabase/migrations/0013_announcements.sql` in the Supabase SQL Editor, then press **Try again** |
| The page under the bell says "Your notifications could not be loaded" although there is a connection | The notifications migration has not been run | Run `supabase/migrations/0020_notifications.sql` in the Supabase SQL Editor, then press **Try again** |
| The admin Settings page asks for a database update | The matching pause migration has not been run. Matching works without it, but cannot be paused | Run `supabase/migrations/0017_matching_pause.sql` in the Supabase SQL Editor, then press **Try again** |
| The admin Course Content page asks for a database update | The course review migration has not been run. Learners notice nothing | Run `supabase/migrations/0018_course_review.sql` in the Supabase SQL Editor, then press **Try again** |
| Sorting a table in the admin panel asks for a database update | The admin lists migration has not been run. The tables work without it, in their usual order | Run `supabase/migrations/0019_admin_lists.sql` in the Supabase SQL Editor, then press the column again |
| **Show my city** or **Country** says the phone could not find its approximate location | Only the approximate location is allowed. Android then uses Wi-Fi and mobile masts, not GPS, and an emulator has neither | Press **Open settings**, then **Permissions → Location → Use precise location** |
| **Show my city** or **Country** says the area could not be looked up | Android asks Google for the name of the place, which needs a connection and Google's services | Check the connection and try again, or press **Choose from a list** under *Country* |
| **Show my city** shows Mountain View, or **Country** finds the United States, on an emulator | Emulators start at Google's office | Set another point under **Extended controls (⋮) → Location** |
| The build fails with `Plugin directory does not exist: ...\flutter_tts-...` | The packages are missing from your Pub cache, or were downloaded by a program that keeps its own copy of it | Run `flutter pub get` in your own terminal, then build again |
| Pronunciation practice always says "No words heard" on an emulator | The emulator does not use the computer's microphone by default | Turn on **Extended controls (⋮) → Microphone → Virtual microphone uses host audio input**, or use a real phone |
| Pronunciation practice says the phone has no speech recognition, voice or language | Google's speech service is off, missing or without that language | Install or update *Speech Recognition & Synthesis* by Google from the Play Store and download the language in its settings |
| No notifications arrive, and the API log says `Push notifications are off` | `FIREBASE_SERVICE_ACCOUNT_FILE` is not set in `backend/.env` | Set it (step 5 above); the API restarts by itself |
| No notifications arrive, and `npm run push:test` says the member has no phone registered | The notifications migration has not been run, notifications are off in *Account settings*, or Android blocked them | Run `supabase/migrations/0006_push_tokens.sql`, then check the switch in *Account settings* and the app's notification permission |
| Calls never connect on some Wi-Fi or mobile networks, and the API log says `No call relay` | No relay is set up, and that network blocks direct calls | Set up the call relay (step 6 above) |
| The API log says `Relay password not issued (Cloudflare answered 404)` | The key ID is not a TURN key, for example a Serverless SFU app ID or the account ID | Create a key under **Realtime → TURN Server** and use its ID and secret (step 6 above) |
| The API log says `Relay password not issued (Cloudflare answered 401)` | The secret does not belong to that key | Copy the secret again, or create a new TURN key |
| The link in a password reset email opens a web page instead of the app | The app's address is not allowed in Supabase | Add `lingualink://auth/reset` to the Redirect URLs (step 2 above), then ask for a new email |
| The confirmation link or Google opens a web page instead of the app | The app's address is not allowed in Supabase | Add `lingualink://auth/callback` to the Redirect URLs (step 2 above) |
| Nobody receives the confirmation email | **Confirm email** is off, or no email service is connected | See step 2 above |
| A new reset link says it has expired | Gmail groups the emails, so the link you see is from an older one | Open the newest email and tap **•••** at its end to show its link |
| The admin panel says "No admin access" | The account does not have the admin role | Run the `update public.profiles set role = 'admin' ...` statement in [Admin panel](#admin-panel) |
| The API stops with `Missing or invalid settings: ...` | `backend/.env` is missing or not filled in | Copy `backend/.env.example` to `backend/.env` and fill it in (step 3 above) |

### Course content

The words and sentences of the practice lessons are in two tables. Change them
on the admin panel's **Course Content** page: it checks the rules below before
saving and keeps the earlier version. The app shows the change after a pull to
refresh, and members keep their progress. One row is one idea in all four
languages.

- `course_words`: the word in `en`, `zh`, `ms` and `ja`, with pinyin in
  `zh_reading` and romaji in `ja_reading`. Within a unit no word may appear
  twice in any language, or a question would have two right answers.
- `course_sentences`: put a space between the tiles in every language,
  Mandarin and Japanese too (the app removes it), and give one reading per
  tile. Leave out the final full stop, and tick `question` for a question.
  If another order is also correct, add it after ` / `.
- `course_units`: never change the `id` of a unit; members' progress is stored
  under it.

A check belongs to one language and one version of the text. After a change,
also one made in Supabase's **Table Editor**, that language counts as not checked
again. The Table Editor does not check the rules and keeps no earlier version.

The flagged words are in `backend/src/content-words.js`, for the four course
languages. The list is short on purpose and does not replace reading the texts.

`supabase/migrations/0008_courses.sql` holds the content a new project starts
with.

### Nearby facilities

The places are in `assets/places-my.json`. To get a newer list from
OpenStreetMap, run this in the project folder and build the app again:

```
node tool/places.mjs
```

It leaves out places that are private, only for staff or on the map twice, and
those with a name that does not suit practising a language. The words it looks
for are at the top of the file (`UNSUITABLE`, `DISH` and `SUITABLE`): add one
there if a wrong place turns up. If OpenStreetMap is busy, nothing changes; try
again a few minutes later.

### App texts in Chinese and Malay

Screens ask for their texts in English: `tr('Log out')`, or with a value
`tr('Report {name}', {'name': name})`. The translations are in
`lib/core/language/zh.dart` and `ms.dart`, with the English text as the key.

- **New text:** wrap it in `tr()` and add a line to both files. A text without
  a translation is shown in English.
- **Names from the database** (languages, levels, interests, goals, unit
  titles) stay in English in the data and are translated where they are shown,
  because the app compares them. Add new ones to both files too.
- **Another language:** add it to `AppLanguage` in `language.dart` with its own
  file of texts.

### Admin panel

1. **Make an account an admin.** In the Supabase **SQL Editor**, run this
   with the email of an existing LinguaLink account:

   ```sql
   update public.profiles set role = 'admin'
   where id = (select id from auth.users where email = 'you@example.com');
   ```

   Admin accounts cannot be suspended from the panel. To remove admin
   access, run the same statement with `role = 'user'`.
2. **Start the API** as above (`cd backend`, `npm run dev`).
3. **Start the panel** in another terminal:

   ```
   cd admin
   npm install
   npm run dev
   ```

   `npm install` is only needed the first time. The panel reads the Supabase
   URL and publishable key from `config/dev.json`, and in development it sends
   `/api` requests to the local API, so nothing else needs setting up.
4. Open <http://localhost:5173> and sign in with the admin account.

The team's panel is online at <https://kong74909-cell.github.io/LingualLink/>,
on the same data. To put one online yourself, see
[Put the admin panel online](backend/README.md#put-the-admin-panel-online).

## Tests

The automated tests are kept by the team and are not part of this repository.
All of them passed on version 1.7.0: 314 for the app, 274 for the API and 79 for
the admin panel. We also tried the features by hand on Android emulators against
the live Supabase project. [PROGRESS.md](PROGRESS.md) lists these manual tests,
and the ones that need physical phones.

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
- Audio and video are never stored. Chat messages and call signals pass
  through the database encrypted by the API, so they cannot be read there.
  They are deleted once delivered, at the latest when the call ends, and
  their tables stay out of the database's change log and physical backups.
  This is not end-to-end encryption: the API itself handles the messages.
- Messages between friends are stored encrypted by the API until the friendship
  ends, and deleted when either friend removes or blocks the other. No admin
  page shows them, and notifications contain neither the message nor the name
  of the friend. The encryption key comes from the Supabase secret key: after
  replacing that key, older messages can no longer be read.
- Pronunciation practice uses the phone's speech service, which may send the
  voice to its maker (Google on most phones) to turn it into text. The app
  sends LinguaLink only the course words that were said correctly, and the API
  accepts nothing else.
- For safety reports the database keeps only who practised with whom and when
  (`practice_sessions`), so admins can review a report without access to the
  private conversation.
- Appeals are kept with the suspension they belong to (`suspension_appeals`)
  and deleted with the account. Only the API can read them.
- For the admin Statistics page the database keeps how many lessons a member
  has finished, per language and per day (`learning_stats`), and nothing else
  from their learning file. Admins only get totals of it.
- Partners see a member's city only while the member chooses to show it
  (`member_locations`). The phone rounds its position to one decimal (about
  11 km) before sending it, the API rounds it again, and only the last one is
  kept, so nobody can follow where a member has been. Android looks up the
  city with Google, from a position rounded to about 1 km. Only the API can
  read the table, and a row is deleted when the member stops showing the city
  or their account is deleted. Showing the country cannot be switched off;
  the profile says that partners see it.
- Nearby facilities asks for the location only on its own page. The phone
  searches a list inside the app, so the position is neither sent nor saved.
- The map pictures come straight from OpenStreetMap, which can tell what part
  of the map is open.
- The Firebase service-account key stays outside the project, and only its
  path is in `backend/.env`. `android/app/google-services.json` holds only
  public app identifiers and is ignored by Git too. Phone tokens for
  notifications are kept in `push_tokens`, which only the API can read.
- The Cloudflare TURN key stays in `backend/.env`. The app only receives
  short-lived relay passwords, one per person per call. The API cancels them
  when the call ends, which stops Cloudflare billing for them at once, and
  they expire after 4 hours regardless.
- The admin panel holds only the publishable key and uses Supabase just to
  sign in. Every admin request goes to the API, which checks the signed-in
  account has the admin role on every call. The admin database functions
  can only be called with the secret key, and every admin action is recorded
  in an append-only audit log.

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

The places in `assets/places-my.json` are © OpenStreetMap contributors, under the
[Open Database License](https://www.openstreetmap.org/copyright).

The Noto Sans JP and KR font subsets in `assets/design` are under the SIL Open
Font License (`assets/design/OFL.txt`). The Inter font licence is in
`web/Inter-LICENSE.txt`.
