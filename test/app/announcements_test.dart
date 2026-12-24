import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/core/storage/offline_store.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/core/widgets/brand.dart';
import 'package:lingual_link/features/announcements/announcements.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:lingual_link/features/notifications/push_notifications.dart';
import 'package:lingual_link/features/profile/data/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'match_test.dart' show TestMatch;
import 'push_test.dart' show FakePushChannel, FakePushRepository;

Map<String, dynamic> note(int n, String title, String sentAt) => {
  'id': 'note-$n',
  'title': title,
  'body': 'Text of $title.',
  'sentAt': sentAt,
};

/// Plays the API's /announcements.
class FakeAnnouncements extends Fake implements AnnouncementRepository {
  List<dynamic> items = [
    note(2, 'New lessons', '2026-12-20T02:00:00Z'),
    note(1, 'Maintenance', '2026-12-10T02:00:00Z'),
  ];
  ApiException? down;

  @override
  Future<List<dynamic>> load() async {
    if (down case final e?) throw e;
    return items;
  }
}

class _Store extends Fake implements OfflineStore {
  final kept = <String, Object?>{};
  @override
  void open(String member) {}
  @override
  Future<Saved?> read(String member, String key) async =>
      kept.containsKey('$member $key')
      ? (data: kept['$member $key'], at: DateTime(2026, 12, 24))
      : null;
  @override
  Future<void> write(String member, String key, Object? data) async =>
      kept['$member $key'] = data;
  @override
  Future<List<PendingChange>> pending(String member) async => [];
}

const _noNetwork = ApiException(ApiErrorKind.network, 'No connection.');

Profile member({
  String id = 'user-1',
  String joined = '2026-12-15T00:00:00Z',
}) => Profile.fromJson({
  ...completedProfile().toJson(),
  'id': id,
  'joinedAt': joined,
});

