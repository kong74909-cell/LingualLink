import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/learn/course.dart';
import 'package:lingual_link/features/learn/exercise_views.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/learn/speech.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:lingual_link/features/profile/data/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'match_test.dart' show TestMatch;

/// The course exactly as the migration puts it in the database.
Course realCourse() => Course.fromJson(realCourseJson());

LibraryData realCourseJson() {
  final sql = File('supabase/migrations/0008_courses.sql').readAsStringSync();
  final value = RegExp(r"'((?:[^']|'')*)'|\b(\d+|true|false)\b");
  List<List<String>> rows(String table) {
    final insert = sql.substring(sql.indexOf('insert into public.$table'));
    final values = insert.substring(
      insert.indexOf(') values') + 8,
      insert.indexOf('on conflict'),
    );
    return [
      for (final row in values.split(RegExp(r"\n  \((?=')")).skip(1))
        [
          for (final m in value.allMatches(row))
            m[1]?.replaceAll("''", "'") ?? m[2]!,
        ],
    ];
  }

  final words = rows('course_words'), sentences = rows('course_sentences');
  return {
    'units': [
      for (final [id, level, _, title, emoji] in rows('course_units'))
        {
          'id': id,
          'level': level,
          'title': title,
          'emoji': emoji,
          'words': [
            for (final w in words)
              if (w[0] == id)
                {
                  'emoji': w[2],
                  'en': w[3],
                  'zh': w[4],
                  'zh_reading': w[5],
                  'ms': w[6],
                  'ja': w[7],
                  'ja_reading': w[8],
                },
          ],
          'sentences': [
            for (final s in sentences)
              if (s[0] == id)
                {
                  'question': s[2] == 'true',
                  'en': s[3],
                  'zh': s[4],
                  'zh_reading': s[5],
                  'ms': s[6],
                  'ja': s[7],
                  'ja_reading': s[8],
                },
          ],
        },
    ],
  };
}

Profile learner({String learning = 'ja', String level = 'beginner'}) {
  const names = {'ja': 'Japanese', 'ko': 'Korean', 'ms': 'Malay'};
  return completedProfile().copyWithLearning([
    LanguageSkill(
      languageId: 5,
      code: learning,
      name: names[learning]!,
      level: level,
    ),
  ]);
}

extension on Profile {
  Profile copyWithLearning(List<LanguageSkill> learning) => Profile(
    id: id,
    email: email,
    nickname: nickname,
    displayName: displayName,
    onboardingCompleted: true,
    status: status,
    dateOfBirth: dateOfBirth,
    country: country,
    weeklyGoalMinutes: weeklyGoalMinutes,
    exchangeType: exchangeType,
    speaks: speaks,
    learning: learning,
    interests: interests,
    goals: goals,
  );
}

Future<FakeLearnRepository> pumpLearn(
  WidgetTester t, {
  Profile? profile,
  FakeLearnRepository? repo,
  Speech? speech,
  Size size = const Size(390, 844),
}) async {
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final learn = repo ?? FakeLearnRepository();
  await t.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<LearnRepository>.value(value: learn),
        RepositoryProvider<MatchRepository>.value(value: TestMatch()),
        RepositoryProvider<Speech>.value(value: speech ?? FakeSpeech()),
      ],
      child: LinguaLinkApp(
        auth: FakeAuthRepository(signedInAs: 'user-1'),
        profiles: FakeProfileRepository(profile: profile ?? learner()),
        theme: ThemeCubit(),
        language: LanguageCubit(),
      ),
    ),
  );
  await settle(t);
  await tapAndSettle(t, find.byKey(const ValueKey('tab-Learn')));
  return learn;
}

Finder key(String value) => find.byKey(ValueKey(value));

