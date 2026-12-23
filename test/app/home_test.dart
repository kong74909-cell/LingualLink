import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/home/home_shell.dart';
import 'package:lingual_link/features/learn/course.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/learn/speech.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'course_test.dart' show key, play, realCourse;
import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'match_test.dart' show TestMatch;

void main() {
  late FakeLearnRepository learn;
  late FakeProfileRepository profiles;
  late FakeSpeech speech;

  Future<void> pumpHome(WidgetTester t, {bool fail = false}) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    learn = fail ? _Offline() : FakeLearnRepository();
    profiles = FakeProfileRepository(profile: completedProfile());
    speech = FakeSpeech();
    await t.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<LearnRepository>.value(value: learn),
          RepositoryProvider<MatchRepository>.value(value: TestMatch()),
          RepositoryProvider<Speech>.value(value: speech),
        ],
        child: LinguaLinkApp(
          auth: FakeAuthRepository(signedInAs: 'user-1'),
          profiles: profiles,
          theme: ThemeCubit(),
          language: LanguageCubit(),
        ),
      ),
    );
    await settle(t);
  }

  Finder home(Finder f) =>
      find.descendant(of: find.byType(HomeTab), matching: f);

  testWidgets('the three cards open Progress, Learn and the interests', (
    t,
  ) async {
    await pumpHome(t);
    // The interests are a page of their own now, no longer a list on Home.
    expect(find.text('Your interests'), findsNothing);

    await tapAndSettle(t, home(find.text('Weekly goal')));
    expect(find.text('Your progress'), findsOneWidget);
    await tapAndSettle(t, key('tab-Home'));
    await tapAndSettle(t, home(find.text('Learning')));
    expect(find.text('Course words'), findsNothing);
    expect(find.text('Vocabulary'), findsOneWidget);
    await tapAndSettle(t, key('tab-Home'));

    await tapAndSettle(t, home(find.text('Interests')));
    expect(find.text('Your interests'), findsOneWidget);
    expect(find.text('Languages you speak'), findsNothing);
    await tapAndSettle(t, key('interest-anime'));
    await tapAndSettle(t, find.text('Save changes'));
    expect(profiles.savedJson!['interestIds'], unorderedEquals([1, 2, 3, 4]));
    expect(find.bySemanticsLabel('Interests: 4'), findsOneWidget);
  });

  testWidgets('Home starts the next lesson and counts it', (t) async {
    await pumpHome(t);
    expect(home(find.text('Food · Words 1')), findsOneWidget);
    expect(home(find.text('Beginner lessons · 0/4')), findsOneWidget);
    await tapAndSettle(t, key('home-lesson'));
    await play(t);
    await tapAndSettle(t, find.text('Continue'));
    expect(home(find.text('Food · Words 2')), findsOneWidget);
    expect(home(find.text('Beginner lessons · 1/4')), findsOneWidget);
    expect(home(find.text('Today · 15 XP')), findsOneWidget);
    expect(home(find.text('15 XP · Lessons done: 1')), findsOneWidget);
  });

  testWidgets('the word of the day can be heard, said and kept', (t) async {
    await pumpHome(t);
    final word = Course.fromJson(testCourse())
        .wordOf(DateTime.now(), 'beginner')!
        .word;
    await tapAndSettle(t, home(find.text('Listen')));
    expect(speech.said.single.code, 'ja');
    expect(find.textContaining('no voice for Japanese'), findsNothing);
    speech.hasVoice = false;
    await tapAndSettle(t, home(find.text('Listen')));
    expect(find.textContaining('no voice for Japanese'), findsOneWidget);

    await tapAndSettle(t, home(find.byTooltip('Keep in My words')));
    expect(learn.data['words'].single['term'], word.term('ja'));
    await tapAndSettle(t, home(find.byTooltip('Remove from My words')));
    expect(learn.data['words'], isEmpty);

    await tapAndSettle(t, home(find.text('Say it')));
    expect(key('microphone'), findsOneWidget);
  });

  testWidgets('this week, the mission and the languages lead on', (t) async {
    await pumpHome(t);
    await tapAndSettle(t, key('home-week'));
    expect(find.text('Your progress'), findsOneWidget);
    await tapAndSettle(t, key('tab-Home'));

    await tapAndSettle(t, key('mission-food'));
    expect(find.text('Conversation mission'), findsOneWidget);
    expect(find.text('Ordering Food at a Restaurant'), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t);

    await tapAndSettle(t, home(find.text('Japanese')));
    expect(find.text('Vocabulary'), findsOneWidget);
  });

  testWidgets('pulling Home down loads it again', (t) async {
    await pumpHome(t);
    finishTestLesson(learn.data, {'lesson': 'ja:food:1', 'mistakes': 1});
    await t.fling(find.text('Quick Match'), const Offset(0, 500), 1500);
    await settle(t);
    await settle(t);
    expect(home(find.text('10 XP · Lessons done: 1')), findsOneWidget);
  });

  testWidgets('without the API, Home says so and can try again', (t) async {
    await pumpHome(t, fail: true);
    expect(home(find.text('Quick Match')), findsOneWidget);
    expect(home(find.text('Offline')), findsOneWidget);
    expect(home(find.text('Daily quests')), findsNothing);
    (learn as _Offline).down = false;
    await tapAndSettle(t, home(find.text('Retry')));
    expect(home(find.text('Daily quests')), findsOneWidget);
  });

  group('the course', () {
    final course = realCourse();
    const own = 'beginner', code = 'ms';

    test('the next lesson follows the path to the last one', () {
      final done = <String, int>{};
      var count = 0;
      for (
        var next = course.next(done, own, code);
        next != null;
        next = course.next(done, own, code)
      ) {
        expect(
          course.open(done, own, code, next.unit.id, next.number),
          isTrue,
          reason: '${next.unit.id} ${next.number}',
        );
        done[Course.key(code, next.unit.id, next.number)] = 3;
        count++;
      }
      expect(count, course.units.length * lessonsPerUnit);
    });

    test('every word of a level gets its day before one comes back', () {
      for (final level in courseLevels) {
        final total = course
            .level(level)
            .fold(0, (n, unit) => n + unit.words.length);
        final words = {
          for (var day = 0; day < total; day++)
            course.wordOf(DateTime(2026, 12, 23 + day, 23, 30), level)!.word,
        };
        expect(words, hasLength(total));
      }
      expect(
        course.wordOf(DateTime(2026, 12, 23), own)!.word,
        course.wordOf(DateTime(2026, 12, 23, 23, 59), own)!.word,
      );
      expect(course.wordOf(DateTime(2020), own), isNotNull);
      expect(const Course([]).wordOf(DateTime(2026), own), isNull);
    });
  });
}

/// Cannot be reached until [down] is false.
class _Offline extends FakeLearnRepository {
  bool down = true;
  @override
  Future<LibraryData> load() async => down
      ? throw const ApiException(ApiErrorKind.network, 'Offline')
      : await super.load();
}
