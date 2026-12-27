import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/call/session_summary.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/learn/learn_page.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:lingual_link/features/match/match_page.dart';
import 'package:lingual_link/features/onboarding/bloc/onboarding_draft.dart';
import 'package:lingual_link/features/profile/data/models.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'safety_fakes.dart';

class TestMatch extends Fake implements MatchRepository {
  final joined = Completer<Json>();
  final confirmed = Completer<Json>();
  Json? sent;
  Json? outgoing;
  final incoming = Completer<Json>();

  /// What an admin wrote while matching is paused.
  String? paused;
  int checks = 0;
  @override
  Future<Json> status() async {
    checks++;
    return {'paused': paused != null, 'message': paused};
  }

  @override
  Future<void> send(String ticket, Json event) async {
    outgoing = event;
  }

  String? left;
  @override
  Future<Json> join(Json input) async {
    sent = input;
    if (paused case final message?) {
      throw ApiException(
        ApiErrorKind.unknown,
        message,
        status: 409,
        code: 'matching_paused',
      );
    }
    return joined.future;
  }

  @override
  Future<Json> poll(String ticket, String state, int after) =>
      state == 'waiting'
      ? confirmed.future
      : state == 'confirmed' && after == 0
      ? incoming.future
      : Completer<Json>().future;
  @override
  Future<Json> accept(String ticket) async => {...offer, 'state': 'waiting'};
  @override
  Future<void> leave(String ticket) async {
    left = ticket;
  }
}

/// An API that can be out of reach for a while.
class FlakyMatch extends Fake implements MatchRepository {
  ApiException? down;
  final asked = <String>[];
  Completer<Json> next = Completer<Json>();
  String? left;

  Future<Json> _answer(String what, Future<Json> Function() answer) async {
    asked.add(what);
    final error = down;
    if (error != null) throw error;
    return answer();
  }

  @override
  Future<Json> join(Json input) async => {'ticket': 't', 'state': 'searching'};
  @override
  Future<Json> poll(String ticket, String state, int after) =>
      _answer('poll $state', () => next.future);
  @override
  Future<Json> accept(String ticket) =>
      _answer('accept', () async => {...offer, 'state': 'waiting'});
  @override
  Future<void> leave(String ticket) async => left = ticket;
}

class _Status extends Fake implements MatchRepository {
  Json? now;
  @override
  Future<Json> status() async => now ?? (throw unreachable);
}

const unreachable = ApiException(ApiErrorKind.network, "Can't reach us.");

const offer = {
  'state': 'found',
  'ticket': 't',
  'remainingMs': 24000,
  'exchange': 'mutual',
  'languages': ['English', 'Japanese'],
  'partner': {
    'nickname': 'Nao',
    'displayName': 'Private',
    'country': 'Japan',
    'speaks': [
      {'name': 'Japanese', 'level': 'native'},
    ],
    'learning': [
      {'name': 'English', 'level': 'advanced'},
    ],
    'interests': [
      {'label': 'Music'},
    ],
  },
};