/// Answers the exercise on the page as a learner would, right or wrong.
Future<void> answer(WidgetTester t, {bool right = true}) async {
  final choice = find.byType(ChoiceView), order = find.byType(OrderView);
  final type = find.byType(TypeView), match = find.byType(MatchView);
  if (choice.evaluate().isNotEmpty) {
    final e = t.widget<ChoiceView>(choice).exercise;
    final pick = right ? e.answer : (e.answer + 1) % e.options.length;
    await tapAndSettle(t, key('option-$pick'));
  } else if (order.evaluate().isNotEmpty) {
    final e = t.widget<OrderView>(order).exercise;
    final used = <int>{};
    for (final tile in e.sentence.tiles(e.code)) {
      final i = [
        for (var i = 0; i < e.bank.length; i++)
          if (!used.contains(i) && e.bank[i].text == tile.text) i,
      ].first;
      used.add(i);
      await tapAndSettle(t, key('tile-$i'));
      if (!right) break;
    }
  } else if (type.evaluate().isNotEmpty) {
    final e = t.widget<TypeView>(type).exercise;
    await t.enterText(key('type-answer'), right ? e.answer : 'x');
    await settle(t);
  } else if (match.evaluate().isNotEmpty) {
    final e = t.widget<MatchView>(match).exercise;
    if (!right) {
      await tapAndSettle(t, key('left-0'));
      await tapAndSettle(t, key('right-${(e.pairs[0] + 1) % e.right.length}'));
    }
    for (final (l, r) in e.pairs.indexed) {
      await tapAndSettle(t, key('left-$l'));
      await tapAndSettle(t, key('right-$r'));
    }
    return;
  }
  if (find.byType(IntroView).evaluate().isEmpty) {
    await tapAndSettle(t, find.text(tr('Check')));
  }
}

Future<void> play(WidgetTester t, {int mistakes = 0}) async {
  var wrong = 0;
  for (var step = 0; step < 60; step++) {
    if (find.text(tr('Check')).evaluate().isEmpty &&
        find.byType(IntroView).evaluate().isEmpty &&
        find.byType(MatchView).evaluate().isEmpty) {
      return;
    }
    final intro = find.byType(IntroView).evaluate().isNotEmpty;
    final right = intro || wrong == mistakes;
    if (!right) wrong++;
    await answer(t, right: right);
    if (!intro) {
      expect(
        find.text(tr('Correct!')),
        right ? findsOneWidget : findsNothing,
        reason: 'step $step',
      );
    }
    await tapAndSettle(t, find.text(tr('Continue')));
  }
  fail('The lesson did not end.');
}

