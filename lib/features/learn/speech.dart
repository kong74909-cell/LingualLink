import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../core/language/language.dart';

enum SpeechProblem {
  /// The member did not allow the microphone.
  permission,

  /// The phone has no speech recognition at all.
  missing,

  /// The phone cannot understand this language.
  language,
  network,

  /// The microphone or the service is in use, or failed for another reason.
  busy,
}

class SpeechException implements Exception {
  const SpeechException(this.problem);
  final SpeechProblem problem;

  /// What to tell the member. [language] is the name of the language.
  String message(String language) => switch (problem) {
    SpeechProblem.permission => tr(
      'Allow the microphone, so that the app can hear you.',
    ),
    SpeechProblem.missing => tr(
      'This phone has no speech recognition. Install or turn on "Speech Recognition & Synthesis" by Google, then try again.',
    ),
    SpeechProblem.language => tr(
      'This phone cannot understand {language} yet. Add the language in the settings of your phone\'s speech service.',
      {'language': language},
    ),
    SpeechProblem.network => tr(
      'Speech recognition needs the internet. Check your connection, then try again.',
    ),
    SpeechProblem.busy => tr(
      'The microphone is not ready. Wait a moment, then try again.',
    ),
  };

  @override
  String toString() => 'SpeechException($problem)';
}

/// Says words aloud and listens to the member. Languages are course codes
/// such as "ja".
abstract interface class Speech {
  /// Says [text]. False when the phone has no voice for the language.
  Future<bool> say(String text, String code, {bool slowly = false});

  /// Listens until the member stops speaking, and returns what the phone
  /// understood, best guess first; nothing when it heard no words.
  /// [onLevel] follows the loudness, from 0 to 1.
  Future<List<String>> listen(String code, {void Function(double)? onLevel});

  /// Ends listening early and uses what was heard so far.
  Future<void> finish();

  /// Stops talking and listening. A [listen] that was running hears nothing.
  Future<void> stop();
}

/// The phone's own speech service, which is Google's on most phones. The app
/// receives only text: no sound is stored or sent to LinguaLink.
class PhoneSpeech implements Speech {
  PhoneSpeech({@visibleForTesting SpeechToText? ears})
    : _ears = ears ?? SpeechToText();

  final _voice = FlutterTts();
  final SpeechToText _ears;

  static const _locales = {
    'en': 'en-US',
    'zh': 'zh-CN',
    'ms': 'ms-MY',
    'ja': 'ja-JP',
  };

  /// Set while listening.
  Completer<List<String>>? _answer;

  /// What was understood so far, in case no final answer comes.
  List<String> _soFar = const [];

  /// The microphone is on, so an end that is reported is the end of this
  /// recording and not of the one before.
  bool _started = false;
  Timer? _limit;

  @override
  Future<bool> say(String text, String code, {bool slowly = false}) async {
    await stop();
    try {
      if (await _voice.setLanguage(_locales[code]!) != 1) return false;
      // .5 is the normal speed.
      await _voice.setSpeechRate(slowly ? .22 : .45);
      return await _voice.speak(text) == 1;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<List<String>> listen(
    String code, {
    void Function(double)? onLevel,
  }) async {
    // The phone must not hear its own voice.
    await stop();
    final answer = _answer = Completer<List<String>>();
    _soFar = const [];
    _started = false;
    try {
      final allowed = await _ears.initialize(
        onError: _onError,
        onStatus: _onStatus,
        // Otherwise it asks for the Bluetooth permission as well.
        options: [SpeechToText.androidNoBluetooth],
      );
      if (!allowed) throw const SpeechException(SpeechProblem.permission);
      // Stopped while the phone was asking for permission.
      if (answer.isCompleted) return await answer.future;
      await _ears.listen(
        onResult: _onResult,
        // Android gives about -2 for silence and 10 for a loud voice.
        onSoundLevelChange: (db) => onLevel?.call((db / 10).clamp(0, 1)),
        listenOptions: SpeechListenOptions(
          localeId: _locales[code],
          // Made for a few words rather than for whole sentences.
          listenMode: ListenMode.search,
          listenFor: const Duration(seconds: 8),
        ),
      );
      // The service never takes this long, unless it stopped answering.
      _waitAtMost(const Duration(seconds: 14));
    } on PlatformException catch (e) {
      _fail(
        e.code == 'recognizerNotAvailable'
            ? SpeechProblem.missing
            : SpeechProblem.busy,
      );
    } on ListenFailedException {
      _fail(SpeechProblem.busy);
    } on SpeechException catch (e) {
      _fail(e.problem);
    }
    return answer.future;
  }

  @override
  Future<void> finish() => _ears.stop();

  @override
  Future<void> stop() async {
    final listening = _answer != null;
    _done(const []);
    try {
      await _voice.stop();
      if (listening) await _ears.cancel();
    } on PlatformException {
      // There was nothing to stop.
    }
  }

  void _onResult(SpeechRecognitionResult result) {
    final texts = [
      for (final words in result.alternates)
        if (words.recognizedWords.trim().isNotEmpty) words.recognizedWords,
    ];
    if (texts.isNotEmpty) _soFar = texts;
    if (result.finalResult) _done(_soFar);
  }

  void _onStatus(String status) {
    if (status == SpeechToText.listeningStatus) _started = true;
    // The microphone is off, but the answer may still be on its way. The
    // package does not report "done" when it heard only a part.
    if (_started && status != SpeechToText.listeningStatus) {
      _waitAtMost(const Duration(seconds: 5));
    }
  }

  void _onError(SpeechRecognitionError error) => switch (error.errorMsg) {
    'error_no_match' || 'error_speech_timeout' => _done(_soFar),
    'error_permission' => _fail(SpeechProblem.permission),
    'error_language_not_supported' ||
    'error_language_unavailable' => _fail(SpeechProblem.language),
    'error_network' ||
    'error_network_timeout' ||
    'error_server' ||
    'error_server_disconnected' => _fail(SpeechProblem.network),
    _ => _fail(SpeechProblem.busy),
  };

  void _waitAtMost(Duration time) {
    if (_answer == null) return;
    _limit?.cancel();
    _limit = Timer(time, () {
      _done(_soFar);
      unawaited(_ears.cancel());
    });
  }

  void _done(List<String> heard) {
    _limit?.cancel();
    final answer = _answer;
    _answer = null;
    if (answer != null && !answer.isCompleted) answer.complete(heard);
  }

  void _fail(SpeechProblem problem) {
    _limit?.cancel();
    final answer = _answer;
    _answer = null;
    if (answer != null && !answer.isCompleted) {
      answer.completeError(SpeechException(problem));
    }
  }
}