void main() {
  late TestMatch repo;
  late FakeSafetyRepository safety;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  Future<void> home(
    WidgetTester t, {
    Profile? profile,
    FakeLearnRepository? learn,
  }) async {
    repo = TestMatch();
    safety = FakeSafetyRepository();
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<MatchRepository>.value(value: repo),
          RepositoryProvider<SafetyRepository>.value(value: safety),
          RepositoryProvider<LearnRepository>.value(
            value: learn ?? FakeLearnRepository(),
          ),
        ],
        child: LinguaLinkApp(
          auth: FakeAuthRepository(signedInAs: 'user-1'),
          profiles: FakeProfileRepository(
            profile: profile ?? completedProfile(),
          ),
          theme: ThemeCubit(),
          language: LanguageCubit(),
        ),
      ),
    );
    await settle(t);
  }

  testWidgets('Quick Match names every language it looks in', (t) async {
    final profiles = FakeProfileRepository(profile: completedProfile());
    await profiles.saveOnboarding(
      OnboardingDraft.fromProfile(profiles.profile!)
          .copyWith(learning: {5: 'beginner', 2: 'beginner'}),
    );
    await home(t, profile: profiles.profile);
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Match')));
    expect(find.textContaining('Practise Japanese, Malay or'), findsOneWidget);
    await tapAndSettle(t, find.text('Quick Match'));
    expect(find.text('Quick Match · Japanese, Malay'), findsOneWidget);
    expect(repo.sent, {'mode': 'quick', 'languageId': 5});
    await tapAndSettle(t, find.text('Cancel'));
  });

  testWidgets('Match leads to missions, calls and the guidelines', (t) async {
    final learn = FakeLearnRepository();
    learn.data['done'] = ['ja:food:0', 'ja:food:1', 'ja:food:2'];
    learn.data['history'] = [
      for (final (i, name) in ['Nao', 'Kenji', 'Mei', 'Sol'].indexed)
        {
          'id': 'call-$i',
          'partner': name,
          'languages': ['Japanese', 'English'],
          'day': '2026-12-1$i',
          'ms': 120000,
        },
    ];
    await home(t, learn: learn);
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Match')));
    Finder match(Finder f) =>
        find.descendant(of: find.byType(MatchTab), matching: f);

    // One language to learn: Preference Match already starts with it.
    expect(find.text('Choose one language'), findsNothing);
    // The finished mission is left out, and never more than three are shown.
    expect(match(find.text('Ordering Food at a Restaurant')), findsNothing);
    expect(match(find.byType(MissionCard)), findsNWidgets(3));
    await tapAndSettle(t, match(find.text('Asking for Directions')));
    expect(find.text('Conversation mission'), findsOneWidget);
    await t.pageBack();
    await settle(t);

    expect(match(find.text('Mei')), findsOneWidget);
    expect(match(find.text('Sol')), findsNothing);
    await tapAndSettle(t, match(find.text('Kenji')));
    expect(find.text('Add Kenji?'), findsOneWidget);
    await tapAndSettle(t, find.text('Cancel'));
    await tapAndSettle(t, match(find.text('See all')));
    expect(find.text('Your progress'), findsOneWidget);
    // It opens at the calls, not at the top of the page.
    expect(t.getRect(find.text('History')).top, inInclusiveRange(0, 700));
    expect(find.text('Your progress').hitTestable(), findsNothing);

    await tapAndSettle(t, find.byKey(const ValueKey('tab-Match')));
    await tapAndSettle(t, match(find.text('Community guidelines')));
    expect(find.text('1.'), findsOneWidget);
  });

  testWidgets('one language can be chosen on Match', (t) async {
    final profiles = FakeProfileRepository(profile: completedProfile());
    await profiles.saveOnboarding(
      OnboardingDraft.fromProfile(profiles.profile!)
          .copyWith(learning: {5: 'beginner', 2: 'beginner'}),
    );
    await home(t, profile: profiles.profile);
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Match')));
    expect(find.text('Your connected calls will appear here.'), findsOneWidget);
    expect(find.text('See all'), findsNothing);
    await tapAndSettle(t, find.byKey(const ValueKey('match-ms')));
    await tapAndSettle(t, find.text('Start matching'));
    expect(repo.sent!['languageId'], 2);
    expect(repo.sent!['mode'], 'preference');
    await tapAndSettle(t, find.text('Cancel'));
  });

  testWidgets('Preference Match starts with the partner in the profile', (
    t,
  ) async {
    final profiles = FakeProfileRepository(profile: completedProfile());
    await profiles.saveOnboarding(
      OnboardingDraft.fromProfile(profiles.profile!)
          .copyWith(exchangeType: ExchangeType.any),
    );
    await home(t, profile: profiles.profile);
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Match')));
    await tapAndSettle(t, find.text('Preference Match'));
    // Someone fluent can be asked for, but not a learner's level.
    expect(find.text('Fluent'), findsOneWidget);
    expect(find.text('Beginner'), findsNothing);
    await tapAndSettle(t, find.text('Start matching'));
    expect((repo.sent!['exchange'], repo.sent!['level']), ('any', 'any'));
    await tapAndSettle(t, find.text('Cancel'));
  });

  testWidgets('Preference Match says how to meet fluent speakers only', (
    t,
  ) async {
    await home(t);
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Match')));
    await tapAndSettle(t, find.text('Preference Match'));
    final note = find.textContaining('Choose Fluent to meet fluent speakers');
    expect(note, findsOneWidget);
    await tapAndSettle(t, find.text('Fellow learner'));
    expect(note, findsNothing);
  });

  testWidgets('Home Quick Match waits for the second acceptance', (t) async {
    await home(t);
    await tapAndSettle(t, find.text('Quick Match'));
    expect(repo.sent?['mode'], 'quick');
    expect(find.text('Looking for a partner…'), findsOneWidget);
    repo.joined.complete(offer);
    await settle(t);
    expect(find.text('Nao'), findsOneWidget);
    await tapAndSettle(t, find.text('Accept'));
    expect(find.textContaining('Waiting for your partner'), findsOneWidget);
    repo.confirmed.complete({
      ...offer,
      'state': 'confirmed',
      'remainingMs': null,
      'sessionId': 'session',
      'lesson': 'directions',
    });
    await settle(t);
    expect(find.text('Join video'), findsOneWidget);
    final otherVideo = find.byKey(const ValueKey('partnerVideo'));
    final myVideo = find.byKey(const ValueKey('localVideo'));
    final chatPanel = find.byKey(const ValueKey('liveChat'));

    void expectSplitLayout() {
      final other = t.getRect(otherVideo);
      final local = t.getRect(myVideo);
      final chat = t.getRect(chatPanel);
      final controls = t.getRect(find.byTooltip('End call'));
      expect(other.top, closeTo(local.top, 1));
      expect(other.width, closeTo(local.width, 1));
      expect(other.height, closeTo(local.height, 1));
      expect(other.right, lessThanOrEqualTo(local.left));
      expect(chat.top, greaterThanOrEqualTo(other.bottom));
      expect(chat.left, closeTo(other.left, 1));
      expect(chat.right, closeTo(local.right, 1));
      expect(chat.bottom, lessThanOrEqualTo(controls.top));
    }

    expectSplitLayout();
    // Both videos and chat fit on a horizontal phone as well.
    t.view.physicalSize = const Size(844, 390);
    await settle(t);
    expectSplitLayout();
    // Narrow phone layout keeps the composer operable.
    t.view.physicalSize = const Size(320, 568);
    await settle(t);
    expectSplitLayout();
    expect(find.byType(TextField), findsOneWidget);
    // The keyboard takes priority on a very short viewport.
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await settle(t);
    expect(otherVideo, findsNothing);
    expect(myVideo, findsNothing);
    expect(chatPanel, findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    t.view.resetViewInsets();
    await settle(t);
    expectSplitLayout();
    t.view.physicalSize = const Size(390, 844);
    await settle(t);
    await tapAndSettle(t, find.text('View mission'));
    expect(find.text('Asking for Directions'), findsOneWidget);
    await tapAndSettle(t, find.text('Return to call'));
    await t.enterText(find.byType(TextField), 'Hello');
    await tapAndSettle(t, find.text('Send'));
    expect(repo.outgoing, {'type': 'chat', 'text': 'Hello'});
    expect(find.byTooltip('Chat'), findsNothing);
    expect(find.text('Close'), findsNothing);
    expect(chatPanel, findsOneWidget);
    repo.incoming.complete({
      ...offer,
      'state': 'confirmed',
      'remainingMs': null,
      'version': 2,
      'events': [
        {'type': 'chat', 'mine': true, 'text': 'Hello'},
        {'type': 'chat', 'mine': false, 'text': 'こんにちは'},
      ],
    });
    await settle(t);
    expect(chatPanel, findsOneWidget);
    expect(find.text('こんにちは'), findsOneWidget);
    expect(find.text('Hello'), findsOneWidget);
    await t.longPress(find.text('こんにちは'));
    await settle(t);
    expect(find.text('Word or phrase'), findsOneWidget);
    await tapAndSettle(t, find.text('Cancel'));
    await tapAndSettle(t, find.byTooltip('End call'));
    expect(repo.left, 't');
    // Figma 11 Session Summary, with only what really happened.
    expect(find.text('Session ended'), findsOneWidget);
    expect(find.text('You practised with Nao · 🇯🇵 Japan'), findsOneWidget);
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('0/3'), findsOneWidget);
    expect(find.textContaining('Video never connected'), findsOneWidget);
    expect(find.text('Asking for Directions'), findsOneWidget);
    expect(find.text('Ask where the station is'), findsOneWidget);

    // Report from the summary: a reason is required; blocking is on by default.
    expect(find.text('Did something go wrong?'), findsOneWidget);
    await tapAndSettle(t, find.text('Report'));
    expect(find.text('Report Nao'), findsOneWidget);
    await tapAndSettle(t, find.text('Send report'));
    expect(safety.reports, isEmpty);
    await tapAndSettle(t, find.text('Harassment or bullying'));
    await t.enterText(
      find.widgetWithText(TextField, 'What happened? (optional)'),
      'Rude comments',
    );
    safety.nextReportError = const ApiException(
      ApiErrorKind.server,
      'Something went wrong on our side.',
    );
    await tapAndSettle(t, find.text('Send report'));
    expect(find.text('Something went wrong on our side.'), findsOneWidget);
    expect(safety.reports, isEmpty);
    await tapAndSettle(t, find.text('Send report'));
    expect(safety.reports, [
      {
        'sessionId': 'session',
        'reason': 'harassment',
        'details': 'Rude comments',
        'block': true,
      },
    ]);
    expect(find.text('Report sent and Nao is blocked.'), findsOneWidget);
    expect(find.text('Reported'), findsOneWidget);
    expect(find.text('Blocked'), findsOneWidget);
    await tapAndSettle(t, find.text('Done'));
    expect(find.text('Quick Match'), findsOneWidget);
    expect(find.text('Session ended'), findsNothing);
  });

  group('The chat in a call', () {
    final partner = find.byKey(const ValueKey('partnerVideo'));
    final own = find.byKey(const ValueKey('localVideo'));
    final chat = find.byKey(const ValueKey('liveChat'));

    Future<void> call(WidgetTester t) async {
      await home(t);
      await tapAndSettle(t, find.text('Quick Match'));
      repo.joined.complete(offer);
      await settle(t);
      await tapAndSettle(t, find.text('Accept'));
      repo.confirmed.complete({
        ...offer,
        'state': 'confirmed',
        'remainingMs': null,
        'sessionId': 'session',
      });
      await settle(t);
      expect(chat, findsOneWidget);
    }

    void expectStacked(WidgetTester t) {
      expect(chat, findsNothing);
      final top = t.getRect(partner), bottom = t.getRect(own);
      expect(top.left, closeTo(bottom.left, 1));
      expect(top.width, closeTo(bottom.width, 1));
      expect(top.height, closeTo(bottom.height, 1));
      expect(top.bottom, lessThan(bottom.top));
      expect(
        bottom.bottom,
        lessThanOrEqualTo(t.getRect(find.byTooltip('End call')).top),
      );
      // They have the whole width of the phone.
      expect(top.width, greaterThan(t.view.physicalSize.width * .9));
    }

    testWidgets('closes with a button and the videos go below each other', (
      t,
    ) async {
      await call(t);
      final before = t.getSize(partner);
      await tapAndSettle(t, find.byIcon(Icons.keyboard_arrow_down_rounded));
      expectStacked(t);
      expect(t.getSize(partner).width, greaterThan(before.width));
      expect(t.getSize(partner).height, greaterThan(before.height));

      // A small phone, and one on its side: there they stay next to each other.
      t.view.physicalSize = const Size(320, 568);
      await settle(t);
      expectStacked(t);
      t.view.physicalSize = const Size(844, 390);
      await settle(t);
      expect(chat, findsNothing);
      expect(t.getRect(partner).top, closeTo(t.getRect(own).top, 1));
      expect(t.getRect(partner).right, lessThan(t.getRect(own).left));
      t.view.physicalSize = const Size(390, 844);
      await settle(t);

      // The button in the bar opens it again.
      await tapAndSettle(t, find.byTooltip('Open chat'));
      expect(chat, findsOneWidget);
      expect(t.getSize(partner), before);
      await tapAndSettle(t, find.text('Chat'));
      expectStacked(t);
    });

    testWidgets('closes by swiping it down, and not by a small move', (
      t,
    ) async {
      await call(t);
      final open = t.getRect(chat);
      final title = find.text('LIVE CHAT');
      final finger = await t.startGesture(t.getCenter(title));
      await finger.moveBy(const Offset(0, 40));
      await finger.moveBy(const Offset(0, 40));
      await t.pump();
      expect(t.getRect(chat).top, greaterThan(open.top + 40));
      await t.pump(const Duration(seconds: 1));
      await finger.up();
      await settle(t);
      expect(t.getRect(chat), open);

      // Further down it closes, also when the finger goes past the edge.
      final further = await t.startGesture(t.getCenter(title));
      for (var i = 0; i < 12; i++) {
        await further.moveBy(const Offset(0, 50));
        await t.pump(const Duration(milliseconds: 100));
      }
      await further.up();
      await settle(t);
      expectStacked(t);

      await tapAndSettle(t, find.byTooltip('Open chat'));
      await t.fling(title, const Offset(0, 90), 1200);
      await settle(t);
      expectStacked(t);
    });

    testWidgets('keeps the draft and counts what the partner wrote', (t) async {
      await call(t);
      await t.enterText(find.byType(TextField), 'Not sent yet');
      await tapAndSettle(t, find.byIcon(Icons.keyboard_arrow_down_rounded));
      repo.incoming.complete({
        ...offer,
        'state': 'confirmed',
        'remainingMs': null,
        'version': 3,
        'events': [
          {'type': 'chat', 'mine': false, 'text': 'こんにちは'},
          {'type': 'chat', 'mine': false, 'text': 'Are you there?'},
          {'type': 'chat', 'mine': true, 'text': 'Yes'},
        ],
      });
      await settle(t);
      expect(chat, findsNothing);
      expect(find.text('Chat (2)'), findsOneWidget);
      await tapAndSettle(t, find.byTooltip('Open chat'));
      expect(find.text('Chat (2)'), findsNothing);
      expect(find.text('Are you there?'), findsOneWidget);
      expect(find.text('Not sent yet'), findsOneWidget);
    });
  });

  testWidgets('The summary opens when the partner hangs up', (t) async {
    await home(t);
    await tapAndSettle(t, find.text('Quick Match'));
    repo.joined.complete(offer);
    await settle(t);
    await tapAndSettle(t, find.text('Accept'));
    repo.confirmed.complete({
      ...offer,
      'state': 'confirmed',
      'remainingMs': null,
      'sessionId': 'session',
    });
    await settle(t);
    expect(find.text('Join video'), findsOneWidget);
    repo.incoming.complete({'state': 'left', 'version': 2});
    await settle(t);
    expect(find.text('Nao ended the call · 🇯🇵 Japan'), findsOneWidget);
    expect(find.text('Session ended'), findsOneWidget);
    // Without a mission, the call used the default one.
    expect(find.text('Ordering Food at a Restaurant'), findsOneWidget);

    await tapAndSettle(t, find.text('Block'));
    expect(find.text('Block Nao?'), findsOneWidget);
    await tapAndSettle(t, find.text('Cancel'));
    expect(safety.blockedSessions, isEmpty);
    await tapAndSettle(t, find.text('Block'));
    await tapAndSettle(t, find.widgetWithText(TextButton, 'Block').last);
    expect(safety.blockedSessions, ['session']);
    expect(find.text('Nao is blocked.'), findsOneWidget);
    expect(find.text('Blocked'), findsOneWidget);
    // Reporting is still possible after blocking.
    expect(find.text('Report'), findsOneWidget);
  });

  testWidgets('Match says why it is paused, and works again right after', (
    t,
  ) async {
    await home(t);
    repo.paused = 'Back at 3 pm.';
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Match')));
    final notice = find.byKey(const ValueKey('match-paused'));
    expect(
      find.descendant(of: notice, matching: find.text('Back at 3 pm.')),
      findsOneWidget,
    );
    Finder onMatch(String label) =>
        find.descendant(of: find.byType(MatchTab), matching: find.text(label));
    for (final label in ['Quick Match', 'Preference Match']) {
      await tapAndSettle(t, onMatch(label));
      expect(notice, findsOneWidget);
    }
    expect(repo.sent, isNull);

    // Still paused, then over.
    await tapAndSettle(t, find.text('Check again'));
    expect(notice, findsOneWidget);
    repo.paused = null;
    await tapAndSettle(t, find.text('Check again'));
    expect(notice, findsNothing);
    await tapAndSettle(t, onMatch('Quick Match'));
    expect(find.text('Looking for a partner…'), findsOneWidget);

    // An admin pauses while this member is still searching.
    repo.joined.complete({
      'ticket': 't',
      'state': 'paused',
      'message': 'Back at 5 pm.',
    });
    await settle(t);
    expect(find.text('Matching is paused'), findsOneWidget);
    expect(find.text('Back at 5 pm.'), findsOneWidget);
    await tapAndSettle(t, find.text('Back'));
    expect(notice, findsOneWidget);
    expect(repo.left, isNull);

    // Noticed without anyone pressing a button.
    await t.pump(MatchPause.every);
    await settle(t);
    expect(notice, findsNothing);
  });

  testWidgets('A search from Home is told that matching is paused', (t) async {
    await home(t);
    repo.paused = 'Back at 3 pm.';
    await tapAndSettle(t, find.text('Quick Match'));
    expect(find.text('Matching is paused'), findsOneWidget);
    expect(find.text('Back at 3 pm.'), findsOneWidget);
    await tapAndSettle(t, find.text('Back'));

    // Match knows already, and a search that works clears it.
    expect(
      find.byKey(const ValueKey('match-paused'), skipOffstage: false),
      findsOneWidget,
    );
    repo.paused = null;
    await tapAndSettle(t, find.text('Quick Match'));
    repo.joined.complete({'ticket': 't', 'state': 'searching'});
    await settle(t);
    await tapAndSettle(t, find.text('Cancel'));
    expect(
      find.byKey(const ValueKey('match-paused'), skipOffstage: false),
      findsNothing,
    );
  });

  test('A pause stays shown while the API is out of reach', () async {
    final api = _Status();
    final pause = MatchPause(api);
    addTearDown(pause.close);
    await pause.refresh();
    expect(pause.state, isNull);
    api.now = {'paused': true, 'message': 'Back at 3 pm.'};
    await pause.refresh();
    api.now = null;
    await pause.refresh();
    expect(pause.state, 'Back at 3 pm.');
    // An API from before pauses existed answers something else.
    api.now = {'state': 'ended'};
    await pause.refresh();
    expect(pause.state, isNull);
  });

  testWidgets('A search and an invitation survive an API restart', (t) async {
    final api = FlakyMatch()..down = unreachable;
    final match = MatchController(api);
    addTearDown(match.close);
    await match.start({'mode': 'quick'});
    await t.pump(const Duration(seconds: 15));
    expect(match.state['state'], 'searching');
    expect(api.asked.length, greaterThan(10));

    api.down = null;
    await t.pump(const Duration(seconds: 1));
    final answered = api.next;
    api.next = Completer();
    answered.complete(offer);
    await t.pump();
    expect(match.state['state'], 'found');

    // Out of reach again: the 20 seconds start over, and Accept is repeated.
    api.down = unreachable;
    unawaited(match.accept());
    await t.pump(const Duration(seconds: 10));
    expect(match.state['state'], 'accepting');
    api.down = null;
    await t.pump(const Duration(seconds: 1));
    expect(match.state['state'], 'waiting');
    await t.pump(const Duration(seconds: 30));
    expect(match.state['state'], 'waiting');
    expect(api.left, isNull);
  });

  testWidgets('A match ends after 20 seconds without the API, or at once when '
      'it refuses', (t) async {
    final api = FlakyMatch()..down = unreachable;
    final lost = MatchController(api);
    addTearDown(lost.close);
    await lost.start({'mode': 'quick'});
    await t.pump(const Duration(seconds: 19));
    expect(lost.state['state'], 'searching');
    await t.pump(const Duration(seconds: 2));
    expect(lost.state, {'state': 'error', 'message': "Can't reach us."});
    expect(api.left, 't');
    final asked = api.asked.length;
    await t.pump(const Duration(seconds: 5));
    expect(api.asked.length, asked);

    api.down = const ApiException(ApiErrorKind.forbidden, 'Suspended.');
    final refused = MatchController(api);
    addTearDown(refused.close);
    await refused.start({'mode': 'quick'});
    await t.pump(const Duration(milliseconds: 1));
    expect(refused.state['message'], 'Suspended.');
  });

  test('Call durations read as minutes and seconds', () {
    expect(formatDuration(Duration.zero), '0:00');
    expect(formatDuration(const Duration(minutes: 10, seconds: 12)), '10:12');
    expect(
      formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
  });
  testWidgets('Preference Match sends choices and cancels a late ticket', (
    t,
  ) async {
    await home(t);
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Match')));
    for (final label in [
      'Preference Match',
      'Fellow learner',
      'Intermediate',
      'Music',
      'Start matching',
      'Cancel',
    ]) {
      await tapAndSettle(t, find.text(label));
    }
    expect(repo.sent, {
      'mode': 'preference',
      'exchange': 'fellow',
      'languageId': 5,
      'level': 'intermediate',
      'topics': [3],
    });
    repo.joined.complete({'ticket': 'late', 'state': 'searching'});
    await settle(t);
    expect(repo.left, 'late');
    expect(find.text('Start matching'), findsOneWidget);
  });
}
