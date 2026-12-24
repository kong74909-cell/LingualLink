import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:lingual_link/features/notifications/push_notifications.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';
import 'package:lingual_link/features/safety/warnings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'match_test.dart' show TestMatch;
import 'push_test.dart' show FakePushChannel, FakePushRepository;
import 'safety_fakes.dart';

MemberWarning warning(
  int n, {
  String reason = 'spam',
  String message = 'You sent the same link in three calls.',
}) => MemberWarning(
  id: 'warning-$n',
  reason: reason,
  message: message,
  sentAt: DateTime(2026, 12, 20 + n),
);

const _noNetwork = ApiException(ApiErrorKind.network, 'No connection.');

/// Answers when the test says so.
class _SlowSafety extends FakeSafetyRepository {
  final answers = <Completer<List<MemberWarning>>>[];

  @override
  Future<List<MemberWarning>> warnings() {
    answers.add(Completer());
    return answers.last.future;
  }
}

void main() {
  late FakeSafetyRepository api;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = FakeSafetyRepository();
  });
  setUpAll(() {
    final font = File('assets/Inter.ttf').readAsBytesSync();
    return (FontLoader(
      'Inter',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  group('Warnings', () {
    Warnings start(SafetyRepository safety) {
      final warnings = Warnings(safety);
      addTearDown(warnings.close);
      return warnings;
    }

    test('one is confirmed once, and gone for whoever signs in next', () async {
      api.warned.addAll([warning(1), warning(2)]);
      final warnings = start(api);
      await warnings.memberChanged('user-1');
      expect(warnings.state, [warning(1), warning(2)]);
      await warnings.confirm('warning-1');
      expect(warnings.state, [warning(2)]);
      expect(api.confirmed, ['warning-1']);
      await warnings.refresh();
      expect(api.confirmed, ['warning-1']);

      await warnings.memberChanged(null);
      expect(warnings.state, isEmpty);
    });

    test('confirmed without a connection, it is sent later', () async {
      api.warned.add(warning(1));
      final warnings = start(api);
      await warnings.memberChanged('user-1');
      api.warningsDown = _noNetwork;
      await warnings.confirm('warning-1');
      expect(warnings.state, isEmpty);
      await warnings.refresh();
      expect(api.confirmed, isEmpty);

      api.warningsDown = null;
      warnings.reconnected();
      await pumpEventQueue();
      expect(api.confirmed, ['warning-1']);
      expect(warnings.state, isEmpty);
    });

    test('one missed at the start is asked for again', () async {
      api
        ..warned.add(warning(1))
        ..warningsDown = _noNetwork;
      final warnings = start(api);
      await warnings.memberChanged('user-1');
      expect(warnings.state, isEmpty);
      api.warningsDown = null;
      warnings.reconnected();
      await pumpEventQueue();
      expect(warnings.state, [warning(1)]);
    });

    test('an answer that was on its way does not bring one back', () async {
      final slow = _SlowSafety();
      final warnings = start(slow);
      final first = warnings.memberChanged('user-1');
      slow.answers.single.complete([warning(1)]);
      await first;
      final second = warnings.refresh();
      await pumpEventQueue();
      await warnings.confirm('warning-1');
      slow.answers.last.complete([warning(1)]);
      await second;
      expect(warnings.state, isEmpty);

      // Nor does it show to someone else.
      final third = warnings.refresh();
      await pumpEventQueue();
      final late = slow.answers.last;
      await warnings.memberChanged(null);
      late.complete([warning(2)]);
      await third;
      expect(warnings.state, isEmpty);
    });
  });

  group('in the app', () {
    late FakePushChannel phone;
    final page = find.byType(WarningPage);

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
            RepositoryProvider<SafetyRepository>.value(value: api),
          ],
          child: LinguaLinkApp(
            auth: FakeAuthRepository(signedInAs: 'user-1'),
            profiles: FakeProfileRepository(profile: completedProfile()),
            theme: ThemeCubit(),
            language: language,
            push: PushNotifications(phone, FakePushRepository()),
          ),
        ),
      );
      await settle(t);
      return language;
    }

    testWidgets('it closes with "I understand" and nothing else', (t) async {
      api.warned.addAll([
        warning(1),
        warning(2, reason: 'other', message: 'Second.'),
      ]);
      await pumpApp(t);
      expect(find.text('Spam or scam'), findsOneWidget);
      expect(find.text('21 Dec 2026'), findsOneWidget);
      expect(find.textContaining('the same link'), findsOneWidget);
      // The tabs are under it, out of reach.
      final tab = find.byKey(const ValueKey('tab-Match'));
      expect(tab, findsOneWidget);
      expect(tab.hitTestable(), findsNothing);
      await t.binding.handlePopRoute();
      await settle(t);
      expect(page, findsOneWidget);

      await tapAndSettle(t, find.text('Community guidelines').hitTestable());
      expect(find.text('1.'), findsOneWidget);
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.text('1.'), findsNothing);
      expect(page, findsOneWidget);

      // The next one, then the app.
      await tapAndSettle(t, find.text('I understand'));
      expect(find.text('Second.'), findsOneWidget);
      expect(find.text('Breaking the community guidelines'), findsOneWidget);
      await tapAndSettle(t, find.text('I understand'));
      expect(page, findsNothing);
      expect(tab.hitTestable(), findsOneWidget);
      expect(api.confirmed, ['warning-1', 'warning-2']);
    });

    testWidgets('one that arrives waits until the search is over', (t) async {
      await pumpApp(t);
      expect(page, findsNothing);
      await tapAndSettle(t, find.byKey(const ValueKey('tab-Match')));
      await tapAndSettle(t, find.text('Quick Match'));
      api.warned.add(warning(1));
      phone.incoming.add(
        const PushMessage(
          PushType.warning,
          title: 'A message about your account',
        ),
      );
      await settle(t);
      expect(page.hitTestable(), findsNothing);
      expect(find.text('A message about your account'), findsNothing);
      expect(find.text('Cancel').hitTestable(), findsOneWidget);

      await tapAndSettle(t, find.text('Cancel'));
      expect(page.hitTestable(), findsOneWidget);
      // The tab behind it is still the one they were on.
      await tapAndSettle(t, find.text('I understand'));
      expect(find.text('Quick Match').hitTestable(), findsOneWidget);
    });

    testWidgets('a tapped notification starts the app with it', (t) async {
      api.warned.add(warning(1));
      await pumpApp(t, launch: const PushMessage(PushType.warning));
      expect(page.hitTestable(), findsOneWidget);
    });

    testWidgets('it is in the language of the app', (t) async {
      api.warned.add(warning(1));
      final language = await pumpApp(t);
      for (final (choice, title, button) in [
        (AppLanguage.zh, '管理员的警告', '我知道了'),
        (AppLanguage.ms, 'Amaran daripada moderator', 'Saya faham'),
      ]) {
        await language.select(choice);
        await settle(t);
        expect(find.text(title), findsOneWidget);
        expect(find.text(button), findsOneWidget);
        // What the admin wrote stays as it is.
        expect(find.textContaining('the same link'), findsOneWidget);
      }
      await tapAndSettle(t, find.text('Saya faham'));
      expect(page, findsNothing);
    });

    testWidgets('a long one fits a small phone with large text', (t) async {
      api.warned.add(
        warning(1, message: '${'long' * 60}\n\n${'Many words here. ' * 45}'),
      );
      await pumpApp(t, size: const Size(320, 568), text: 1.6);
      expect(t.takeException(), null);
      await tapAndSettle(t, find.text('I understand'));
      expect(page, findsNothing);
      expect(t.takeException(), null);
    });
  });
}
