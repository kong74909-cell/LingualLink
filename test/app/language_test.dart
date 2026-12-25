import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart' show TileProvider;
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/language/ms.dart';
import 'package:lingual_link/core/language/zh.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/core/validation/validators.dart';
import 'package:lingual_link/core/widgets/widgets.dart';
import 'package:lingual_link/features/chat/friend_chat.dart';
import 'package:lingual_link/features/chat/friend_chat_page.dart';
import 'package:lingual_link/features/learn/course.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/learn/speech.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:lingual_link/features/onboarding/bloc/onboarding_draft.dart';
import 'package:lingual_link/features/onboarding/data/countries.dart';
import 'package:lingual_link/features/places/places.dart';
import 'package:lingual_link/features/location/locator.dart';
import 'package:lingual_link/features/profile/data/models.dart';
import 'package:lingual_link/features/profile/view/profile_editor.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'course_test.dart' show key, play, realCourse;
import 'chat_fakes.dart';
import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'location_fakes.dart';
import 'match_test.dart' show TestMatch, offer;
import 'places_fakes.dart';

Future<void> pumpApp(
  WidgetTester t, {
  String? member = 'user-1',
  FakeAuthRepository? auth,
  TestMatch? match,
  Speech? speech,
  FakeChats? chats,
  FriendsSafety? friends,
  FakeLocator? phone,
  Size size = const Size(390, 844),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(
    MultiRepositoryProvider(
      // A new key is a fresh start of the app.
      key: UniqueKey(),
      providers: [
        RepositoryProvider<LearnRepository>.value(value: FakeLearnRepository()),
        RepositoryProvider<MatchRepository>.value(value: match ?? TestMatch()),
        RepositoryProvider<Speech>.value(value: speech ?? FakeSpeech()),
        RepositoryProvider<Locator>.value(value: phone ?? FakeLocator()),
        RepositoryProvider<TileProvider>.value(value: NoTiles()),
        RepositoryProvider<PlacesRepository>.value(value: FakePlaces()),
        RepositoryProvider<FriendChatRepository>.value(
          value: chats ?? FakeChats(),
        ),
        RepositoryProvider<SafetyRepository>.value(
          value:
              friends ??
              FriendsSafety(
                blocked: [
                  BlockedPerson(
                    id: 'b',
                    displayName: 'Lee',
                    blockedAt: DateTime(2026, 12, 3),
                  ),
                ],
              ),
        ),
      ],
      child: LinguaLinkApp(
        auth: auth ?? FakeAuthRepository(signedInAs: member),
        profiles: FakeProfileRepository(profile: completedProfile()),
        theme: ThemeCubit(),
        language: LanguageCubit(prefs),
      ),
    ),
  );
  await settle(t);
}

Future<void> openSettings(WidgetTester t) async {
  await tapAndSettle(t, key('tab-Profile'));
  await tapAndSettle(t, find.text(tr('Account settings')));
}

Future<void> choose(WidgetTester t, AppLanguage language) async {
  await openSettings(t);
  await tapAndSettle(t, key('language-${language.name}'));
}

/// Texts on screen that have a translation but are shown in English.
Set<String> leftInEnglish(WidgetTester t, Map<String, String> texts) => {
  for (final text in t.widgetList<RichText>(find.byType(RichText)))
    if (text.text.toPlainText() case final shown
        when (texts[shown] ?? shown) != shown)
      shown,
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // The real font: the test one is far wider than any phone's.
  setUpAll(() {
    final font = File('assets/Inter.ttf').readAsBytesSync();
    return (FontLoader(
      'Inter',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  group('translations', () {
    final values = RegExp(r'\{\w+\}');
    Set<String> valuesIn(String text) => {
      for (final m in values.allMatches(text)) m[0]!,
    };

    test('both languages have the same texts, with the same values', () {
      expect(ms.keys.toSet(), zh.keys.toSet());
      for (final MapEntry(key: english, :value) in zh.entries.followedBy(
        ms.entries,
      )) {
        expect(value.trim(), isNotEmpty, reason: english);
        // A space at the end is easily lost in translation.
        expect((english.trim(), value.trim()), (english, value));
        expect(valuesIn(value), valuesIn(english), reason: english);
      }
    });

    test('every text in the code is translated', () {
      const string = r"""(?:'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*")""";
      final call = RegExp('(?<![\\w.])tr\\(\\s*($string(?:\\s*$string)*)');
      final choice = RegExp(
        '(?<![\\w.])tr\\(\\s*[^\'"();]+\\?\\s*($string)\\s*:\\s*($string)',
      );
      String read(String source) => [
        for (final m in RegExp(string).allMatches(source))
          m[0]!
              .substring(1, m[0]!.length - 1)
              .replaceAll(r'\n', '\n')
              .replaceAll(r"\'", "'"),
      ].join();
      final found = <String>{};
      for (final folder in ['lib/app', 'lib/core', 'lib/features']) {
        for (final file
            in Directory(folder)
                .listSync(recursive: true)
                .whereType<File>()
                .where((f) => f.path.endsWith('.dart'))) {
          final code = file.readAsStringSync().replaceAll(
            RegExp(r'^\s*//.*$', multiLine: true),
            '',
          );
          for (final m in call.allMatches(code)) {
            found.add(read(m[1]!));
          }
          for (final m in choice.allMatches(code)) {
            found.addAll([read(m[1]!), read(m[2]!)]);
          }
        }
      }
      expect(found.length, greaterThan(350));
      expect(found.where((text) => !zh.containsKey(text)), isEmpty);
    });

    test('every name that is translated where it is shown has an entry', () {
      final seed = File('supabase/seed.sql').readAsStringSync();
      final names = {
        // ('en', 'English', ...), ('beginner', 'Beginner', ...)
        for (final m in RegExp(r"\('[\w-]+', '([^']+)'").allMatches(seed))
          m[1]!,
        for (final unit in realCourse().units) unit.title,
        for (final quest in Quest.today(null)) quest.title,
        for (final (_, label) in reportReasons) label,
        for (final type in ExchangeType.values) ...[
          type.label,
          type.description,
        ],
        for (final step in OnboardingStep.values) ...[
          step.title,
          step.subtitle,
        ],
        for (final section in ProfileSection.values) section.title,
        ...lessonNames,
        ...communityGuidelines,
        ...countries,
        'Any',
      };
      expect(names.length, greaterThan(280));
      expect(names.where((name) => !zh.containsKey(name)), isEmpty);
    });

    test('dates and values go where the language wants them', () async {
      final language = LanguageCubit()..memberChanged('m');
      final day = DateTime(2000, 5, 17);
      expect(displayDate(day), '17 May 2000');
      await language.select(AppLanguage.zh);
      expect(displayDate(day), '2000年5月17日');
      expect(displayDay(day), '5月17日');
      expect(displayMonth(day), '2000年5月');
      // A nickname that looks like a value is left alone.
      expect(
        tr('Report {name}', {'name': '{name} {n}', 'n': 1}),
        '举报 {name} {n}',
      );
      await language.select(AppLanguage.ms);
      expect(displayDate(day), '17 Mei 2000');
      expect(tr('Ordering Food at a Restaurant'), contains('Ordering Food'));
      expect(Validators.email(''), 'Masukkan e-mel anda.');
      expect(
        const ApiException(
          ApiErrorKind.invalidInput,
          'Enter a nickname.',
          fieldErrors: {'country': 'Choose your country.'},
        ).fieldErrors,
        {'country': 'Pilih negara anda.'},
      );
      await language.close();
      // A new start without a member is in English again.
      LanguageCubit();
      expect(displayDate(day), '17 May 2000');
    });
  });

  testWidgets('the app is in English until a member chooses in Settings', (
    t,
  ) async {
    await pumpApp(t);
    expect(find.text('Home'), findsOneWidget);
    await openSettings(t);
    expect(find.text('App language'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);

    // Everything on screen changes at once, the page underneath too.
    await tapAndSettle(t, key('language-zh'));
    expect(find.text('应用语言'), findsOneWidget);
    expect(find.text('账号设置'), findsOneWidget);
    expect(find.text('App language'), findsNothing);
    await tapAndSettle(t, find.byTooltip('返回'));
    expect(find.text('首页'), findsOneWidget);
    expect(find.bySemanticsLabel('英文\n母语'), findsOneWidget);
    expect(find.bySemanticsLabel('日文\n初级'), findsOneWidget);

    await choose(t, AppLanguage.ms);
    expect(find.text('Bahasa aplikasi'), findsOneWidget);
    await tapAndSettle(t, key('language-en'));
    expect(find.text('App language'), findsOneWidget);
  });

  testWidgets('the choice is kept for the member, not for the login pages', (
    t,
  ) async {
    await pumpApp(t);
    await choose(t, AppLanguage.zh);

    // The app was closed and opened again.
    final auth = FakeAuthRepository(signedInAs: 'user-1');
    await pumpApp(t, auth: auth);
    expect(find.text('今天想聊聊吗？'), findsOneWidget);

    await openSettings(t);
    await tapAndSettle(t, find.text('退出登录'));
    expect(find.text('退出登录？'), findsOneWidget);
    await tapAndSettle(t, find.text('退出登录').last);
    expect(auth.signOuts, 1);
    expect(find.text('I already have an account'), findsOneWidget);

    // Someone else on the same phone starts in English.
    await pumpApp(t, member: 'user-2');
    expect(find.text('Ready to talk today?'), findsOneWidget);
    // The first member finds their language again after logging in.
    auth.accounts['a@b.co'] = 'secret123';
    await pumpApp(t, auth: auth);
    expect(find.text('I already have an account'), findsOneWidget);
    await auth.signIn(email: 'a@b.co', password: 'secret123');
    await settle(t);
    expect(find.text('今天想聊聊吗？'), findsOneWidget);
  });

  testWidgets('changing the language keeps open pages as they were', (t) async {
    await pumpApp(t);
    await tapAndSettle(t, key('tab-Learn'));
    await tapAndSettle(t, find.text('Vocabulary'));
    await t.enterText(find.byType(TextField), 'tea');
    await settle(t);
    await choose(t, AppLanguage.zh);
    await tapAndSettle(t, find.byTooltip('返回'));
    await tapAndSettle(t, key('tab-Learn'));
    // Still on Vocabulary, still searching for the same word.
    expect(find.text('搜索课程单词'), findsOneWidget);
    expect(find.text('tea'), findsWidgets);
  });

  testWidgets('a call works the same in Chinese', (t) async {
    final match = TestMatch();
    final friends = FriendsSafety();
    friends.api.afterCall = {'id': 'f1', 'state': 'friends'};
    await pumpApp(t, match: match, friends: friends);
    await choose(t, AppLanguage.zh);
    await tapAndSettle(t, find.byTooltip('返回'));
    await tapAndSettle(t, key('tab-Home'));
    await tapAndSettle(t, find.text('快速配对'));
    final found = {
      ...offer,
      'partner': {
        ...offer['partner'] as Map<String, dynamic>,
        // From Japan, now in Malaysia.
        'location': kualaLumpur.toJson(),
      },
    };
    match.joined.complete(found);
    await settle(t);
    expect(find.text('互相交流 · 英文 ↔ 日文'), findsOneWidget);
    expect(find.text('接受即可配对 · 剩 24 秒'), findsOneWidget);
    expect(find.text('🇲🇾 Kuala Lumpur, 马来西亚'), findsOneWidget);
    expect(find.text('来自🇯🇵 日本'), findsOneWidget);
    expect(leftInEnglish(t, zh), isEmpty);
    await tapAndSettle(t, find.text('接受'));
    match.confirmed.complete({
      ...found,
      'state': 'confirmed',
      'remainingMs': null,
      'sessionId': 'session',
      'lesson': 'directions',
    });
    await settle(t);
    expect(find.text('加入视频'), findsOneWidget);
    expect(find.text('现在：英文'), findsOneWidget);
    expect(leftInEnglish(t, zh), isEmpty);
    // The call still finds the language being learned by its English name.
    await tapAndSettle(t, find.text('查看任务'));
    expect(find.text('Asking for Directions'), findsOneWidget);
    expect(find.text('日文'), findsOneWidget);
    expect(leftInEnglish(t, zh), isEmpty);
    await tapAndSettle(t, find.text('返回通话'));
    await tapAndSettle(t, find.byTooltip('挂断'));
    expect(find.text('你和 Nao 一起练习了 · 🇲🇾 Kuala Lumpur, 马来西亚'), findsOneWidget);
    expect(leftInEnglish(t, zh), isEmpty);
    // The chat opens over the summary, and closes back to it.
    expect(find.text('你和 Nao 现在是好友了。'), findsOneWidget);
    await tapAndSettle(t, find.text('聊天'));
    expect(find.byType(FriendChatPage), findsOneWidget);
    await tapAndSettle(t, find.byTooltip('返回').last);
    expect(find.byType(FriendChatPage), findsNothing);
    await tapAndSettle(t, find.text('举报'));
    expect(find.text('举报 Nao'), findsOneWidget);
    expect(leftInEnglish(t, zh), isEmpty);
  });

  // A small phone with large text shows what does not fit; a very tall one has
  // whole pages on screen, so no text is missed.
  for (final (language, texts, size, scale) in [
    (AppLanguage.zh, zh, const Size(320, 568), 1.3),
    (AppLanguage.ms, ms, const Size(320, 568), 1.3),
    (AppLanguage.zh, zh, const Size(390, 4000), 1.0),
    (AppLanguage.ms, ms, const Size(390, 4000), 1.0),
  ]) {
    testWidgets('every page is in ${language.label} at $size', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final speech = FakeSpeech();
      final chats = FakeChats()..count = 3;
      final friends = FriendsSafety();
      final phone = FakeLocator();
      final now = DateTime.now();
      const asked = '2020-12-03T10:00:00Z';
      friends.api.rows.addAll([
        {'id': 'r', 'state': 'received', 'nickname': 'Mei', 'at': asked},
        {'id': 's', 'state': 'sent', 'nickname': 'Ana', 'at': asked},
        {...friendRow('n', 'Lina Haddad', 'Lin'), 'at': asked, 'new': true},
        friendRow('f1', 'Naomi Sato', 'Nao'),
        friendRow('f2', 'Kenji Ito', 'Ken', unread: 3, at: now),
        friendRow('f3', 'Sol Kim', 'Sol', text: 'Hi', mine: true, at: now),
      ]);
      await pumpApp(
        t,
        size: size,
        speech: speech,
        chats: chats,
        friends: friends,
        phone: phone,
      );
      await choose(t, language);
      final left = <String, Set<String>>{};
      void check(String page, {Set<String> own = const {}}) {
        final english = leftInEnglish(t, texts).difference(own);
        if (english.isNotEmpty) left[page] = english;
      }

      Future<void> back() =>
          tapAndSettle(t, find.byTooltip(texts['Back']!).last);
      // Each language is listed in its own name.
      check('Settings', own: {'English'});
      await tapAndSettle(t, find.text(texts['Change password']!));
      await tapAndSettle(t, find.text(texts['Save password']!));
      expect(find.text(texts['Enter your password.']!), findsOneWidget);
      check('Change password');
      await back();
      await tapAndSettle(t, find.text(texts['Delete account']!));
      check('Delete account');
      await t.enterText(
        find.descendant(
          of: key('delete-account-password'),
          matching: find.byType(TextField),
        ),
        'wrong',
      );
      await tapAndSettle(t, key('delete-account-button'));
      check('Delete account, asking again');
      await tapAndSettle(t, key('delete-account-confirm'));
      expect(
        find.text(texts['Email or password is incorrect.']!),
        findsOneWidget,
      );
      check('Delete account, wrong password');
      await back();
      await tapAndSettle(t, find.text(texts['Community guidelines']!));
      check('Community guidelines', own: {'English'});
      await t.binding.handlePopRoute();
      await settle(t);
      await back();
      check('Profile');
      for (final problem in LocationProblem.values) {
        phone.problem = problem;
        await tapAndSettle(t, find.text(texts['Show my city']!));
        check('Your location, $problem');
      }
      phone.problem = null;
      await tapAndSettle(t, find.text(texts['Show my city']!));
      expect(find.textContaining('Kuala Lumpur'), findsOneWidget);
      check('Your location');
      await tapAndSettle(t, find.text(texts['Stop showing my city']!));
      await tapAndSettle(t, find.text(texts['Friends & requests']!));
      check('Friends');
      await tapAndSettle(t, find.byTooltip(texts['More']!).first);
      check('Friend menu');
      await tapAndSettle(t, find.text(texts['Remove friend']!));
      check('Remove friend');
      await tapAndSettle(t, find.text(texts['Cancel']!).last);
      await tapAndSettle(t, key('friend-f1'));
      check('Empty chat');
      chats
        ..add('Hi', at: now.subtract(const Duration(days: 1)))
        ..add(null)
        ..down = chatOffline;
      await t.enterText(find.byType(TextField), 'Hello');
      await tapAndSettle(t, find.byTooltip(texts['Send']!));
      chats.drop(chatOffline);
      await settle(t);
      check('Chat');
      for (final action in ['Report', 'Block']) {
        await tapAndSettle(t, find.byTooltip(texts['More']!));
        await tapAndSettle(t, find.text(texts[action]!));
        check('$action a friend');
        await t.binding.handlePopRoute();
        await settle(t);
      }
      chats.drop(chatGone);
      await t.pump(const Duration(seconds: 16));
      await settle(t);
      check('Chat that is over');
      expect(find.byType(TextField), findsNothing);
      chats.down = null;
      await back();
      await back();

      await tapAndSettle(t, find.text(texts['Edit profile']!));
      check('Edit profile');
      await tapAndSettle(t, key('about-birth'));
      check('Date of birth');
      await tapAndSettle(t, find.text(texts['Cancel']!).last);
      phone.problem = LocationProblem.off;
      await tapAndSettle(t, key('about-country'));
      check('Country not found');
      await tapAndSettle(t, key('country-list'));
      await t.enterText(find.byType(TextField).last, 'japan');
      await settle(t);
      check('List of countries');
      await tapAndSettle(t, find.text(texts['Japan']!));
      expect(find.text(texts['Japan']!), findsOneWidget);
      await tapAndSettle(t, find.byType(CloseButton));

      await tapAndSettle(t, key('edit-languages'));
      check('Language preferences');
      await tapAndSettle(t, find.byType(CloseButton));
      await tapAndSettle(t, key('edit-interests'));
      check('Your interests');
      await tapAndSettle(t, find.byType(CloseButton));
      await tapAndSettle(t, find.text(texts['Privacy & safety']!));
      check('Privacy & safety');
      await back();

      for (final tab in ['Home', 'Progress', 'Match']) {
        await tapAndSettle(t, key('tab-$tab'));
        check(tab);
        if (tab == 'Progress') {
          await tapAndSettle(t, find.text('XP'));
          check('Progress, XP');
        }
      }
      await tapAndSettle(t, key('tab-Home'));
      // As if it had not been allowed for the city.
      phone.granted = false;
      await t.scrollUntilVisible(
        key('home-places'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tapAndSettle(t, key('home-places'));
      check('Nearby facilities, before asking');
      phone.problem = LocationProblem.refused;
      await tapAndSettle(t, find.text(texts['Use my location']!));
      check('Nearby facilities, refused');
      phone.problem = null;
      await tapAndSettle(t, find.text(texts['Use my location']!));
      check('Nearby facilities');
      // The café is the nearest, but stands under the better kinds.
      await t.scrollUntilVisible(
        find.text(texts['Nearest']!),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      check('Nearby facilities, the cafés');
      await tapAndSettle(t, find.byTooltip(texts['Choose a town']!));
      check('Choose a town');
      await tapAndSettle(t, key('town-${towns.first.name}'));
      check('Nearby facilities, far away');
      await tapAndSettle(t, find.byTooltip(texts['Use my location']!));
      await tapAndSettle(t, key('pin-n1'));
      check('Nearby facilities, one place');
      await t.binding.handlePopRoute();
      await settle(t);
      await back();
      await tapAndSettle(t, key('tab-Match'));
      await tapAndSettle(t, find.text(texts['Preference Match']!));
      check('Matching preferences');
      await back();

      await tapAndSettle(t, key('tab-Learn'));
      // Meanings are offered in each language's own name too.
      check('Learn', own: {'English'});
      await tapAndSettle(t, key('level-advanced'));
      check('Learn, locked level', own: {'English'});
      await tapAndSettle(t, key('level-beginner'));
      await tapAndSettle(t, key('lesson-food-1'));
      check('Lesson sheet', own: {'English'});
      await tapAndSettle(t, find.text('${texts['Start']} · +10 XP'));
      check('Lesson');
      await play(t, mistakes: 1);
      check('Lesson result');
      await tapAndSettle(t, find.text(texts['Continue']!));
      await tapAndSettle(t, find.text(texts['Vocabulary']!));
      check('Vocabulary', own: {'English'});
      speech.hasVoice = false;
      await tapAndSettle(t, key('speak-food'));
      check('Pronunciation');
      for (final heard in [
        ...SpeechProblem.values,
        <String>[],
        ['another word'],
        ['water'],
        ['mizu', '水'],
      ]) {
        speech.hears.add(heard);
        await tapAndSettle(t, key('microphone'));
        check('Pronunciation, $heard');
        if (key('microphone').evaluate().isEmpty) break;
      }
      await tapAndSettle(t, find.text(texts['Continue']!));
      await tapAndSettle(t, find.byTooltip(texts['Leave practice']!));
      check('Pronunciation result');
      await tapAndSettle(t, find.text(texts['Continue']!));
      await tapAndSettle(t, find.text(texts['Food']!));
      check('Course words', own: {'English'});
      await tapAndSettle(t, find.textContaining('(0)'));
      check('My words', own: {'English'});
      await tapAndSettle(t, find.byTooltip(texts['Add word']!));
      check('Add word', own: {'English'});
      expect(left, isEmpty);
    });
  }
}
