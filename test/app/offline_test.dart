import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/core/storage/offline_store.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/core/validation/validators.dart';
import 'package:lingual_link/features/auth/data/auth_repository.dart';
import 'package:lingual_link/features/auth/session/session_cubit.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/learn/offline_book.dart';
import 'package:lingual_link/features/location/member_location.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:lingual_link/features/profile/data/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'course_test.dart' show key, play;
import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'match_test.dart' show TestMatch;

const _noNetwork = ApiException(ApiErrorKind.network, 'No connection.');

/// The Learn API with a connection that can be cut. Like the real one it
/// counts an attempt once.
class _Api extends FakeLearnRepository {
  ApiException? problem;
  final days = <String?>[];

  /// The next change is saved, but its answer never arrives.
  bool loseAnswer = false;

  /// While set, the API takes requests but does not answer them.
  Completer<void>? hold;

  /// What to answer to a lesson, by its key.
  final refuse = <String, ApiException>{};
  final _seen = <Object?>{};

  void _check() {
    if (problem case final e?) throw e;
  }

  @override
  Future<LibraryData> load() async {
    await hold?.future;
    _check();
    return super.load();
  }

  @override
  Future<LibraryData> missions() async {
    _check();
    return super.missions();
  }

  @override
  Future<LibraryData> course() async {
    _check();
    return super.course();
  }

  @override
  Future<LibraryData> update(LibraryData event, {String? day}) async {
    await hold?.future;
    _check();
    if (refuse[event['lesson']] case final e?) throw e;
    days.add(day);
    final attempt = event['attempt'];
    if (attempt == null || _seen.add(attempt)) await super.update(event);
    (data['attempts'] ??= <dynamic>[]).add(attempt);
    if (loseAnswer) {
      loseAnswer = false;
      throw _noNetwork;
    }
    return data;
  }
}

/// For widget tests, whose clock does not wait for a real database.
class _Memory implements OfflineStore {
  final answers = <(String, String), Saved>{};
  final changes = <(String, PendingChange)>[];
  int _next = 1;
  @override
  void open(String member) {}
  @override
  Future<Saved?> read(String member, String key) async =>
      answers[(member, key)];
  @override
  Future<void> write(String member, String key, Object? data) async =>
      answers[(member, key)] = (data: data, at: DateTime(2026, 12, 24, 14, 5));
  @override
  Future<List<PendingChange>> pending(String member) async => [
    for (final (m, c) in changes)
      if (m == member) c,
  ];
  @override
  Future<PendingChange> add(
    String member,
    Map<String, dynamic> change,
    String day,
  ) async {
    final item = (id: _next++, change: change, day: day);
    changes.add((member, item));
    return item;
  }

  @override
  Future<void> remove(PendingChange change) async =>
      changes.removeWhere((c) => c.$2.id == change.id);
  @override
  Future<void> clear(String member, {bool keepPending = false}) async {
    answers.removeWhere((k, _) => k.$1 == member);
    if (!keepPending) changes.removeWhere((c) => c.$1 == member);
  }
}

