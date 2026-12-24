import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/language/ms.dart';
import 'package:lingual_link/core/language/zh.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'language_test.dart' show leftInEnglish;

/// Answers as the API does, with [now] as the state of the suspension.
class SuspensionApi extends Fake implements ApiClient {
  SuspensionApi(this.now);

  Map<String, dynamic>? now;
  ApiException? down;

  /// Only what an appeal is answered with.
  ApiException? refusal;
  int checks = 0;
  final appeals = <String>[];

  /// Holds back the answer to an appeal until completed.
  Completer<void>? sending;

  @override
  Future<dynamic> get(String path) async {
    if (path == 'users/me/warnings') return {'warnings': <Object>[]};
    expect(path, 'users/me/suspension');
    checks++;
    if (down case final error?) throw error;
    return {'suspension': now};
  }

  @override
  Future<dynamic> post(String path, [Object? body]) async {
    expect(path, 'users/me/suspension/appeal');
    await sending?.future;
    if (refusal ?? down case final error?) throw error;
    final message = (body as Map)['message'] as String;
    appeals.add(message);
    now = {...now!, 'canAppeal': false, 'appeal': appeal(message: message)};
    return {'suspension': now};
  }
}

Map<String, dynamic> appeal({
  String status = 'pending',
  String message = 'Someone else used my phone.',
  String? reply,
}) => {
  'status': status,
  'message': message,
  'sentAt': '2026-12-20T03:00:00Z',
  'reviewedAt': status == 'pending' ? null : '2026-12-21T03:00:00Z',
  'reply': reply,
};