void main() {
  final course = realCourse();

  // The real font: the test one is far wider than any phone's.
  setUpAll(() {
    final font = File('assets/Inter.ttf').readAsBytesSync();
    return (FontLoader(
      'Inter',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  test('the real course gives fair exercises in every pair of languages', () {
    expect(course.units.length, 18);
    final problems = <String>[];
    var blanks = 0, built = 0;
    for (final code in Course.languages.keys) {
      for (final meanings in Course.languages.keys) {
        if (meanings == code) continue;
        for (final unit in course.units) {
          for (var n = 1; n <= lessonsPerUnit; n++) {
            final where = '$code from $meanings: ${unit.id} $n';
            final exercises = buildLesson(
              unit,
              n,
              code: code,
              meanings: meanings,
              random: Random(n),
            );
            built++;
            if (exercises.length < 8 || exercises.length > 16) {
              problems.add('$where has ${exercises.length} exercises');
            }
            for (final e in exercises) {
              switch (e) {
                case IntroExercise():
                  if (e.words.length != 5) problems.add('$where: intro');
                case ChoiceExercise():
                  final texts = [for (final o in e.options) o.text];
                  if (texts.length != 4 || texts.toSet().length != 4) {
                    problems.add('$where: options $texts');
                  }
                  if (texts[e.answer] == e.prompt) {
                    problems.add('$where: ${e.prompt} gives itself away');
                  }
                  if (e.prompt.contains('____')) blanks++;
                case TypeExercise():
                  if (!e.accepts(' ${e.answer.toUpperCase()} ') ||
                      e.accepts('${e.answer}x')) {
                    problems.add('$where: typing ${e.answer}');
                  }
                case MatchExercise():
                  if (e.left.toSet().length != 5 ||
                      e.right.toSet().length != 5 ||
                      e.pairs.toSet().length != 5) {
                    problems.add('$where: pairs ${e.left} ${e.right}');
                  }
                case OrderExercise():
                  final tiles = [
                    for (final t in e.sentence.tiles(code)) t.text,
                  ];
                  final bank = [for (final t in e.bank) t.text];
                  for (final t in tiles) {
                    if (!bank.remove(t)) problems.add('$where: no tile $t');
                  }
                  if (!e.accepts(tiles) ||
                      e.accepts([...tiles, 'x']) ||
                      e.accepts(tiles.reversed.toList())) {
                    problems.add('$where: order $tiles');
                  }
              }
            }
          }
        }
      }
    }
    expect(problems, isEmpty);
    expect(built, 12 * 72);
    expect(blanks, greaterThan(built), reason: 'most sentences have a blank');
  });

  test('sentences are written as each language writes them', () {
    final numbers = course.units[1].sentences[2];
    expect(numbers.text('en'), 'There are five people in my family.');
    expect(numbers.text('zh'), '我家有五口人。');
    expect(
      numbers.accepts('ms', 'dalam keluarga saya ada lima orang'.split(' ')),
      true,
    );
    final greetings = course.units.first.sentences;
    expect(greetings[1].text('zh'), '你叫什么名字？');
    expect(greetings[3].text('en'), 'Sorry, I am late for class.');
    expect(greetings[3].text('zh'), '对不起，我上课迟到了。');
    // Tiles have no punctuation, and neither does an accepted answer.
    expect(greetings[3].tiles('zh').first, (text: '对不起', reading: 'duìbuqǐ'));
    expect(
      greetings[3].accepts('en', 'sorry I am late for class'.split(' ')),
      true,
    );
    // A word of the sentence is never offered as a wrong tile.
    final family = course.units[3];
    final mother = family.words[1];
    expect(mother.term('ja'), 'お母さん');
    expect(family.sentences.first.find('ja', mother), null);
    expect(family.sentences.first.mentions(mother), true);
  });

  test('words that look the same are asked by their reading', () {
    final numbers = course.units[1];
    for (final e in buildLesson(
      numbers,
      1,
      code: 'ja',
      meanings: 'zh',
      random: Random(1),
    ).whereType<ChoiceExercise>()) {
      final texts = [e.prompt, for (final o in e.options) o.text];
      expect(texts.any((t) => RegExp('[a-zō]').hasMatch(t)), true);
      expect(e.options.map((o) => o.text), isNot(contains(e.prompt)));
    }
  });

  test('lessons and levels open in order, like on the server', () {
    final done = <String, int>{};
    bool open(String unit, int n, [String own = 'beginner']) =>
        course.open(done, own, 'ja', unit, n);
    expect(open('greetings', 1), true);
    expect(open('greetings', 2), false);
    expect(open('routine', 1), false);
    expect(open('greetings', 4, 'intermediate'), true);
    expect(open('routine', 1, 'intermediate'), true);
    expect(open('work', 1, 'intermediate'), false);
    for (final unit in course.level('beginner')) {
      expect(open(unit.id, 1), true, reason: unit.id);
      for (var n = 1; n <= 4; n++) {
        done[Course.key('ja', unit.id, n)] = 1;
      }
    }
    expect(open('routine', 1), true);
    expect(open('routine', 2), false);
    expect(course.levelDone(done, 'ja', 'beginner'), true);
    expect(course.currentLevel(done, 'beginner', 'ja'), 'intermediate');
    expect(course.currentLevel(done, 'beginner', 'ms'), 'beginner');
  });

  test('a wrong answer comes back until it is right', () {
    final run = LessonRun(
      buildLesson(
        course.units.first,
        1,
        code: 'ms',
        meanings: 'en',
        random: Random(3),
      ),
    );
    run.answer(true); // the new words
    final missed = run.current!;
    run.answer(false);
    final progress = run.progress;
    while (run.current != missed) {
      run.answer(true);
    }
    expect(run.progress, greaterThan(progress));
    expect(run.progress, lessThan(1));
    run.answer(false);
    expect(run.current, missed);
    run.answer(true);
    expect((run.current, run.mistakes, run.progress), (null, 2, 1));
    expect([0, 1, 2, 3].map(starsFor), [3, 2, 2, 1]);
  });

  test('meanings follow the profile until the learner chooses', () async {
    SharedPreferences.setMockInitialValues({});
    final book = LearnCubit(FakeLearnRepository(), learner());
    await book.sync();
    expect(book.meanings, 'en');
    await book.showMeaningsIn('zh');
    expect(book.meanings, 'zh');
    await book.close();
    final later = LearnCubit(FakeLearnRepository(), learner());
    await later.sync();
    expect(later.meanings, 'zh');
    await later.close();
  });

  testWidgets('a beginner takes the first lesson, with one mistake', (t) async {
    final repo = await pumpLearn(t);
    expect(find.text('Daily quests'), findsOneWidget);
    expect(find.text('0/3'), findsOneWidget);

    // The second lesson waits for the first.
    await tapAndSettle(t, key('lesson-food-2'));
    final locked = find.text('Finish the lesson before this one first');
    expect(locked, findsOneWidget);
    await t.tap(locked);
    await settle(t);
    expect(find.byType(IntroView), findsNothing);
    await t.tapAt(const Offset(195, 60));
    await settle(t);

    await tapAndSettle(t, key('lesson-food-1'));
    await tapAndSettle(t, find.text('Start · +10 XP'));
    expect(find.text('New words'), findsOneWidget);
    expect(find.text('gohan'), findsOneWidget);
    await play(t, mistakes: 1);

    expect(find.text('Well done!'), findsOneWidget);
    expect(find.text('+10 XP'), findsOneWidget);
    expect(repo.attempts.single['lesson'], 'ja:food:1');
    expect(repo.attempts.single['mistakes'], 1);
    await tapAndSettle(t, find.text('Continue'));

    // The path and the quests know about it. Course words have to be said.
    expect(find.text('Start · Words 2'), findsOneWidget);
    expect(find.text('10/30'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    await tapAndSettle(t, find.text('Vocabulary'));
    // One level at a time, as in Missions.
    expect(find.text('0 of 4 words said'), findsOneWidget);
    await tapAndSettle(t, find.text('Food'));
    await tapAndSettle(t, find.byTooltip('Keep in My words'));
    expect(find.text('My words (1)'), findsOneWidget);
    expect(repo.data['words'].single['source'], 'Food');
    await t.enterText(find.byType(TextField), 'tama');
    await settle(t);
    expect(find.textContaining('tamago', findRichText: true), findsOneWidget);
    expect(find.textContaining('gohan', findRichText: true), findsNothing);
  });

  testWidgets('finishing a level opens the next one', (t) async {
    final repo = FakeLearnRepository();
    repo.data['lessons'] = {for (var n = 1; n < 4; n++) 'ja:food:$n': 3};
    await pumpLearn(t, repo: repo);
    await tapAndSettle(t, key('level-intermediate'));
    expect(find.textContaining('Finish every Beginner lesson'), findsOneWidget);
    expect(find.text('Planning a Trip'), findsOneWidget);
    await tapAndSettle(t, key('level-beginner'));
    await tapAndSettle(t, key('lesson-food-4'));
    await tapAndSettle(t, find.text('Start · +20 XP'));
    await play(t);
    expect(find.text('Beginner complete!'), findsOneWidget);
    expect(find.text('Intermediate is open now.'), findsOneWidget);
    expect(find.text('+25 XP'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));
    await tapAndSettle(t, key('level-intermediate'));
    expect(find.text('Start · Words 1'), findsOneWidget);

    // This level hides the readings and asks for them instead.
    await tapAndSettle(t, key('lesson-travel-1'));
    await tapAndSettle(t, find.text('Start · +10 XP'));
    await play(t);
    expect(find.text('Perfect!'), findsOneWidget);
  });

  testWidgets('only the unit being worked on is unfolded', (t) async {
    final repo = FakeLearnRepository();
    await pumpLearn(t, repo: repo);
    await tapAndSettle(t, key('unit-food'));
    expect(key('lesson-food-1'), findsNothing);
    await tapAndSettle(t, key('unit-food'));
    expect(key('lesson-food-1'), findsOneWidget);

    // Two units in a level: the second waits, folded, until the first is done.
    final course = realCourse();
    final beginner = course.level('beginner');
    await t.pumpWidget(const SizedBox());
    final real = _RealCourse();
    await pumpLearn(t, repo: real);
    expect(key('unit-${beginner[1].id}'), findsOneWidget);
    expect(key('lesson-${beginner[0].id}-1'), findsOneWidget);
    expect(key('lesson-${beginner[1].id}-1'), findsNothing);
    real.data['lessons'] = {
      for (var n = 1; n <= lessonsPerUnit; n++)
        Course.key('ja', beginner[0].id, n): 3,
    };
    await t.fling(find.text('Learn').first, const Offset(0, 500), 1500);
    await settle(t);
    await settle(t);
    expect(key('lesson-${beginner[0].id}-1'), findsNothing);
    expect(key('lesson-${beginner[1].id}-1'), findsOneWidget);
  });

  testWidgets('another language starts at its own level', (t) async {
    final two = learner().copyWithLearning([
      ...learner().learning,
      ...learner(learning: 'ms', level: 'intermediate').learning,
    ]);
    await pumpLearn(t, profile: two);
    await tapAndSettle(t, key('level-advanced'));
    // Chosen on Progress, not here.
    await tapAndSettle(t, key('tab-Progress'));
    await tapAndSettle(t, find.text('Malay'));
    await tapAndSettle(t, key('tab-Learn'));
    expect(find.text('Start · Words 1'), findsOneWidget);
    expect(key('lesson-travel-1'), findsOneWidget);
    await tapAndSettle(t, find.byType(DropdownButton<LanguageSkill>));
    await tapAndSettle(t, find.text('Japanese').last);
    expect(key('lesson-food-1'), findsOneWidget);
  });

  testWidgets('finished missions come last, with a tick', (t) async {
    final repo = FakeLearnRepository();
    repo.data['done'] = ['ja:food:0', 'ja:food:1', 'ja:food:2'];
    await pumpLearn(t, repo: repo);
    double top(String title) => t.getTopLeft(find.text(title)).dy;
    expect(
      top('Ordering Food at a Restaurant'),
      greaterThan(top('Weekend Plans')),
    );
    expect(find.text('Beginner · 10 min · Completed'), findsOneWidget);
  });

  testWidgets('Malay words are typed from the intermediate level', (t) async {
    await pumpLearn(
      t,
      profile: learner(learning: 'ms', level: 'intermediate'),
    );
    await tapAndSettle(t, key('lesson-travel-1'));
    await tapAndSettle(t, find.text('Start · +10 XP'));
    var typed = false;
    for (var i = 0; i < 20 && !typed; i++) {
      typed = find.byType(TypeView).evaluate().isNotEmpty;
      await answer(t, right: !typed);
      if (typed) expect(find.text('The right answer is:'), findsOneWidget);
      await tapAndSettle(t, find.text('Continue'));
    }
    expect(typed, true);
  });

  testWidgets('a lesson that could not be saved is sent again once', (t) async {
    final repo = await pumpLearn(t);
    await tapAndSettle(t, key('lesson-food-1'));
    await tapAndSettle(t, find.text('Start · +10 XP'));
    repo.fail = true;
    await play(t);
    expect(find.textContaining('not saved yet. Offline'), findsOneWidget);
    repo.fail = false;
    await tapAndSettle(t, find.text('Try again'));
    expect(find.text('+15 XP'), findsOneWidget);
    expect(repo.attempts.length, 2);
    expect(repo.attempts[0]['attempt'], repo.attempts[1]['attempt']);
  });

  testWidgets('leaving a lesson asks first and saves nothing', (t) async {
    final repo = await pumpLearn(t);
    await tapAndSettle(t, key('lesson-food-1'));
    await tapAndSettle(t, find.text('Start · +10 XP'));
    await tapAndSettle(t, find.byTooltip('Leave lesson'));
    await tapAndSettle(t, find.text('Keep going'));
    expect(find.byType(IntroView), findsOneWidget);
    await tapAndSettle(t, find.byTooltip('Leave lesson'));
    await tapAndSettle(t, find.text('Leave'));
    expect(find.text('Daily quests'), findsOneWidget);
    expect(repo.attempts, isEmpty);
  });

  testWidgets('other languages keep their missions and saved words', (t) async {
    await pumpLearn(t, profile: learner(learning: 'ko'));
    expect(
      find.textContaining('There are none for Korean yet'),
      findsOneWidget,
    );
    expect(find.text('Daily quests'), findsNothing);
    expect(find.text('Ordering Food at a Restaurant'), findsOneWidget);
    expect(find.text('Planning a Trip'), findsOneWidget);
    await tapAndSettle(t, find.text('Vocabulary'));
    expect(find.text('Course words'), findsNothing);
    expect(find.byTooltip('Add word'), findsOneWidget);
  });

  testWidgets('everything fits a small phone with large text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpLearn(t, size: const Size(320, 568));
    await tapAndSettle(t, key('level-advanced'));
    await tapAndSettle(t, key('level-beginner'));
    await tapAndSettle(t, key('lesson-food-1'));
    await tapAndSettle(t, find.text('Start · +10 XP'));
    await play(t, mistakes: 3);
    expect(find.text('Lesson complete!'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));
    await tapAndSettle(t, find.text('Vocabulary'));
    await tapAndSettle(t, find.text('Food'));
    await tapAndSettle(t, find.textContaining('My words'));
  });

  testWidgets('missions still work when the lessons cannot load', (t) async {
    final repo = FakeLearnRepository()..failCourse = true;
    await pumpLearn(t, repo: repo);
    expect(
      find.textContaining('could not be loaded. No lessons'),
      findsOneWidget,
    );
    expect(find.text('Ordering Food at a Restaurant'), findsOneWidget);
    repo.failCourse = false;
    await tapAndSettle(t, find.text('Retry'));
    expect(find.text('Daily quests'), findsOneWidget);
  });
}

/// The lessons that are really in the database.
class _RealCourse extends FakeLearnRepository {
  @override
  Future<LibraryData> course() async => realCourseJson();
}