void main() {
  const me = 'user-1';
  final today = isoDate(DateTime.now());
  late SqliteOfflineStore store;
  late Directory folder;
  Future<SqliteOfflineStore> openStore() async =>
      (await SqliteOfflineStore.start(
        factory: databaseFactoryFfiNoIsolate,
        path: '${folder.path}/offline.db',
      ))!;

  setUpAll(() {
    sqfliteFfiInit();
    final font = File('assets/Inter.ttf').readAsBytesSync();
    return (FontLoader(
      'Inter',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    folder = await Directory.systemTemp.createTemp('lingualink_test');
    store = await openStore();
    store.open(me);
  });
  tearDown(() async {
    await databaseFactoryFfiNoIsolate.deleteDatabase(
      '${folder.path}/offline.db',
    );
    await folder.delete(recursive: true);
  });

  LibraryData lesson(int n, {int mistakes = 0, String? attempt}) => {
    'type': 'lesson',
    'lesson': 'ja:food:$n',
    'mistakes': mistakes,
    'attempt': attempt ?? 'attempt0$n',
  };

  test('the phone keeps answers and changes apart for each member', () async {
    store.open('b');
    await store.write(me, 'library', {'n': 1});
    await store.write(me, 'library', {'n': 2, 'word': '駅'});
    await store.write('b', 'library', {'n': 3});
    final first = await store.add(me, {'type': 'note'}, '2026-12-23');
    await store.add('b', {'type': 'save'}, '2026-12-24');
    await store.add(me, {'type': 'remove'}, '2026-12-24');

    // The same file, as after a restart of the app.
    store = await openStore();
    expect((await store.read(me, 'library'))!.data, {'n': 2, 'word': '駅'});
    expect(
      [for (final c in await store.pending(me)) (c.change['type'], c.day)],
      [('note', '2026-12-23'), ('remove', '2026-12-24')],
    );
    await store.remove(first);
    await store.clear(me, keepPending: true);
    expect(await store.read(me, 'library'), null);
    expect((await store.pending(me)).single.change['type'], 'remove');
    await store.clear(me);
    expect(await store.pending(me), isEmpty);
    expect((await store.read('b', 'library'))!.data, {'n': 3});
    expect(await store.pending('b'), hasLength(1));
  });

  test('an answer that arrives after logging out is not kept', () async {
    await store.clear(me);
    await store.write(me, 'library', {'n': 1});
    expect(await store.read(me, 'library'), null);
    await expectLater(store.add(me, {}, today), throwsStateError);
  });

  test('a profile is the same after it was kept', () async {
    final profile = Profile(
      id: me,
      email: 'a@b.co',
      nickname: 'Mochi',
      displayName: 'Aina',
      onboardingCompleted: true,
      dateOfBirth: DateTime(2000, 5, 17),
      country: 'Malaysia',
      location: MemberLocation(
        country: 'Malaysia',
        city: 'Ipoh',
        at: const LatLng(4.6, 101.1),
        updatedAt: DateTime.utc(2026, 12, 23, 4),
      ),
      bio: 'Hi',
      avatarUrl: 'https://cdn.test/a.png',
      weeklyGoalMinutes: 60,
      exchangeType: ExchangeType.mutual,
      speaks: completedProfile().speaks,
      learning: completedProfile().learning,
      interests: completedProfile().interests,
      goals: const ['travel'],
      joinedAt: DateTime.utc(2026, 12, 16, 8, 30),
    );
    await store.write(me, OfflineStore.profile, profile.toJson());
    final saved = await store.read(me, OfflineStore.profile);
    expect(Profile.fromJson(saved!.data as Map<String, dynamic>), profile);
  });

  // The numbers of backend/test/course.test.js.
  test('changes made offline count as the API counts them', () {
    PendingChange at(String day, LibraryData change) =>
        (id: 0, change: change, day: day);
    final book = <String, dynamic>{
      'words': [
        {'code': 'ja', 'term': '駅', 'meaning': 'station'},
      ],
      'done': ['ja:food:0'],
      'notes': {'ja:food': 'old'},
    };
    LibraryData hello(int n, int mistakes) => {
      'type': 'lesson',
      'lesson': 'ja:hello:$n',
      'mistakes': mistakes,
      'attempt': 'try$n$mistakes',
    };
    final result = withPending(book, [
      at('2026-12-23', hello(1, 0)),
      at('2026-12-24', hello(2, 2)),
      at('2026-12-24', hello(1, 9)),
      at('2026-12-24', hello(3, 3)),
      at('2026-12-24', hello(4, 0)),
      at('2026-12-24', {
        'type': 'spoken',
        'unit': 'ja:food',
        'words': ['卵', '水'],
      }),
      at('2026-12-24', {
        'type': 'spoken',
        'unit': 'ja:food',
        'words': ['水', 'お茶'],
      }),
      at('2026-12-24', {
        'type': 'save',
        'code': 'ja',
        'term': '駅',
        'meaning': 'train station',
      }),
      at('2026-12-24', {'type': 'note', 'mission': 'ja:food', 'text': ' '}),
      at('2026-12-24', {
        'type': 'objective',
        'mission': 'ja:food',
        'index': 0,
        'done': false,
      }),
    ]);
    expect(result['lessons'], {
      'ja:hello:1': 3,
      'ja:hello:2': 2,
      'ja:hello:3': 1,
      'ja:hello:4': 3,
    });
    expect(result['xp'], {'ja': 65 + 3});
    expect(result['study'], {
      '2026-12-23': {'xp': 15, 'lessons': 1, 'perfect': 1},
      '2026-12-24': {'xp': 53, 'lessons': 4, 'perfect': 1},
    });
    expect(result['days'], {'2026-12-23': 0, '2026-12-24': 0});
    expect(result['words'], [
      {'code': 'ja', 'term': '駅', 'meaning': 'train station'},
    ]);
    expect(result['notes'], isEmpty);
    expect(result['done'], isEmpty);
    expect(book['xp'], null, reason: 'the original is not changed');
  });

  group('LearnCubit', () {
    late _Api api;
    late int answered;
    LearnCubit start() {
      final book = LearnCubit(
        api,
        completedProfile(),
        store: store,
        onOnline: () => answered++,
      );
      addTearDown(book.close);
      return book;
    }

    setUp(() {
      api = _Api();
      answered = 0;
    });

    test('lessons done offline survive a restart and count once', () async {
      final before = start();
      expect(await before.sync(), true);
      expect(await before.finish('ja:food:1', 0, 'attempt01'), true);
      await before.close();

      // Airplane mode, and the app starts again.
      api.problem = _noNetwork;
      var book = start();
      expect(await book.sync(), false);
      expect((book.offline, book.loaded, book.error), (true, true, null));
      expect(book.course!.units, hasLength(2));
      expect(book.missions, isNotEmpty);
      expect(book.xp['ja'], 15);
      expect(await book.finish('ja:food:2', 1, 'attempt02'), true);
      expect(await book.finish('ja:food:3', 0, 'attempt03'), true);
      expect((book.waiting, book.xp['ja']), (2, 40));
      await book.close();

      book = start();
      await book.sync();
      expect((book.waiting, book.xp['ja']), (2, 40));
      expect(answered, 1);

      // Back online: in order, with their day, and the same numbers.
      api.problem = null;
      expect(await book.reconnect(), true);
      expect((book.offline, book.waiting, book.xp['ja']), (false, 0, 40));
      expect(
        [for (final a in api.attempts) a['lesson']],
        ['ja:food:1', 'ja:food:2', 'ja:food:3'],
      );
      expect(api.days, [null, today, today]);
      expect(await store.pending(me), isEmpty);
      expect(answered, 2);
      await book.sync();
      expect(api.data['xp']['ja'], 40);
    });

    test('a lost answer does not count a lesson twice', () async {
      final book = start();
      await book.sync();
      api.loseAnswer = true;
      expect(await book.finish('ja:food:1', 0, 'attempt01'), true);
      expect((book.offline, book.waiting, book.xp['ja']), (true, 1, 15));
      await book.reconnect();
      expect((book.waiting, book.xp['ja']), (0, 15));
      expect(api.data['xp']['ja'], 15);
    });

    test('a change is on the phone before the API has answered', () async {
      var book = start();
      await book.sync();
      final hold = api.hold = Completer<void>();
      final saving = book.finish('ja:food:1', 0, 'attempt01');
      while ((await store.pending(me)).isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(book.busy, true);

      // The app is closed here. The next start shows the lesson.
      api.hold = null;
      api.problem = _noNetwork;
      final next = start();
      await next.sync();
      expect((next.waiting, next.xp['ja']), (1, 15));
      api.problem = null;
      await next.reconnect();
      expect((next.waiting, api.data['xp']['ja']), (0, 15));

      // The first request arrives after all: it counts once.
      hold.complete();
      expect(await saving, true);
      expect(api.data['xp']['ja'], 15);
      expect(await store.pending(me), isEmpty);
    });

    test('a change refused right away is not sent again', () async {
      final book = start();
      await book.sync();
      api.refuse['ja:food:1'] = const ApiException(
        ApiErrorKind.unknown,
        'Locked.',
        status: 409,
      );
      expect(await book.finish('ja:food:1', 0, 'attempt01'), false);
      expect((book.error, book.waiting, book.refused), ('Locked.', 0, null));
      expect(await store.pending(me), isEmpty);
    });

    testWidgets('a slow API does not hold up the saved pages', (tester) async {
      final memory = _Memory();
      LearnCubit open() => LearnCubit(api, completedProfile(), store: memory);
      final first = open();
      await first.sync();
      await first.close();

      final hold = api.hold = Completer<void>();
      final book = open();
      final opened = book.sync();
      await tester.pump(LearnCubit.slow - const Duration(seconds: 1));
      expect((book.loaded, book.busy, book.offline), (true, true, false));
      await tester.pump(const Duration(seconds: 1));
      expect(await opened, false);
      expect((book.busy, book.offline, book.error), (false, true, null));
      expect(await book.finish('ja:food:1', 0, 'attempt01'), true);
      expect(book.waiting, 1);

      // The answer arrives: online again, and the lesson is sent.
      hold.complete();
      await tester.pump();
      await tester.pump(LearnCubit.patience);
      await tester.pump();
      expect((book.offline, book.waiting), (false, 0));
      expect(api.data['xp']['ja'], 15);
      await book.close();
    });

    test('a change the API refuses is dropped, and the rest is sent', () async {
      final book = start();
      await book.sync();
      api.problem = _noNetwork;
      await book.finish('ja:food:1', 0, 'attempt01');
      await book.finish('ja:food:2', 0, 'attempt02');
      api
        ..problem = null
        ..refuse['ja:food:1'] = const ApiException(
          ApiErrorKind.unknown,
          'Locked.',
          status: 409,
        );
      await book.reconnect();
      expect((book.waiting, book.refused), (0, 'Locked.'));
      expect(book.lessons.keys, ['ja:food:2']);
      book.dismissRefused();
      expect(book.refused, null);
    });

    test('a session or server problem keeps the changes', () async {
      final book = start();
      await book.sync();
      api.problem = _noNetwork;
      await book.finish('ja:food:1', 0, 'attempt01');
      api.problem = const ApiException(
        ApiErrorKind.unauthorized,
        'Expired.',
        status: 401,
      );
      await book.reconnect();
      expect((book.waiting, book.error), (1, 'Expired.'));

      // One change fails on the server, but the pages still load.
      api
        ..problem = null
        ..refuse['ja:food:1'] = const ApiException(
          ApiErrorKind.server,
          'Broken',
          status: 500,
        );
      expect(await book.sync(), true);
      expect((book.offline, book.waiting, book.xp['ja']), (false, 1, 15));
      // What follows waits behind it, except a check-in made now.
      expect(await book.finish('ja:food:2', 0, 'attempt02'), true);
      expect(book.waiting, 2);
      api.refuse.clear();
      await book.sync();
      expect((book.waiting, api.data['xp']['ja']), (0, 30));
    });

    test('checking in needs a connection', () async {
      final book = start();
      await book.sync();
      api.problem = _noNetwork;
      await book.sync();
      expect(await book.checkIn(), false);
      expect(book.error, 'Checking in needs an internet connection.');
      expect(book.waiting, 0);
      expect(book.days, isEmpty);
    });

    test('without anything saved the problem is shown as before', () async {
      api.problem = _noNetwork;
      final book = start();
      expect(await book.sync(), false);
      expect(
        (book.offline, book.loaded, book.error),
        (false, false, 'No connection.'),
      );
    });
  });

  group('SessionCubit', () {
    late FakeAuthRepository auth;
    late FakeProfileRepository profiles;
    SessionCubit start() {
      final session = SessionCubit(auth, profiles, store: store);
      addTearDown(session.close);
      return session..start();
    }

    Future<void> until(SessionCubit s, SessionStatus status) async {
      if (s.state.status != status) {
        await s.stream.firstWhere((x) => x.status == status);
      }
    }

    setUp(() {
      auth = FakeAuthRepository(signedInAs: me);
      profiles = FakeProfileRepository(profile: completedProfile());
    });

    test('opens the saved profile offline and replaces it later', () async {
      await until(start(), SessionStatus.ready);
      await store.pending(me); // The profile has been written.
      profiles.fetchError = _noNetwork;
      final session = start();
      await until(session, SessionStatus.ready);
      expect(session.state.profile, completedProfile());

      await session.refreshSaved();
      expect(session.state.status, SessionStatus.ready);
      profiles
        ..fetchError = null
        ..profile = completedProfile(status: 'suspended');
      await session.refreshSaved();
      expect(session.state.status, SessionStatus.suspended);
      await store.pending(me);

      // Suspended members do not get in by going offline.
      profiles.fetchError = _noNetwork;
      final again = start();
      await until(again, SessionStatus.serverUnavailable);
    });

    test('does not wait for the API when the phone has a profile', () async {
      await until(start(), SessionStatus.ready);
      await store.pending(me); // The profile has been written.

      final slow = _SlowProfiles();
      final session = SessionCubit(auth, slow, store: store)..start();
      addTearDown(session.close);
      await until(session, SessionStatus.ready);
      expect(session.state.profile, completedProfile());
      expect(slow.answers, hasLength(1));

      // The answer replaces it without going through the loading page.
      final seen = <SessionStatus>[];
      session.stream.listen((s) => seen.add(s.status));
      slow.answers.single.complete(completedProfile(status: 'suspended'));
      await until(session, SessionStatus.suspended);
      expect(seen, [SessionStatus.suspended]);

      // An admin ended it, and a notification says so.
      final refreshed = session.refresh();
      slow.answers.last.complete(completedProfile());
      await refreshed;
      await pumpEventQueue();
      expect(seen, [SessionStatus.suspended, SessionStatus.ready]);
    });

    test('an older answer does not undo a change made meanwhile', () async {
      await until(start(), SessionStatus.ready);
      await store.pending(me);

      final slow = _SlowProfiles();
      final session = SessionCubit(auth, slow, store: store)..start();
      addTearDown(session.close);
      await until(session, SessionStatus.ready);
      final changed = completedProfile().withLocation(
        const MemberLocation(country: 'Malaysia', at: LatLng(2.3, 111.8)),
      );
      session.profileUpdated(changed);
      slow.answers.single.complete(completedProfile());
      await pumpEventQueue();
      expect(session.state.profile, changed);
    });

    test('a session that has ended closes the saved profile', () async {
      await until(start(), SessionStatus.ready);
      await store.pending(me);
      profiles.fetchError = const ApiException(
        ApiErrorKind.unauthorized,
        'Expired.',
      );
      final session = start();
      await until(session, SessionStatus.signedOut);
      expect(auth.signOuts, 1);
    });

    test('logging out empties the phone; an expired session keeps what is not sent', () async {
      var session = start();
      await until(session, SessionStatus.ready);
      await store.add(me, lesson(1), today);
      profiles.fetchError = const ApiException(
        ApiErrorKind.unauthorized,
        'Expired.',
      );
      await session.loadProfile();
      await until(session, SessionStatus.signedOut);
      expect(await store.pending(me), hasLength(1));
      expect(await store.read(me, OfflineStore.profile), null);

      auth = FakeAuthRepository(signedInAs: me);
      profiles.fetchError = null;
      session = start();
      await until(session, SessionStatus.ready);
      await session.signOut();
      expect(await store.pending(me), isEmpty);
      expect(await store.read(me, OfflineStore.profile), null);
    });

    test('deleting the account empties the phone', () async {
      auth.accounts['aina@example.com'] = 'lingua2026';
      final session = start();
      await until(session, SessionStatus.ready);
      await store.add(me, lesson(1), today);

      await expectLater(
        session.deleteAccount('wrong'),
        throwsA(isA<AuthFailure>()),
      );
      profiles.deleteError = _noNetwork;
      await expectLater(
        session.deleteAccount('lingua2026'),
        throwsA(_noNetwork),
      );
      expect(session.state.status, SessionStatus.ready);
      expect(await store.pending(me), hasLength(1));

      profiles.deleteError = null;
      await session.deleteAccount('lingua2026');
      await until(session, SessionStatus.signedOut);
      expect(profiles.deletions, 1);
      expect(await store.pending(me), isEmpty);
      expect(await store.read(me, OfflineStore.profile), null);
    });

    test(
      'an account that is gone counts as deleted when the answer was lost',
      () async {
        final session = start();
        await until(session, SessionStatus.ready);
        // The password of a deleted account is always wrong.
        profiles.fetchError = const ApiException(
          ApiErrorKind.unauthorized,
          'This account no longer exists.',
          code: 'account_deleted',
        );
        await session.deleteAccount('lingua2026');
        await until(session, SessionStatus.signedOut);
        expect(auth.signOuts, 1);
      },
    );
  });

  testWidgets('a whole lesson in airplane mode, uploaded when back online', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = _Api(),
        phone = _Memory(),
        auth = FakeAuthRepository(signedInAs: me);
    final profiles = FakeProfileRepository(profile: completedProfile());
    Future<void> startApp() async {
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<OfflineStore>.value(value: phone),
            RepositoryProvider<LearnRepository>.value(value: api),
            RepositoryProvider<MatchRepository>.value(value: TestMatch()),
          ],
          child: LinguaLinkApp(
            auth: auth,
            profiles: profiles,
            theme: ThemeCubit(),
            language: LanguageCubit(),
          ),
        ),
      );
      await settle(t);
    }

    await startApp();
    expect(key('offline-banner'), findsNothing);
    api.problem = profiles.fetchError = _noNetwork;
    await startApp();
    expect(
      find.textContaining('Showing what was saved on 24 Dec, 2:05'),
      findsOneWidget,
    );
    await tapAndSettle(t, key('tab-Learn'));
    await tapAndSettle(t, key('lesson-food-1'));
    await tapAndSettle(t, find.text('Start · +10 XP'));
    await play(t);
    await settle(t);
    expect(find.text('+15 XP'), findsOneWidget);
    expect(find.textContaining('Saved on this phone.'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));
    expect(find.textContaining('Waiting to upload: 1'), findsOneWidget);

    // Logging out would lose the lesson, and says so.
    await tapAndSettle(t, key('tab-Profile'));
    await tapAndSettle(t, find.text('Account settings'));
    await tapAndSettle(t, find.text('Log out'));
    expect(find.textContaining('Not uploaded yet: 1.'), findsOneWidget);
    await tapAndSettle(t, find.text('Cancel'));
    expect(phone.changes, hasLength(1));

    // Nobody presses anything: the app finds the connection by itself.
    api.problem = profiles.fetchError = null;
    await t.pump(LearnCubit.patience);
    await settle(t);
    expect(api.attempts, hasLength(1));
    expect(phone.changes, isEmpty);
    await tapAndSettle(t, find.byTooltip('Back'));
    expect(key('offline-banner'), findsNothing);

    await tapAndSettle(t, find.text('Account settings'));
    await tapAndSettle(t, find.text('Log out'));
    await tapAndSettle(t, find.text('Log out').last);
    expect(phone.answers, isEmpty);
  });
}

/// Answers when the test says so, like a server that is waking up.
class _SlowProfiles extends FakeProfileRepository {
  final answers = <Completer<Profile>>[];

  @override
  Future<Profile> fetchMe() {
    answers.add(Completer());
    return answers.last.future;
  }
}
