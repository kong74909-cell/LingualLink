# LinguaLink project progress

Updated: 2 January 2027 | Version: 1.7.1 | Deadline: 2 January 2027

The main features of the app, the API and the admin panel are all finished, and so are the 6 required features of the assignment. The tests on real phones are done. What is left is a few checks with test accounts, the report, and some admin features if there is time.

- **App:** [Download LinguaLink-1.7.1.apk](https://github.com/kong74909-cell/LingualLink/releases/download/v1.7.1/LinguaLink-1.7.1.apk)

The features and the setup steps are in [README.md](README.md), and the API in [backend/README.md](backend/README.md).

## The 6 required features of the assignment

| Requirement | Status | Current state |
| --- | --- | --- |
| Secure login (sign-up, login, token management) | ✅ Done | Sign-up and login by email or with Google, password reset, and login tokens stored encrypted on the phone |
| MVVM/BLoC dashboard | ✅ Done | The home and progress pages use BLoC, with data from the API |
| Location features (GPS map, nearby places) | ✅ Done | Finds the nearest libraries, cafés and other facilities by GPS and shows them on a map and in a list; when matching and in calls, both partners see where the other one is and how far away. Tested on real phones |
| Data submission (camera, gallery, form validation) | ✅ Done | The profile photo can be taken with the camera or picked from the gallery, and forms check what is entered |
| Local offline cache | ✅ Done | SQLite keeps the lessons, words, progress and profile; lessons also work offline and upload by themselves once there is a connection. Tested on real phones |
| Push notifications and alerts | ✅ Done | Firebase push notifications, shown as a message inside the page while the app is open |

## Finished

### App

- **Google login:** "Continue with Google" on the login and sign-up pages. An account that signed up by email can also log in with Google when both use the same address.
- **First-time guide:** a short interactive tour of the five tabs, which can be skipped and seen again from "Account settings".
- **Account:** sign-up, login, password reset, password change, a 7-step profile setup whose interests and photo can be skipped, and editing the profile and photo.
- **Account deletion:** members can permanently delete their own account and all its data in "Account settings", after entering their password and confirming once more. Reports they submitted are kept for the admins to handle, but without their name. An admin account has to give up its admin role first. A suspended member cannot delete the account, so that nobody gets around a suspension with a new one.
- **Matching:** Quick Match, Preference Match, and a start only after both sides accept. Quick Match first looks for the kind of partner the member chose under "Who do you want to practise with?", and looks for others when nobody suitable is there; with "Open to all" it picks whoever has waited longest. When an admin pauses matching, the matching page shows a message, and matching works again as soon as it is resumed.
- **Learning a language you already speak:** members can choose a language they speak as one to learn, to strengthen the basics or keep improving, and pick the level themselves.
- **Country by GPS:** when signing up or editing the profile, a tap on "Country" finds the current country, and only the country is saved. The list can only be used when the phone cannot find its location.
- **Partner's location:** the matching, call and summary pages show the partner's flag and country. After a member chooses to show their city on the "Profile" page, the partner also sees the approximate place on a map and the distance in kilometres. Only the city and an area of about 11 km are saved, and this can be turned off at any time.
- **Nearby facilities:** opened from the home page. GPS finds the nearest libraries, language schools, community centres and cafés, grouped by type with the nearest 3 of each first, and places with Wi-Fi are marked. Members can see all of them, check the opening hours and open a map app for directions. The list has about 4,600 places in Malaysia; places unsuited to practising (ordinary secondary schools, calligraphy classes, halls, snack stalls, bubble tea shops and so on) were removed by name. It is stored inside the app, so it also works without a connection and the member's location never leaves the phone.
- **Calls:** video and voice, mute, camera off, chat during the call, and an automatic switch to a relay server on restricted networks. The chat can be closed with a button or a swipe down; the two videos then sit one above the other, and the Chat button shows the number of unread messages.
- **After a call:** a summary page, saving words, adding a friend, reporting and blocking.
- **Learn:** English, Mandarin, Malay and Japanese courses, each with 18 units, 180 words and 72 sentences, plus XP, stars and daily quests.
- **Pronunciation practice:** word exercises done by voice; no recording is kept.
- **Missions and word cards:** 5 conversation missions and word cards, and members can add their own words.
- **Progress:** weekly goal, streak, charts and call history, with the same numbers as Learn.
- **Friends:** nicknames, friend requests, friend chat and unread counts. Receiving a request and having one accepted both bring a notification and a red dot. The call summary and the friends page show the state of a request (waiting for the other person, waiting for you, already friends), and when both people send a request they become friends right away.
- **Suspensions and appeals:** a suspended member can see the reason and the end date, and submit an appeal.
- **Warnings:** members see the reason, the date and the admin's explanation, and the warning closes only after they tap "I understand". It never covers the screen during a call, matching or a chat, and appears afterwards instead.
- **Notifications:** the bell on the home page shows how many notifications are new, and opens one list of announcements, new missions, friend requests, unread chats, reviewed reports, warnings and appeal results. The list can also be read offline. Read ones can be dismissed one by one or all at once. What admins write is in English only.
- **Offline use:** without a connection the app shows what is saved on the phone and when it was last updated. Members can keep doing lessons, practising pronunciation and saving words; everything uploads by itself once there is a connection and is never counted twice. The check-in and matching need a connection.
- **Settings:** light and dark theme, an interface in English, Chinese and Malay, and notification switches.

### Admin panel

The admin panel is a website only; the mobile app has no admin features.

- **Overview:** numbers of members, reports and suspensions, and the latest admin actions.
- **Statistics:** charts of new members, calls, lessons, popular languages and lesson completion.
- **Manage Users** lets admins search for members, view profiles and check warning and suspension history. Select the warning triangle beside an active learner to issue a warning or suspend the account for 24 hours, 7 days, 30 days or permanently. Select Lift to end a suspension early.
- **Feedback & Reports** groups reports and suspension appeals in one place. Admins can filter reports by priority, warn or suspend a reported member and review appeals in the Appeals tab. They can include a reply when approving or rejecting an appeal.
- **Missions:** add, edit and publish missions and word cards.
- **Course Content** lets admins search across languages, filter by level and edit words, sentences, missions and vocabulary decks directly. Earlier versions remain available.
- **Announcements:** send an announcement to all members, with a preview before sending, and withdraw it afterwards.
- **Settings** shows the administrator's profile and saves the sidebar name, font, text size and notification badge preferences in the browser. Admins can also pause matching for maintenance with an optional message. Calls in progress continue.
- **Tables:** click a column name to sort. In a narrow window the tables scroll sideways and the buttons on the right always stay visible.
- **Switching pages:** a page opened before appears at once and then updates in the background. Filters, sorting and page numbers are kept, and "Back" returns to the same position.
- **Dialogs:** closing one with unsaved text asks first. When the first load after the API has been asleep is slow, the panel explains why.
- **Audit log** records moderation and platform changes. Recent entries appear in Overview and cannot be edited or deleted through the panel.

### Server and security

- The API runs on Render (free plan, which sleeps after 15 minutes without use) and the admin panel on GitHub Pages, so nobody has to keep their own computer running.
- An Express API with a Supabase database, and 20 database migration files (`0001` to `0020`).
- Every table has its access protection turned on, and the app can only read and write through the API.
- Chat messages are stored encrypted, and admins cannot see chats or calls.

### Test results

| Part | Latest automated test run |
| --- | --- |
| App | 317 passed |
| API | 281 passed |
| Admin panel | 79 passed |

Since 28 December the automated test files are kept only on the team's computers and not on GitHub.

Matching, both partners' locations, friend chat, push notifications, password reset, appeals (approving), the statistics page, announcements, warnings, account deletion, learning a language you speak, pausing matching and editing the course content were also tested with real data.

On 27 December we fixed the problem "my camera is on, but my partner cannot see me" (1.5.0): sometimes the partner's video was not attached, and a camera that the app itself had turned off did not come back. Before the fix, 5 of 20 repeated first calls on emulators had the problem; after it, all 12 were fine.

The offline features were tested on an emulator in flight mode (the learning records went to a test server, so no real member's records were changed): opening the app offline, doing a lesson, saving a word, reopening the app, an expired login, a server that does not respond, and uploading only once after the connection returned.

## To do

### Priority 1: required features of the assignment

#### 1. Local offline cache

SQLite keeps the content that was loaded last (`lib/core/storage/offline_store.dart`).

- [x] Lessons, words, progress and the profile can still be seen without a connection
- [x] Pages clearly show that the app is offline and when the content was last updated
- [x] Lessons finished offline are saved on the phone first, upload by themselves once there is a connection, and are not counted twice
- [x] When the server does not respond, changes are also saved on the phone first and are not lost when the app is closed
- [x] Logging out clears the content on the phone
- [x] Test everything once on a real phone in flight mode (the API also has to be updated to the same version)

**Done when:** a lesson can still be done in flight mode, and the progress is correct after the connection returns.

### Priority 2: new admin panel features

#### 2. Course content management (large)

Mainly for checking the courses for content that breaks the rules, and correcting problems directly.

Checking:

- [x] See all units, words, sentences, missions and word cards, with filters by language and level, and search
- [x] Automatically mark words that may break the rules, web addresses and numbers; an admin decides, and nothing is deleted automatically (the word list is short and cannot replace a check by a person)
- [x] Each item can be marked "Not checked", "Fine" or "Needs a change", with who checked it and when; each language is checked separately, and changed content has to be checked again

Editing:

- [x] Edit words, readings and sentences directly in the panel (missions and word cards are edited on the Missions page)
- [x] Check the rules before saving, for example no repeated words in the same unit
- [x] Record every change in the audit log, keep the content from before the change, and allow going back to an old version
- [x] Go through everything once on the local test database: check, mark, edit, go back to an old version
- [x] Run `supabase/migrations/0018_course_review.sql` in Supabase
- [x] Try it once with an emulator and the real database: change a word, see the new content after refreshing the app, then change it back
- [ ] Ask team members who know Malay and Japanese to check all the content
- [x] Go live: update the API and the admin website together with the system settings (24 December, 1.3.0)

**Done when:** a word is changed in the panel, and the new content shows after refreshing the app.

#### 3. Warning members (medium)

A warning can be sent before an account is suspended.

- [x] Send a warning from the member's profile or the reports page, with a reason and an explanation
- [x] The member sees the warning in the app, and it closes only after they tap "I understand"
- [x] Send a notification, but do not show the reason on the lock screen
- [x] The panel shows the number of warnings and the history of each member
- [x] The app's text is available in English, Chinese and Malay
- [x] Run `supabase/migrations/0014_warnings.sql` in Supabase
- [x] Send a warning to a test member and check the notification, the app screen and the record in the panel
- [x] Try it again on a real phone

**Done when:** after a warning is sent, the member can see it in the app and the panel has a record of it.

#### 4. Announcements (small)

Send a message to all members, for example about maintenance times or new features.

Announcements and the announcements page are in English only, without Chinese or Malay versions.

- [x] Enter a title and a text, preview them before sending, and confirm once more
- [x] Members get a notification and can read the announcement again in the app
- [x] The panel has a list of announcements, and old ones can be withdrawn
- [x] Run `supabase/migrations/0013_announcements.sql` in Supabase
- [x] Send a real announcement: both emulators received it, and it disappeared from both after it was withdrawn
- [x] Try it again on two real phones

**Done when:** an announcement is sent and both phones receive it.

#### 5. System settings (medium)

- [x] Matching can be paused for maintenance without affecting calls in progress
- [x] A message can be entered, which the matching page of the app shows to members (a standard message is shown when it is empty; in English only, like the announcements)
- [x] Confirm once more before saving, and record it in the audit log
- [x] Go through everything once on the local test database: pause, stop the members who are searching, calls continue, resume
- [x] Run `supabase/migrations/0017_matching_pause.sql` in Supabase (the first version could not save the pause; it was corrected and run again)
- [x] Try it once with an emulator and the real database: pausing, changing the message, resuming and the audit log are all correct (24 December)
- [x] Try it once with two phones: pause matching during a call, and the call is not cut off
- [x] Go live: update the API on Render and the admin website, and release a new APK (24 December, 1.3.0)

**Done when:** no new match can start after pausing, and matching works right away after resuming.

#### 6. Tidying up the screens (small)

Done last, so that the new pages could be tidied up at the same time.

- [x] In a narrow window, the buttons on the right of a table are not cut off
- [x] The member, report, suspension and appeal tables can be sorted by column (click once to sort, again to reverse, and a third time for the original order)
- [x] Audit log entries from the same moment are shown in the correct order
- [x] Check the look of all pages on a computer and in narrow windows (1366, 1024, 760 and 500 wide, with the test database and made-up members)
- [x] Run `supabase/migrations/0019_admin_lists.sql` in Supabase
- [x] Try it once with the real database: every column of the four tables can be sorted, and the audit log is in the correct order (25 December)
- [x] Go live: update the admin website and the API on Render, and try every column of the four tables online (25 December, no new APK needed)

**Done when:** all pages can be used normally in a narrow window.

#### 7. Overall optimisation (medium)

- [x] Faster to open: fonts down from 876 kB to 67 kB, and the program from 152 kB to 121 kB (compressed)
- [x] Faster to switch: opening the same page again went from 0.5–2.3 seconds to under 0.05 seconds, and from 3 requests per switch to 1
- [x] Filters, sorting and page numbers are kept in the web address, so they are not lost after going back or reloading
- [x] Dialogs: a reminder about unsaved content before closing, buttons that are always visible, and keyboard focus that never moves behind the dialog
- [x] Grey placeholders while loading; an explanation when the API has been asleep; when one page fails, the others still work
- [x] Open all 10 pages with the real database (viewing only, without changes), then check the screens with made-up members
- [x] Go live: updated together with the tidied screens; logged in again online with a password and opened all 10 pages (25 December)

**Done when:** a page opened before appears at once, and no old content shows after a change.

### Priority 3: testing in practice

- [x] Match and hold a video call between two real phones, one of them on a more restricted network such as the campus network
- [x] Switch to the camera app and back during a call, and turn Camera off and on again, checking the video on both sides (27 December, two emulators, the 1.5.0 APK)
- [x] Find the country by GPS on a real phone: when signing up and when editing the profile
- [x] Show the city on a real phone (also indoors), and see the partner's location when matching
- [x] Nearby facilities: searched on an emulator with locations in Kuala Lumpur and Sibu, and also tried filters, directions, choosing a city, no connection and the Chinese interface (24 December)
- [x] Look for nearby facilities by GPS on a real phone, and check that distances and directions are correct
- [x] Try the pronunciation practice in all four languages on a real phone
- [x] Connect an email service in Supabase, then turn on **Confirm email** and sign up on a real phone: the link opens the app and logs in, logging in before that is refused, and the link can be sent again (30 December)
- [x] Set up Google login in Google Cloud and Supabase, then try it on a real phone with a new and an existing account (30 December)
- [x] Open the mission during a call between two real phones: both videos stay in view, and Back closes the mission first (1.6.0; tested by hand, confirmed on 2 January)
- [x] Run `supabase/migrations/0020_notifications.sql` in Supabase, then update the API on Render (31 December)
- [x] Notifications under the bell on a real phone with the online API: the number goes after reading, read ones can be dismissed one by one or all at once, and they stay away after the app is opened again (31 December)
- [x] Update the API on Render **before** releasing the app with "Skip for now" on the interests step; the API of 1.7.0 refuses a profile without interests (2 January)
- [x] Skip the interests when signing up on a real phone with the online API, then add them from Preference Match (1.7.1; tested by hand, confirmed on 2 January)
- [x] Reject an appeal, and check the notification and the reply the member receives (tested by hand, confirmed on 2 January)
- [x] Check "Calls right now" on the statistics page while somebody is in a call (tested by hand, confirmed on 2 January)
- [x] Go through the whole path once, from a report in the app to handling it in the panel (tested by hand, confirmed on 2 January)
- [x] Publish a new mission, and check whether members get a notification (tested by hand, confirmed on 2 January)
- [x] Run `supabase/migrations/0015_account_deletion.sql` in Supabase, and delete a newly registered test account once; no data was left behind
- [x] Update the API on Render to 1.1.1 and match with "Open to all" from the release APK; the online API accepted it
- [ ] Delete a test account from the release APK
- [x] Run `supabase/migrations/0016_learn_spoken_languages.sql` in Supabase
- [x] Choose the same language as both spoken and learning on one account, save, and check the Learn page (tested by hand on 24 December)
- [x] Choose "Fellow learner" on two accounts and try Quick Match on two devices, to check that they are matched as fellow learners (tested by hand on 24 December)

### Priority 4: getting ready to submit

- [x] Upload the appeals, the charts and the location features to GitHub
- [x] Merge the latest branch into `main` (merge new changes once more before submitting)
- [x] Decide how to demonstrate: the API runs on Render, so other people's phones can connect too
- [x] Prepare the deployment settings (`render.yaml`), and count requests per member, so that phones on the same Wi-Fi do not affect each other
- [x] Deploy the API on Render (steps in [backend/README.md](backend/README.md#put-the-api-online))
- [x] Prepare the deployment settings of the admin panel (GitHub Pages); only the admin website can call the API from a browser
- [x] Put the admin panel online on GitHub Pages (steps in [backend/README.md](backend/README.md#put-the-admin-panel-online))
- [x] Release 1.1.1: account deletion, the country by GPS, learning a language you already speak, and a new matching order
- [x] Release 1.2.0: nearby facilities
- [x] Release 1.3.0: pausing matching and course content management
- [x] Release 1.4.0: friend request notifications, a new friends page, and a tidied list of nearby facilities
- [x] Release 1.4.1: a new app icon, less battery use, an APK half the size, and a faster start
- [x] Release 1.5.0: the chat can be closed during a call, and a fix for the partner's missing video
- [x] Release 1.6.0: Google login, email confirmation, a first-time guide, and the mission in view during a call
- [x] Release 1.7.0: everything for a member under the bell, and read notifications can be dismissed
- [x] Release 1.7.1: the interests can be skipped at sign-up and added later, and a shorter README
- [ ] Before the demonstration and the grading, change Render to a paid plan that does not sleep, or open the address a few minutes early
- [x] Build the release APK and test it on an emulator with the online API
- [x] Install and test the release APK on a real phone
- [ ] Write the technical report PDF: introduction of the project and the team, UI/UX design, technical tools, architecture and state management, user manual, GitHub link
- [ ] Confirm the arrangements for the 3 progress checks and the peer evaluation
- [ ] Confirm the deadline with the lecturer
- [x] Build the "nearest facility locator": already finished, no need to wait for the lecturer to confirm
- [ ] Upload the GitHub link, the APK and the report to the required folder
- [ ] Bonus (+5%): publish on Google Play, the App Store or AppGallery

### If there is time

- [ ] A full audit log page with search by admin and date (only the latest entries are shown now)
- [x] Send a notification when a friend request is received or accepted, and improve the friends page (live on 25 December, 1.4.0)
- [x] Tidy up the list of nearby facilities and group it by type, with libraries first (live on 25 December, 1.4.0)
- [x] Change the app icon to the LinguaLink logo (live on 25 December, 1.4.1)
- [x] Optimise the app (live on 25 December, 1.4.1; numbers from an emulator):
  - The mascot rests after waving a few times and does not move while out of sight: CPU use when idle went from 24–30% to 0%
  - The APK went from 104 MB to 49 MB
  - On opening, the app shows the data saved on the phone first and then updates it in the background
  - The launch screen is now dark and no longer flashes white
  - Buttons that were too small have a larger area to tap
- [ ] Call a friend directly
- [ ] Chinese and Malay for notifications that arrive while the app is closed

## Features we decided not to build

| Feature in the design | Reason |
| --- | --- |
| Viewing flagged chats, monitoring calls | Admins should not see members' private chats and calls |
| Adding members directly in the admin panel | Members should sign up and verify their email themselves, and admins should not handle passwords |
| Tutor role | The app has no tutor features |
