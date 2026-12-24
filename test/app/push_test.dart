import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/notifications/push_notifications.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'safety_fakes.dart';

/// Plays Firebase Cloud Messaging on the phone.
class FakePushChannel implements PushChannel {
  FakePushChannel({this.allowed = true, this.launch});

  bool allowed;
  final PushMessage? launch;
  String? token = 'token-1';
  final topics = <String>[];
  int permissionRequests = 0;
  int deleted = 0;
  final refreshes = StreamController<String>.broadcast();
  final incoming = StreamController<PushMessage>.broadcast();
  final taps = StreamController<PushMessage>.broadcast();

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return allowed;
  }

  @override
  Future<String?> getToken() async => token;

  @override
  Stream<String> get tokenRefreshes => refreshes.stream;

  @override
  Future<void> deleteToken() async {
    deleted++;
    topics.clear();
  }

  @override
  Future<void> subscribe(String topic) async => topics.add(topic);

  @override
  Stream<PushMessage> get received => incoming.stream;

  @override
  Stream<PushMessage> get opened => taps.stream;

  @override
  Future<PushMessage?> launchMessage() async => launch;
}

/// Plays the API's /users/me/push-token.
class FakePushRepository implements PushRepository {
  final phones = <String>[];
  final log = <String>[];

  @override
  Future<void> register(String token) async {
    log.add('register $token');
    if (!phones.contains(token)) phones.add(token);
  }

  @override
  Future<void> unregister(String token) async {
    log.add('unregister $token');
    phones.remove(token);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('PushNotifications', () {
    test(
      'a signed-in phone is registered and hears about missions and news',
      () async {
        final channel = FakePushChannel();
        final api = FakePushRepository();
        final push = PushNotifications(channel, api);

        await push.signedIn();
        expect(api.phones, ['token-1']);
        expect(channel.topics, [
          PushNotifications.missionsTopic,
          PushNotifications.announcementsTopic,
        ]);
        expect(push.state.on, isTrue);

        // Firebase replaces the token now and then; the API gets the new one.
        channel.refreshes.add('token-2');
        await pumpEventQueue();
        expect(api.phones, ['token-1', 'token-2']);

        await push.unregister();
        expect(api.log.last, 'unregister token-2');
        expect(channel.deleted, 1);
        expect(channel.topics, isEmpty);
      },
    );

    test(
      'a refused permission registers nothing and shows as blocked',
      () async {
        final channel = FakePushChannel(allowed: false);
        final api = FakePushRepository();
        final push = PushNotifications(channel, api);

        await push.signedIn();
        expect(api.phones, isEmpty);
        expect(push.state.blocked, isTrue);
        expect(push.state.on, isFalse);

        channel.allowed = true; // Allowed later in Android settings.
        await push.setEnabled(true);
        expect(api.phones, ['token-1']);
        expect(push.state.on, isTrue);
      },
    );

    test(
      'turning notifications off is remembered and removes the phone',
      () async {
        final channel = FakePushChannel();
        final api = FakePushRepository();
        final push = PushNotifications(channel, api);
        await push.signedIn();

        await push.setEnabled(false);
        expect(api.phones, isEmpty);
        expect(channel.deleted, 1);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(PushNotifications.enabledKey), isFalse);

        // The next start keeps it off and does not ask again.
        final next = await PushNotifications.load(channel, api);
        channel.permissionRequests = 0;
        await next.signedIn();
        expect(next.state.on, isFalse);
        expect(channel.permissionRequests, 0);
        expect(api.phones, isEmpty);
      },
    );

    test('an API that cannot be reached does not stop signing out', () async {
      final push = PushNotifications(FakePushChannel(), _UnreachableApi());
      await push.signedIn();
      await push.unregister();
      expect(push.state.busy, isFalse);
    });
  });