Map<String, dynamic> suspension({
  String? reason = 'spam',
  String? endsAt = '2026-12-26T04:30:00Z',
  bool canAppeal = true,
  Map<String, dynamic>? appeal,
}) => {
  'reason': reason,
  'since': '2026-12-19T04:30:00Z',
  'endsAt': endsAt,
  'canAppeal': canAppeal,
  'appeal': appeal,
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() {
    final font = File('assets/Inter.ttf').readAsBytesSync();
    return (FontLoader(
      'Inter',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  late FakeProfileRepository profiles;

  Future<SuspensionApi> pump(
    WidgetTester t,
    Map<String, dynamic>? now, {
    AppLanguage language = AppLanguage.en,
    Size size = const Size(390, 844),
    ApiException? down,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = SuspensionApi(now)..down = down;
    profiles = FakeProfileRepository(
      profile: completedProfile(status: 'suspended'),
    );
    final languages = LanguageCubit(await SharedPreferences.getInstance());
    await t.pumpWidget(
      RepositoryProvider<SafetyRepository>.value(
        value: SafetyRepository(api),
        child: LinguaLinkApp(
          key: UniqueKey(),
          auth: FakeAuthRepository(signedInAs: 'user-1'),
          profiles: profiles,
          theme: ThemeCubit(),
          language: languages,
        ),
      ),
    );
    await settle(t);
    await languages.select(language);
    await settle(t);
    return api;
  }

  final message = find.byKey(const ValueKey('appeal-message'));
  FilledButton send(WidgetTester t) =>
      t.widget(find.widgetWithText(FilledButton, 'Send appeal'));

  testWidgets('a suspended member sees why and appeals once', (t) async {
    final api = await pump(t, suspension());
    expect(find.text('Your account is suspended'), findsOneWidget);
    expect(find.text('Spam or scam'), findsOneWidget);
    final ends = DateTime.parse('2026-12-26T04:30:00Z').toLocal();
    expect(find.textContaining('${ends.day} Dec 2026, '), findsOneWidget);
    expect(send(t).onPressed, isNull);

    await t.enterText(message, '   ');
    await t.pump();
    expect(send(t).onPressed, isNull);
    await t.enterText(message, '  It was my brother. ');
    await t.pump();
    await tapAndSettle(t, find.text('Send appeal'));
    expect(api.appeals, ['It was my brother.']);
    expect(find.text('Your appeal is being reviewed'), findsOneWidget);
    expect(find.text('It was my brother.'), findsOneWidget);
    expect(message, findsNothing);
  });

  testWidgets('tapping twice sends one appeal, and nothing else is possible '
      'meanwhile', (t) async {
    final api = await pump(t, suspension());
    api.sending = Completer();
    await t.enterText(message, 'Please look again.');
    await t.pump();
    await t.tap(find.text('Send appeal'));
    await t.pump();
    expect(find.text('Send appeal'), findsNothing, reason: 'a spinner');
    await t.tap(find.text('Check again'));
    await t.tap(find.text('Log out'));
    await t.pump();
    expect(api.checks, 1);
    api.sending!.complete();
    await settle(t);
    expect(api.appeals, hasLength(1));
  });

  testWidgets('a rejected appeal shows the reply and cannot be sent again', (
    t,
  ) async {
    await pump(
      t,
      suspension(
        canAppeal: false,
        appeal: appeal(status: 'rejected', reply: 'We checked twice.'),
      ),
    );
    expect(find.text('Your appeal was not accepted'), findsOneWidget);
    expect(find.text('We checked twice.'), findsOneWidget);
    expect(find.text('Someone else used my phone.'), findsOneWidget);
    expect(message, findsNothing);
  });

  testWidgets('a permanent suspension says so', (t) async {
    await pump(t, suspension(reason: 'other', endsAt: null));
    expect(find.textContaining('any more'), findsOneWidget);
    expect(find.textContaining('until the suspension ends'), findsNothing);
    expect(find.text('No end date'), findsOneWidget);
    expect(find.text('Breaking the community guidelines'), findsOneWidget);
    expect(find.text('Something else'), findsNothing);
  });

  testWidgets('without a record there is nothing to appeal', (t) async {
    await pump(t, {
      ...suspension(reason: null, canAppeal: false),
      'since': null,
    });
    expect(find.text('Reason'), findsNothing);
    expect(message, findsNothing);
    expect(find.text('Log out'), findsOneWidget);
  });

  testWidgets('when it is over the member goes on to Home', (t) async {
    final api = await pump(t, suspension());
    api.now = null;
    await tapAndSettle(t, find.text('Check again'));
    expect(find.text('Your suspension is over'), findsOneWidget);
    expect(find.text('Your account is suspended'), findsNothing);
    profiles.profile = completedProfile();
    await tapAndSettle(t, find.text('Continue'));
    expect(find.text('Your suspension is over'), findsNothing);
    expect(find.byKey(const ValueKey('tab-Home')), findsOneWidget);
  });

  testWidgets('an unreachable API is explained and what was typed is kept', (
    t,
  ) async {
    const down = ApiException(ApiErrorKind.network, 'No connection.');
    final api = await pump(t, suspension(), down: down);
    expect(find.text('No connection.'), findsOneWidget);
    expect(message, findsNothing);
    api.down = null;
    await tapAndSettle(t, find.text('Check again'));
    expect(find.text('No connection.'), findsNothing);

    await t.enterText(message, 'Please look again.');
    await t.pump();
    api.down = down;
    await tapAndSettle(t, find.text('Send appeal'));
    expect(find.text('No connection.'), findsOneWidget);
    expect(find.text('Please look again.'), findsOneWidget);
    api.down = null;
    await tapAndSettle(t, find.text('Send appeal'));
    expect(api.appeals, ['Please look again.']);
  });

  testWidgets('an appeal the server already has is shown, not an error', (
    t,
  ) async {
    final api = await pump(t, suspension());
    // The answer to the first try was lost on the way.
    api
      ..now = suspension(canAppeal: false, appeal: appeal())
      ..refusal = const ApiException(
        ApiErrorKind.invalidInput,
        'You have already appealed this suspension.',
        status: 409,
        code: 'already_appealed',
      );
    await t.enterText(message, 'Someone else used my phone.');
    await t.pump();
    await tapAndSettle(t, find.text('Send appeal'));
    expect(find.text('Your appeal is being reviewed'), findsOneWidget);
    expect(find.textContaining('already appealed'), findsNothing);
  });

  testWidgets('coming back to the app looks again without losing the text', (
    t,
  ) async {
    final api = await pump(t, suspension());
    await t.enterText(message, 'Half written');
    await t.pump();
    void go(List<AppLifecycleState> states) =>
        states.forEach(t.binding.handleAppLifecycleStateChanged);
    const away = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    const back = [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ];
    go(away);
    api.down = const ApiException(ApiErrorKind.network, 'No connection.');
    go(back);
    await settle(t);
    expect(api.checks, 2);
    expect(find.text('No connection.'), findsNothing);
    expect(find.text('Half written'), findsOneWidget);

    go(away);
    api
      ..down = null
      ..now = null;
    go(back);
    await settle(t);
    expect(find.text('Your suspension is over'), findsOneWidget);
  });

  for (final (language, texts) in [
    (AppLanguage.zh, zh),
    (AppLanguage.ms, ms),
  ]) {
    testWidgets('the page is translated and fits a narrow phone: '
        '${language.name}', (t) async {
      for (final now in [
        suspension(),
        suspension(reason: 'inappropriate', endsAt: null),
        suspension(canAppeal: false, appeal: appeal()),
        suspension(
          canAppeal: false,
          appeal: appeal(status: 'rejected', reply: '…'),
        ),
        null,
      ]) {
        await pump(t, now, language: language, size: const Size(320, 640));
        expect(leftInEnglish(t, texts), isEmpty, reason: '$now');
        expect(t.takeException(), isNull);
      }
    });
  }
}
