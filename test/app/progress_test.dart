import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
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
  Future<LibraryData> update(LibraryData change) {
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
      expect(find.text('2m'), findsOneWidget);
      expect(find.text('1-day streak'), findsOneWidget);
      await tapAndSettle(t, find.byTooltip('Previous week'));
      expect(find.textContaining('This week'), findsNothing);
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
}
