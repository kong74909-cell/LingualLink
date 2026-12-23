import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/features/learn/speak_page.dart';
import 'package:lingual_link/features/learn/speech.dart';

import 'course_test.dart' show key, learner, pumpLearn;
import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;

/// What the phone hears for each word of the Food unit.
const food = ['水', 'ご飯', 'パン', '卵'];

void main() {
  late FakeSpeech speech;
  setUp(() => speech = FakeSpeech());

  // The real font: the test one is far wider than any phone's.
  setUpAll(() {
    final font = File('assets/Inter.ttf').readAsBytesSync();
    return (FontLoader(
      'Inter',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  Future<FakeLearnRepository> openWords(
    WidgetTester t, {
    Size size = const Size(390, 844),
  }) async {
    final repo = await pumpLearn(t, speech: speech, size: size);
    await tapAndSettle(t, find.text('Vocabulary'));
    return repo;
  }

  Future<FakeLearnRepository> openFood(WidgetTester t) async {
    final repo = await openWords(t);
    await tapAndSettle(t, key('speak-food'));
    expect(find.byType(SpeakPage), findsOneWidget);
    return repo;
  }

  Future<void> say(WidgetTester t, Object heard) async {
    speech.hears.add(heard);
    await tapAndSettle(t, key('microphone'));
  }

  testWidgets('a word is done only by saying it, and Progress follows', (
    t,
  ) async {
    final repo = await openFood(t);
    // The word is played first, and again on request.
    expect(speech.said.single, (text: '水', code: 'ja', slowly: false));
    await tapAndSettle(t, find.text('Slowly'));
    expect(speech.said.last, (text: '水', code: 'ja', slowly: true));
    expect(find.text('1/4'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);

    await say(t, <String>[]);
    expect(find.text('No words heard'), findsOneWidget);
    await say(t, ['お茶', '茶']);
    expect(find.text('It sounded like “お茶”'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
    await say(t, ['見ず', '水']);
    expect(find.text('Well said!'), findsOneWidget);
    expect(key('microphone'), findsNothing);
    await tapAndSettle(t, find.text('Continue'));

    expect(speech.said.last.text, 'ご飯');
    await tapAndSettle(t, find.text('Skip for now'));
    for (final word in food.skip(2)) {
      await say(t, [word]);
      await tapAndSettle(t, find.text('Continue'));
    }
    expect(find.text('3 of 4 words said'), findsOneWidget);
    expect(find.text('+3 XP'), findsOneWidget);
    expect(repo.data['spoken'], {
      'ja:food': ['水', 'パン', '卵'],
    });

    // The word that was skipped comes back.
    await tapAndSettle(t, find.text('Practise the other words'));
    expect(speech.said.last.text, 'ご飯');
    expect(find.text('1/1'), findsOneWidget);
    await say(t, ['ごはん']);
    await tapAndSettle(t, find.text('Continue'));
    expect(find.text('You said every word.'), findsOneWidget);
    expect(find.text('+1 XP'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));

    expect(find.text('4 of 4 words said'), findsOneWidget);
    await tapAndSettle(t, find.text('Food'));
    expect(find.bySemanticsLabel(RegExp('Said correctly')), findsNWidgets(4));

    await tapAndSettle(t, key('tab-Progress'));
    expect(find.text('Words said'), findsOneWidget);
    expect(find.text('4/8'), findsOneWidget);
    expect(find.text('0/4'), findsOneWidget);
    expect(find.text('4 XP · 0 words saved'), findsOneWidget);
    await tapAndSettle(t, find.text('XP'));
    expect(find.text('4 XP'), findsOneWidget);
    expect(find.text('1-day streak'), findsOneWidget);
  });

  testWidgets('the next words start with one tap', (t) async {
    await openWords(t);
    // The language of the meanings can be changed here too.
    expect(find.byTooltip('Language of the meanings'), findsOneWidget);
    await tapAndSettle(t, key('speak-next'));
    expect(find.byType(SpeakPage), findsOneWidget);
    expect(speech.said.single.text, '水');
  });

  testWidgets('one word can be practised from the list', (t) async {
    final repo = await openWords(t);
    await tapAndSettle(t, find.text('Food'));
    await tapAndSettle(t, find.byTooltip('Practise saying 卵'));
    expect(speech.said.single.text, '卵');
    expect(find.text('1/1'), findsOneWidget);
    await say(t, ['たまご']);
    await tapAndSettle(t, find.text('Continue'));
    expect(repo.data['spoken'], {
      'ja:food': ['卵'],
    });
  });

  testWidgets('leaving keeps the words that were said', (t) async {
    final repo = await openFood(t);
    await say(t, ['水']);
    await tapAndSettle(t, find.byTooltip('Leave practice'));
    expect(find.text('1 of 4 words said'), findsOneWidget);
    expect(repo.data['spoken'], {
      'ja:food': ['水'],
    });
    await tapAndSettle(t, find.text('Continue'));

    // The next practice starts with the words that are left.
    await tapAndSettle(t, key('speak-food'));
    expect(find.text('1/3'), findsOneWidget);
    // Nothing was said this time, so there is nothing to save or show.
    await tapAndSettle(t, find.byTooltip('Leave practice'));
    expect(find.byType(SpeakPage), findsNothing);
  });

  testWidgets('skipping every word saves nothing', (t) async {
    final repo = await openFood(t);
    for (var i = 0; i < 4; i++) {
      await tapAndSettle(t, find.text('Skip for now'));
    }
    expect(find.text('Nothing said yet'), findsOneWidget);
    expect(find.text('0 of 4 words said'), findsOneWidget);
    expect(repo.data.containsKey('spoken'), false);
  });

  testWidgets('words that could not be saved are sent again', (t) async {
    final repo = await openFood(t);
    await say(t, ['水']);
    repo.fail = true;
    await tapAndSettle(t, find.byTooltip('Leave practice'));
    expect(find.textContaining('not saved yet. Offline'), findsOneWidget);
    repo.fail = false;
    await tapAndSettle(t, find.text('Try again'));
    expect(find.text('+1 XP'), findsOneWidget);
    expect(repo.data['xp'], {'ja': 1});
  });

  testWidgets('the microphone can be stopped, and other buttons end it', (
    t,
  ) async {
    await openFood(t);
    speech
      ..hold = Completer()
      ..hears.add(['水']);
    await tapAndSettle(t, key('microphone'));
    expect(find.text('Listening… say the word now.'), findsOneWidget);
    await tapAndSettle(t, key('microphone'));
    expect(speech.listens, 1);
    expect(find.text('Well said!'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));

    // What was heard for a skipped word does not count for the next one.
    speech
      ..hold = Completer()
      ..hears.add(['パン']);
    await tapAndSettle(t, key('microphone'));
    await tapAndSettle(t, find.text('Skip for now'));
    speech.hold!.complete();
    await settle(t);
    expect(find.text('3/4'), findsOneWidget);
    expect(find.text('Well said!'), findsNothing);
  });

  testWidgets('problems are explained and nothing counts', (t) async {
    speech.hasVoice = false;
    await openFood(t);
    expect(
      find.textContaining('This phone has no voice for Japanese.'),
      findsOneWidget,
    );
    for (final (problem, text) in [
      (SpeechProblem.permission, 'Allow the microphone'),
      (SpeechProblem.missing, 'has no speech recognition'),
      (SpeechProblem.language, 'cannot understand Japanese yet'),
      (SpeechProblem.network, 'needs the internet'),
      (SpeechProblem.busy, 'microphone is not ready'),
    ]) {
      await say(t, problem);
      expect(find.textContaining(text), findsOneWidget);
      expect(
        find.text('Open settings'),
        problem == SpeechProblem.permission ? findsOneWidget : findsNothing,
      );
      expect(find.text('Continue'), findsNothing);
    }
    // It still works afterwards.
    await say(t, ['水']);
    expect(find.text('Well said!'), findsOneWidget);
  });

  testWidgets('it fits a small phone with large text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    speech.hasVoice = false;
    await openWords(t, size: const Size(320, 568));
    await tapAndSettle(t, find.text('Food'));
    await tapAndSettle(t, key('speak-food'));
    await say(t, SpeechProblem.missing);
    await say(t, ['a much longer sentence than the word that was asked for']);
    await tapAndSettle(t, find.text('Skip for now'));
    await say(t, ['ご飯']);
    await tapAndSettle(t, find.byTooltip('Leave practice'));
    expect(find.text('1 of 4 words said'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));
    await tapAndSettle(t, key('tab-Progress'));
    await tapAndSettle(t, find.text('XP'));
  });

  testWidgets('a language without a course keeps its missions', (t) async {
    await pumpLearn(
      t,
      profile: learner(learning: 'ko'),
      speech: speech,
    );
    await tapAndSettle(t, key('tab-Progress'));
    expect(find.text('Mission objectives'), findsOneWidget);
    expect(find.text('Words said'), findsNothing);
    expect(find.text('0 words saved'), findsOneWidget);
  });

  testWidgets('without the course Progress shows numbers only', (t) async {
    final repo = FakeLearnRepository()..failCourse = true;
    repo.data['lessons'] = {'ja:food:1': 3, 'ms:food:1': 3};
    repo.data['spoken'] = {
      'ja:food': ['水', '卵'],
    };
    await pumpLearn(t, repo: repo, speech: speech);
    await tapAndSettle(t, key('tab-Progress'));
    // The tile counts both languages, the Japanese card only its own.
    expect(find.text('Lessons done'), findsNWidgets(2));
    expect(find.text('Words said'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
  });
}
