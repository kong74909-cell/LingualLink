import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/onboarding/bloc/onboarding_draft.dart';
import 'package:lingual_link/features/profile/data/models.dart';
import 'package:lingual_link/features/progress/progress_tab.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;

class _ProgressRepo extends Fake implements LearnRepository {
  final days = <String, int>{};
  int checks = 0;
  @override
  Future<LibraryData> load() async => {
    'days': days,
    'words': [
      {'code': 'ja', 'term': '駅', 'reading': 'eki', 'meaning': 'station'},
    ],
    'notes': {},
    'done': ['ja:food:0', 'ja:food:1', 'ja:food:2'],
    'history': [
      {
        'partner': 'Nao',
        'languages': ['Japanese'],
        'day': '2026-12-17',
        'ms': 120000,
      },
    ],
  };
  @override
  Future<LibraryData> missions() async => testCatalog();
  @override
  Future<LibraryData> course() async => testCourse();
  @override
  Future<LibraryData> update(LibraryData change, {String? day}) {
    expect(change['type'], 'checkin');
    checks++;
    days[dateKey(DateTime.now())] = 0;
    return load();
  }
}

void main() {
  test('streak keeps yesterday until midnight, resets after a gap and crosses years', () {
    final records = {
      '2026-12-30': 30000,
      '2026-12-31': 6000,
      '2027-01-01': 0,
      '2027-01-03': 0,
    };
    final stats = PracticeStats(records, DateTime(2027, 1, 4));
    expect(stats.best, 3);
    expect(stats.streak, 1);
    expect(stats.checked, false);
    expect(stats.total, 36000);
    expect(stats.week(1).first, DateTime.utc(2026, 12, 28));
    expect(stats.week(0).last, DateTime.utc(2027, 1, 10));
    expect(PracticeStats(records, DateTime(2027, 1, 5)).streak, 0);
    expect(PracticeStats({}, DateTime.now()).best, 0);
  });
  test('mission count requires all three objectives in one language', () {
    expect(lessonsCompleted({'ja:food:0', 'ja:food:1', 'ms:food:2'}), isEmpty);
    expect(lessonsCompleted({'ja:food:0', 'ja:food:1', 'ja:food:2'}), {
      'ja:food',
    });
  });
  testWidgets(
    'Progress uses the signed-in account, switches weeks and checks in once',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final repo = _ProgressRepo();
      repo.days[dateKey(
            calendarDay(DateTime.now()).subtract(const Duration(days: 1)),
          )] =
          120000;
      // The first day with practice: the weeks before it are not offered.
      repo.days[dateKey(
            calendarDay(DateTime.now()).subtract(const Duration(days: 7)),
          )] =
          0;
      await t.pumpWidget(
        RepositoryProvider<LearnRepository>.value(
          value: repo,
          child: LinguaLinkApp(
            auth: FakeAuthRepository(signedInAs: 'user-1'),
            profiles: FakeProfileRepository(profile: completedProfile()),
            theme: ThemeCubit(),
            language: LanguageCubit(),
          ),
        ),
      );
      await settle(t);
      await tapAndSettle(t, find.byKey(const ValueKey('tab-Progress')));
      expect(find.bySemanticsLabel('2m\nTotal speaking'), findsOneWidget);
      expect(find.text('1-day streak'), findsOneWidget);
      await tapAndSettle(t, find.byTooltip('Previous week'));
      expect(find.textContaining('This week'), findsNothing);
      expect(
        t.widget<IconButton>(find.byType(IconButton).first).onPressed,
        isNull,
      );
      await tapAndSettle(t, find.byTooltip('Next week'));
      expect(find.textContaining('This week'), findsOneWidget);
      await tapAndSettle(t, find.text('Check in today'));
      expect(find.text('2-day streak'), findsOneWidget);
      expect(find.text('Checked in today'), findsOneWidget);
      expect(repo.checks, 1);
      expect(find.text('Nao'), findsOneWidget);
      expect(find.text('Mission objectives'), findsOneWidget);
      expect(find.text('3/15'), findsOneWidget);
      expect(find.text('0 XP · 1 word saved'), findsOneWidget);
    },
  );

  group('the page', () {
    final today = calendarDay(DateTime.now());
    Finder shown(Finder f) =>
        find.descendant(of: find.byType(ProgressTab), matching: f);

    Future<void> pumpProgress(WidgetTester t, LearnRepository repo) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final profiles = FakeProfileRepository(profile: completedProfile());
      await profiles.saveOnboarding(
        OnboardingDraft.fromProfile(profiles.profile!)
            .copyWith(learning: {5: 'beginner', 2: 'beginner'}),
      );
      await t.pumpWidget(
        RepositoryProvider<LearnRepository>.value(
          value: repo,
          child: LinguaLinkApp(
            auth: FakeAuthRepository(signedInAs: 'user-1'),
            profiles: profiles,
            theme: ThemeCubit(),
            language: LanguageCubit(),
          ),
        ),
      );
      await settle(t);
      await tapAndSettle(t, find.byKey(const ValueKey('tab-Progress')));
    }

    /// To the very top first: a pull only counts from there.
    Future<void> pull(WidgetTester t) async {
      final page = find.descendant(
        of: find.byType(ProgressTab),
        matching: find.byType(ListView),
      );
      Scrollable.of(t.element(find.text('Your progress'))).position.jumpTo(0);
      await t.pump();
      await t.fling(page, const Offset(0, 500), 1500);
      await settle(t);
      await settle(t);
    }

    testWidgets('the ring says how much of the goal is left', (t) async {
      final repo = FakeLearnRepository();
      repo.data['days'] = {dateKey(today): 12 * 60000 + 500};
      await pumpProgress(t, repo);
      await tapAndSettle(t, shown(find.text('XP')));
      expect(shown(find.text('No XP in this week.')), findsOneWidget);
      expect(shown(find.text('20%')), findsOneWidget);
      expect(shown(find.text('12 min / 60 min')), findsOneWidget);
      expect(shown(find.text('48 min to go')), findsOneWidget);

      repo.data['days'] = {dateKey(today): 75 * 60000};
      await pull(t);
      expect(shown(find.text('125%')), findsOneWidget);
      expect(shown(find.text('Goal reached!')), findsOneWidget);
    });

    testWidgets('a day in the chart shows all that was done', (t) async {
      final monday = PracticeStats(const {}, DateTime.now()).week(0).first;
      final repo = FakeLearnRepository();
      repo.data['days'] = {dateKey(monday): 90000};
      repo.data['study'] = {
        dateKey(monday): {'xp': 25, 'lessons': 2, 'perfect': 1},
      };
      await pumpProgress(t, repo);
      expect(shown(find.text('Today')), findsOneWidget);
      await tapAndSettle(t, find.byKey(const ValueKey('day-0')));
      expect(
        shown(find.text('1 min 30s · 25 XP · Lessons done: 2')),
        findsOneWidget,
      );
      await tapAndSettle(t, shown(find.text('XP')));
      expect(shown(find.text('25 XP')), findsOneWidget);
      expect(shown(find.text('No XP in this week.')), findsNothing);
      // Nothing was done before this week.
      expect(shown(find.textContaining('Week before')), findsNothing);
      await tapAndSettle(t, find.byTooltip('Previous week'));
      expect(shown(find.text('This week')), findsOneWidget);
    });

    testWidgets('one language at a time, the same as in Learn', (t) async {
      final repo = FakeLearnRepository();
      repo.data['xp'] = {'ja': 40, 'ms': 15};
      await pumpProgress(t, repo);
      expect(shown(find.text('Japanese · Beginner')), findsOneWidget);
      expect(shown(find.text('Malay · Beginner')), findsNothing);
      await tapAndSettle(t, shown(find.text('Malay')));
      expect(shown(find.text('Malay · Beginner')), findsOneWidget);
      expect(shown(find.text('15 XP · 0 words saved')), findsOneWidget);
      await tapAndSettle(t, shown(find.text('Keep learning')));
      expect(find.text('Vocabulary'), findsOneWidget);
      expect(
        t
            .widget<DropdownButton<LanguageSkill>>(
              find.byType(DropdownButton<LanguageSkill>),
            )
            .value!
            .code,
        'ms',
      );
    });

    testWidgets('pulling down sends a failed check-in again', (t) async {
      final repo = _FailsOnce();
      await pumpProgress(t, repo);
      await tapAndSettle(t, find.text('Check in today'));
      expect(shown(find.text('Offline')), findsOneWidget);
      expect(repo.checks, 0);
      await pull(t);
      expect(repo.checks, 1);
      expect(find.text('Checked in today'), findsOneWidget);
    });
  });
}

/// The first check-in does not reach the API.
class _FailsOnce extends _ProgressRepo {
  bool failed = false;
  @override
  Future<LibraryData> update(LibraryData change, {String? day}) {
    if (failed) return super.update(change);
    failed = true;
    throw const ApiException(ApiErrorKind.network, 'Offline');
  }
}