void main() {
  late FakeAnnouncements api;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = FakeAnnouncements();
  });
  setUpAll(() {
    final font = File('assets/Inter.ttf').readAsBytesSync();
    return (FontLoader(
      'Inter',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  group('Announcements', () {
    Announcements start([OfflineStore? store]) {
      final news = Announcements(api, store: store);
      addTearDown(news.close);
      return news;
    }

    test('only what was sent since joining is new, until it is seen', () async {
      final news = start();
      await news.memberChanged(member());
      expect(
        [for (final a in news.state.items) a.title],
        ['New lessons', 'Maintenance'],
      );
      expect(news.state.unread, 1);
      await news.markSeen();
      expect(news.state.unread, 0);

      // Kept for the next start, and a later one is new again.
      final later = start();
      await later.memberChanged(member());
      expect(later.state.unread, 0);
      api.items = [note(3, 'Holiday', '2026-12-24T02:00:00Z'), ...api.items];
      await later.refresh();
      expect(later.state.unread, 1);

      // Another member on this phone has not seen any of it.
      await later.memberChanged(null);
      expect(later.state.items, isEmpty);
      await later.memberChanged(
        member(id: 'user-2', joined: '2026-12-01T00:00:00Z'),
      );
      expect(later.state.unread, 3);
    });

    test('the last ones stay readable without a connection', () async {
      final store = _Store();
      await start(store).memberChanged(member());
      api.down = _noNetwork;
      final news = start(store);
      await news.memberChanged(member());
      expect(news.state.items, hasLength(2));
      expect((news.state.loaded, news.state.failed), (true, true));
      expect(news.state.unread, 1);

      api
        ..down = null
        ..items = [api.items.last]; // The other one was withdrawn.
      await news.refresh();
      expect(news.state.items.single.title, 'Maintenance');
      expect((news.state.failed, news.state.unread), (false, 0));
      await news.markSeen();
    });

    test('an answer for someone who logged out is ignored', () async {
      final news = start();
      final loading = news.memberChanged(member());
      await news.memberChanged(null);
      await loading;
      expect(news.state, const AnnouncementsState());
    });
  });

  group('in the app', () {
    late FakePushChannel phone;
    final bell = find.byKey(const ValueKey('announcement-bell'));
    Finder badge() => find.descendant(
      of: find.ancestor(of: bell, matching: find.byType(Stack)).first,
      matching: find.byType(CountBadge),
    );

    Future<LanguageCubit> pumpApp(
      WidgetTester t, {
      PushMessage? launch,
      Size size = const Size(390, 844),
      double text = 1,
    }) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      phone = FakePushChannel(launch: launch);
      final language = LanguageCubit(await SharedPreferences.getInstance());
      await t.pumpWidget(
        MultiRepositoryProvider(
          key: UniqueKey(),
          providers: [
            RepositoryProvider<LearnRepository>.value(
              value: FakeLearnRepository(),
            ),
            RepositoryProvider<MatchRepository>.value(value: TestMatch()),
            RepositoryProvider<AnnouncementRepository>.value(value: api),
          ],
          child: LinguaLinkApp(
            auth: FakeAuthRepository(signedInAs: 'user-1'),
            profiles: FakeProfileRepository(profile: member()),
            theme: ThemeCubit(),
            language: language,
            push: PushNotifications(phone, FakePushRepository()),
          ),
        ),
      );
      await settle(t);
      return language;
    }

    testWidgets('the bell counts what is new and opens the page', (t) async {
      await pumpApp(t);
      expect(t.widget<CountBadge>(badge()).count, 1);
      await tapAndSettle(t, bell);
      expect(find.text('Text of New lessons.'), findsOneWidget);
      expect(find.text('20 Dec 2026'), findsOneWidget);
      expect(find.text('Maintenance'), findsOneWidget);
      // Marked for as long as the page is open.
      expect(find.text('New'), findsOneWidget);

      await tapAndSettle(t, find.byType(RoundBackButton));
      expect(badge(), findsNothing);
      await tapAndSettle(t, bell);
      expect(find.text('New'), findsNothing);
    });

    testWidgets('the page stays in English in a Chinese app', (t) async {
      final language = await pumpApp(t);
      await language.select(AppLanguage.zh);
      await settle(t);
      expect(find.byTooltip('公告'), findsOneWidget);
      await tapAndSettle(t, bell);
      expect(find.text('Announcements'), findsOneWidget);
      expect(find.text('20 Dec 2026'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
    });

    testWidgets('one that arrives is shown over the tabs and opens', (t) async {
      await pumpApp(t);
      expect(phone.topics, [
        PushNotifications.missionsTopic,
        PushNotifications.announcementsTopic,
      ]);
      api.items = [note(3, 'Holiday', '2026-12-24T02:00:00Z'), ...api.items];
      phone.incoming.add(
        const PushMessage(
          PushType.announcement,
          title: 'Holiday',
          body: 'Text of Holiday.',
        ),
      );
      await settle(t);
      expect(find.text('Text of Holiday.'), findsOneWidget);
      expect(t.widget<CountBadge>(badge()).count, 2);
      await tapAndSettle(t, find.text('View'));
      expect(find.text('New'), findsNWidgets(2));

      // Opened with the bell instead, the banner does not stay on the page.
      await tapAndSettle(t, find.byType(RoundBackButton));
      phone.incoming.add(
        const PushMessage(PushType.announcement, title: 'Holiday'),
      );
      await settle(t);
      expect(find.byType(SnackBar), findsOneWidget);
      await tapAndSettle(t, bell);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a tapped notification starts the app at the page', (t) async {
      await pumpApp(
        t,
        launch: const PushMessage(PushType.announcement, title: 'New lessons'),
      );
      expect(find.text('Text of New lessons.'), findsOneWidget);
      await tapAndSettle(t, find.byType(RoundBackButton));
      expect(bell, findsOneWidget);
      expect(badge(), findsNothing);
    });

    testWidgets('says when there is nothing, or no connection', (t) async {
      api.items = [];
      await pumpApp(t);
      await tapAndSettle(t, bell);
      expect(find.textContaining('No announcements yet.'), findsOneWidget);

      api.down = _noNetwork;
      await pumpApp(t);
      await tapAndSettle(t, bell);
      expect(find.textContaining('could not be loaded'), findsOneWidget);
      api
        ..down = null
        ..items = [note(1, 'Maintenance', '2026-12-20T02:00:00Z')];
      await tapAndSettle(t, find.text('Try again'));
      expect(find.text('Maintenance'), findsOneWidget);
      expect(find.textContaining('could not be loaded'), findsNothing);
    });

    testWidgets('the banner is readable in both themes', (t) async {
      await pumpApp(t);
      for (final dark in [true, false]) {
        await t
            .element(bell)
            .read<ThemeCubit>()
            .select(dark ? ThemeMode.dark : ThemeMode.light);
        await settle(t);
        final scheme = Theme.of(t.element(bell)).colorScheme;
        final tones = [
          scheme.inverseSurface.computeLuminance(),
          scheme.inversePrimary.computeLuminance(),
        ]..sort();
        expect(
          (tones[1] + .05) / (tones[0] + .05),
          greaterThan(4.5),
          reason: dark ? 'dark' : 'light',
        );
      }
    });

    testWidgets('fits a small phone with large text', (t) async {
      api.items = [
        {
          ...note(1, 'W' * 80, '2026-12-20T02:00:00Z'),
          'body': '${'long' * 60}\n\n${'Many words here. ' * 45}',
        },
      ];
      await pumpApp(t, size: const Size(320, 568), text: 1.6);
      expect(t.takeException(), null);
      await tapAndSettle(t, bell);
      expect(find.text('W' * 80), findsOneWidget);
      expect(t.takeException(), null);
    });
  });
}