  group('in the app', () {
    Future<(FakePushChannel, FakePushRepository, FakeAuthRepository)> pumpApp(
      WidgetTester t, {
      PushMessage? launch,
      FakeProfileRepository? profiles,
    }) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      final channel = FakePushChannel(launch: launch);
      final api = FakePushRepository();
      final auth = FakeAuthRepository(signedInAs: 'user-1');
      await t.pumpWidget(
        RepositoryProvider<SafetyRepository>.value(
          value: FakeSafetyRepository()
            ..suspended = const Suspension(reason: 'spam', canAppeal: true),
          child: LinguaLinkApp(
            auth: auth,
            profiles:
                profiles ?? FakeProfileRepository(profile: completedProfile()),
            theme: ThemeCubit(),
            language: LanguageCubit(),
            push: PushNotifications(channel, api),
          ),
        ),
      );
      await settle(t);
      return (channel, api, auth);
    }

    testWidgets(
      'signing in registers the phone; logging out removes it first',
      (t) async {
        final (channel, api, auth) = await pumpApp(t);
        expect(api.phones, ['token-1']);

        await tapAndSettle(t, find.byKey(const ValueKey('tab-Profile')));
        await tapAndSettle(t, find.text('Account settings'));
        expect(find.text('Push notifications'), findsOneWidget);
        await tapAndSettle(t, find.text('Log out'));
        await tapAndSettle(t, find.widgetWithText(TextButton, 'Log out'));

        expect(api.log, ['register token-1', 'unregister token-1']);
        expect(channel.deleted, 1);
        expect(auth.signOuts, 1);
      },
    );

    testWidgets('the Settings switch turns notifications off and on', (
      t,
    ) async {
      final (_, api, _) = await pumpApp(t);
      await tapAndSettle(t, find.byKey(const ValueKey('tab-Profile')));
      await tapAndSettle(t, find.text('Account settings'));

      await tapAndSettle(t, find.byKey(const ValueKey('push-switch')));
      expect(api.phones, isEmpty);
      await tapAndSettle(t, find.byKey(const ValueKey('push-switch')));
      expect(api.phones, ['token-1']);
    });

    testWidgets('a partner found never covers the search or the call', (
      t,
    ) async {
      final (channel, _, _) = await pumpApp(t);
      channel.incoming.add(
        const PushMessage(
          PushType.matchFound,
          title: 'Partner found',
          body: 'Someone is ready to practise Malay with you.',
        ),
      );
      await settle(t);
      expect(find.text('Partner found'), findsNothing);
    });

    testWidgets('a new mission is offered for a few seconds', (t) async {
      final (channel, _, _) = await pumpApp(t);
      const mission = PushMessage(PushType.mission, title: 'New mission');
      channel.incoming.add(mission);
      await settle(t);
      expect(find.text('New mission'), findsOneWidget);
      await t.pump(const Duration(seconds: 7));
      await settle(t);
      expect(find.text('New mission'), findsNothing);

      channel.incoming.add(mission);
      await settle(t);
      await tapAndSettle(t, find.text('View'));
      expect(find.text('Vocabulary'), findsOneWidget, reason: 'Learn tab');
    });

    testWidgets('account notifications reload the account; reports are shown', (
      t,
    ) async {
      final profiles = FakeProfileRepository(profile: completedProfile());
      final (channel, _, _) = await pumpApp(t, profiles: profiles);

      channel.incoming.add(
        const PushMessage(PushType.report, title: 'Report reviewed'),
      );
      await settle(t);
      expect(find.text('Report reviewed'), findsOneWidget);

      profiles.profile = completedProfile(status: 'suspended');
      channel.incoming.add(
        const PushMessage(PushType.account, title: 'Account suspended'),
      );
      await settle(t);
      expect(find.text('Your account is suspended'), findsOneWidget);
      expect(find.text('Send appeal'), findsOneWidget);
      expect(find.text('Find a partner'), findsNothing);
    });

    testWidgets('a tapped notification opens its tab', (t) async {
      final (channel, _, _) = await pumpApp(
        t,
        launch: const PushMessage(PushType.mission, title: 'New mission'),
      );
      expect(find.text('Vocabulary'), findsOneWidget, reason: 'Learn tab');

      channel.taps.add(const PushMessage(PushType.matchFound));
      await settle(t);
      expect(find.text('Find a partner'), findsOneWidget);
    });
  });
}

class _UnreachableApi implements PushRepository {
  @override
  Future<void> register(String token) async {}

  @override
  Future<void> unregister(String token) => Completer<void>().future;
}

/// The welcome mascot animates forever, so pump a fixed time instead of
/// waiting for the screen to settle.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapAndSettle(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder.first);
  await t.pump();
  await t.tap(finder.first);
  await settle(t);
}
