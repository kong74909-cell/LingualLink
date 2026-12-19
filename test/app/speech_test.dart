import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/features/learn/speech.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// The phone's side of both packages: answers calls and sends what the
/// recogniser would send.
class _Phone {
  _Phone(this.t) {
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_ears, (call) async {
      calls.add(call.method);
      if (call.method == 'initialize' && missing) {
        throw PlatformException(code: 'recognizerNotAvailable');
      }
      if (call.method == 'listen') locale = (call.arguments as Map)['localeId'];
      return switch (call.method) {
        'initialize' => allowed,
        'listen' => true,
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(_voice, (call) async {
      calls.add(call.method);
      if (call.method == 'setLanguage') locale = call.arguments;
      if (call.method == 'setSpeechRate') rate = call.arguments as double;
      return call.method == 'setLanguage' ? (hasVoice ? 1 : 0) : 1;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_ears, null);
      messenger.setMockMethodCallHandler(_voice, null);
    });
  }
  static const _ears = MethodChannel('plugin.csdcorp.com/speech_to_text');
  static const _voice = MethodChannel('flutter_tts');

  final WidgetTester t;
  final calls = <String>[];
  bool allowed = true, missing = false, hasVoice = true;
  Object? locale;
  double rate = 0;

  Future<void> _send(String method, Object value) async {
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      _ears.name,
      _ears.codec.encodeMethodCall(MethodCall(method, value)),
      (_) {},
    );
    await t.pump();
  }

  Future<void> status(String value) => _send('notifyStatus', value);
  Future<void> level(double value) => _send('soundLevelChange', value);
  Future<void> error(String value) =>
      _send('notifyError', jsonEncode({'errorMsg': value, 'permanent': true}));
  Future<void> heard(List<String> texts, {bool last = true}) => _send(
    'textRecognition',
    jsonEncode({
      'alternates': [
        for (final text in texts) {'recognizedWords': text, 'confidence': .9},
      ],
      'resultType': last ? 2 : 0,
    }),
  );
}

void main() {
  late PhoneSpeech speech;
  // The package keeps one recogniser for the whole app; here each test has
  // its own.
  setUp(() => speech = PhoneSpeech(ears: SpeechToText.withMethodChannel()));

  /// Starts listening and gives the answer or the problem in [answers].
  Future<List<Object>> listen(
    WidgetTester t, {
    String code = 'ja',
    void Function(double)? onLevel,
  }) async {
    final answers = <Object>[];
    speech
        .listen(code, onLevel: onLevel)
        .then(
          answers.add,
          onError: (Object e) => answers.add((e as SpeechException).problem),
        );
    await t.pump(const Duration(milliseconds: 20));
    await t.pump(const Duration(milliseconds: 20));
    return answers;
  }

  testWidgets('no recogniser and no permission are told apart', (t) async {
    final phone = _Phone(t)..missing = true;
    expect(await listen(t), [SpeechProblem.missing]);
    phone
      ..missing = false
      ..allowed = false;
    expect(await listen(t), [SpeechProblem.permission]);
  });

  testWidgets('listening returns every guess, in the right language', (
    t,
  ) async {
    final phone = _Phone(t);
    final levels = <double>[];
    final answers = await listen(t, onLevel: levels.add);
    expect(phone.locale, 'ja-JP');
    await phone.status('listening');
    await phone.level(5);
    await phone.level(-2);
    await phone.level(30);
    expect(levels, [.5, 0, 1]);
    await phone.heard(['たま'], last: false);
    expect(answers, isEmpty);
    await phone.heard(['卵', '玉子', ' ']);
    expect(answers, [
      ['卵', '玉子'],
    ]);
    await phone.status('done');
    await t.pump(const Duration(seconds: 20));
    expect(answers.length, 1);
  });

  testWidgets('silence is an answer, not a problem', (t) async {
    final phone = _Phone(t);
    final answers = await listen(t, code: 'ms');
    expect(phone.locale, 'ms-MY');
    await phone.status('listening');
    await phone.error('error_speech_timeout');
    expect(answers, [isEmpty]);
    await t.pump(const Duration(seconds: 20));
  });

  testWidgets('it never waits for ever', (t) async {
    final phone = _Phone(t);
    // The microphone went off and no answer came.
    var answers = await listen(t);
    await phone.status('listening');
    await phone.heard(['卵'], last: false);
    await phone.status('notListening');
    await phone.status('done');
    await t.pump(const Duration(seconds: 2));
    expect(answers, isEmpty);
    await t.pump(const Duration(seconds: 4));
    expect(answers, [
      ['卵'],
    ]);

    // The end of that recording does not end the next one.
    answers = await listen(t);
    await phone.status('notListening');
    await phone.status('done');
    await t.pump(const Duration(seconds: 6));
    expect(answers, isEmpty);
    // The service stopped answering altogether.
    await t.pump(const Duration(seconds: 15));
    expect(answers, [isEmpty]);
  });

  testWidgets('errors say what the member can do', (t) async {
    final phone = _Phone(t);
    for (final (error, problem) in [
      ('error_network', SpeechProblem.network),
      ('error_server', SpeechProblem.network),
      ('error_language_unavailable', SpeechProblem.language),
      ('error_permission', SpeechProblem.permission),
      ('error_busy', SpeechProblem.busy),
      ('error_something_new', SpeechProblem.busy),
    ]) {
      final answers = await listen(t);
      await phone.status('listening');
      await phone.error(error);
      expect(answers, [problem], reason: error);
      await t.pump(const Duration(seconds: 20));
    }
  });

  testWidgets('the voice stops the microphone and speaks slowly on request', (
    t,
  ) async {
    final phone = _Phone(t);
    final answers = await listen(t);
    await phone.status('listening');
    expect(await speech.say('卵', 'ja'), true);
    expect(answers, [isEmpty]);
    expect(phone.calls, containsAllInOrder(['listen', 'cancel', 'speak']));
    final normal = phone.rate;
    await speech.say('telur', 'ms', slowly: true);
    expect(phone.rate, lessThan(normal));
    expect(phone.locale, 'ms-MY');

    phone
      ..hasVoice = false
      ..calls.clear();
    expect(await speech.say('telur', 'ms'), false);
    expect(phone.calls, isNot(contains('speak')));
    await t.pump(const Duration(seconds: 20));
  });
}
