import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import 'course.dart';
import 'learn_cubit.dart';
import 'offline_banner.dart';
import 'pronunciation.dart';
import 'speech.dart';

/// Opens pronunciation practice for [words] of a unit, or for the whole unit:
/// first the words that were not said yet, or all of them once they were.
void openSpeaking(
  BuildContext context,
  CourseUnit unit, [
  List<CourseWord>? words,
]) {
  final book = context.read<LearnCubit>();
  final left = unit.words.where((w) => !book.said(unit, w)).toList();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => BlocProvider.value(
        value: book,
        child: SpeakPage(
          unit: unit,
          words: words ?? (left.isEmpty ? unit.words : left),
        ),
      ),
    ),
  );
}

/// What the member is doing with the word on the page.
enum _Step { ready, listening, right, wrong }

/// Pronunciation practice: hear a word, then say it. Only a word that the
/// phone understood counts as done.
class SpeakPage extends StatefulWidget {
  const SpeakPage({super.key, required this.unit, required this.words});
  final CourseUnit unit;
  final List<CourseWord> words;

  @override
  State<SpeakPage> createState() => _SpeakPageState();
}

class _SpeakPageState extends State<SpeakPage> {
  late final Speech _speech = context.read<Speech>();
  late final LearnCubit _book = context.read<LearnCubit>();
  late final String _code = _book.target.code, _meanings = _book.meanings;

  late List<CourseWord> _words = widget.words;
  final _said = <CourseWord>{};
  int _index = 0;
  _Step _step = _Step.ready;

  /// What the phone understood when it was not the word.
  String _heard = '';
  double _level = 0;
  bool _noVoice = false;
  SpeechException? _problem;

  bool get _finished => _index >= _words.length;
  CourseWord get _word => _words[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _say());
  }

  @override
  void dispose() {
    unawaited(_speech.stop());
    super.dispose();
  }

  Future<void> _say({bool slowly = false}) async {
    if (!mounted || _finished) return;
    if (_step == _Step.listening) setState(() => _step = _Step.ready);
    final word = _word;
    final spoken = await _speech.say(
      toSayAloud(word, _code),
      _code,
      slowly: slowly,
    );
    if (mounted && _noVoice == spoken) setState(() => _noVoice = !spoken);
  }

  Future<void> _listen() async {
    if (_step == _Step.listening) return _speech.finish();
    final word = _word;
    setState(() {
      _step = _Step.listening;
      _problem = null;
      _level = 0;
    });
    List<String> heard = const [];
    SpeechException? problem;
    try {
      heard = await _speech.listen(
        _code,
        onLevel: (level) {
          if (mounted && _step == _Step.listening) {
            setState(() => _level = level);
          }
        },
      );
    } on SpeechException catch (e) {
      problem = e;
    }
    // Meanwhile the member may have left, skipped or played the word again.
    if (!mounted || _step != _Step.listening || _word != word) return;
    final right = saidCorrectly(word, _code, heard);
    if (problem == null) {
      right ? HapticFeedback.lightImpact() : HapticFeedback.heavyImpact();
    }
    setState(() {
      _problem = problem;
      _heard = heard.firstOrNull ?? '';
      _step = problem != null
          ? _Step.ready
          : right
          ? _Step.right
          : _Step.wrong;
      if (right) _said.add(word);
    });
  }

  void _next() {
    unawaited(_speech.stop());
    setState(() {
      _index++;
      _step = _Step.ready;
      _problem = null;
    });
    if (!_finished) _say();
  }

  /// Words that were said are never lost: leaving shows and saves them.
  void _leave() {
    unawaited(_speech.stop());
    if (_said.isEmpty) return Navigator.pop(context);
    setState(() => _index = _words.length);
  }

  void _again(List<CourseWord> left) {
    setState(() {
      _words = left;
      _said.clear();
      _index = 0;
      _step = _Step.ready;
    });
    _say();
  }

  @override
  Widget build(BuildContext context) {
    if (_finished) {
      return _Result(
        unit: widget.unit,
        code: _code,
        said: [
          for (final w in _words)
            if (_said.contains(w)) w,
        ],
        left: [
          for (final w in _words)
            if (!_said.contains(w)) w,
        ],
        onAgain: _again,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final right = _step == _Step.right;
    final progress = _index / _words.length;
    return PopScope(
      canPop: _said.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 22, 6),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: tr('Leave practice'),
                      onPressed: _leave,
                      icon: const Icon(Icons.close),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(end: progress),
                          duration: const Duration(milliseconds: 250),
                          builder: (_, value, _) => LinearProgressIndicator(
                            value: value,
                            minHeight: 12,
                            color: Palette.lime,
                            backgroundColor: scheme.surfaceContainerHighest,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${_index + 1}/${_words.length}',
                      semanticsLabel: tr('Word {n} of {total}', {
                        'n': _index + 1,
                        'total': _words.length,
                      }),
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: PageBody(
                    padding: const EdgeInsets.fromLTRB(22, 10, 22, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          tr('Say it in {language}', {
                            'language': tr(_book.target.name),
                          }),
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 16),
                        _wordCard(scheme),
                        const SizedBox(height: 16),
                        _feedback(scheme),
                      ],
                    ),
                  ),
                ),
              ),
              PageBody(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 12),
                child: Column(
                  children: right
                      ? [PrimaryButton(label: tr('Continue'), onPressed: _next)]
                      : [
                          _Microphone(
                            listening: _step == _Step.listening,
                            level: _level,
                            onTap: _listen,
                          ),
                          TextButton(
                            onPressed: _next,
                            child: Text(tr('Skip for now')),
                          ),
                        ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wordCard(ColorScheme scheme) {
    final reading = _word.reading(_code);
    final muted = TextStyle(fontSize: 16, color: scheme.onSurfaceVariant);
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: Column(
        children: [
          ExcludeSemantics(
            child: Text(_word.emoji, style: const TextStyle(fontSize: 44)),
          ),
          const SizedBox(height: 6),
          Text(
            _word.term(_code),
            textAlign: TextAlign.center,
            style: inLanguage(
              _code,
              const TextStyle(fontSize: 32, fontWeight: FontWeight.w700),
            ),
          ),
          if (reading.isNotEmpty)
            Text(reading, textAlign: TextAlign.center, style: muted),
          const SizedBox(height: 4),
          Text(
            _word.term(_meanings),
            textAlign: TextAlign.center,
            style: inLanguage(_meanings, muted),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _say,
                icon: const Icon(Icons.volume_up_rounded, size: 20),
                label: Text(tr('Listen')),
              ),
              OutlinedButton.icon(
                onPressed: () => _say(slowly: true),
                icon: const Icon(Icons.slow_motion_video_rounded, size: 20),
                label: Text(tr('Slowly')),
              ),
            ],
          ),
          if (_noVoice) ...[
            const SizedBox(height: 10),
            Text(
              tr(
                'This phone has no voice for {language}. You can still say the word.',
                {'language': tr(_book.target.name)},
              ),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _feedback(ColorScheme scheme) {
    final problem = _problem;
    if (problem != null) {
      return ErrorBanner(
        problem.message(tr(_book.target.name)),
        action: problem.problem == SpeechProblem.permission
            ? TextButton(
                onPressed: () =>
                    const MethodChannel('lingual_link/app_settings')
                        .invokeMethod<void>('open')
                        .catchError((Object _) {}),
                child: Text(tr('Open settings')),
              )
            : null,
      );
    }
    final (icon, color, title, hint) = switch (_step) {
      _Step.ready => (
        null,
        scheme.onSurface,
        tr('Tap the microphone, then say the word.'),
        null,
      ),
      _Step.listening => (
        null,
        scheme.tertiary,
        tr('Listening… say the word now.'),
        null,
      ),
      _Step.right => (
        Icons.check_circle,
        scheme.tertiary,
        tr('Well said!'),
        null,
      ),
      _Step.wrong when _heard.isEmpty => (
        Icons.hearing_disabled_rounded,
        scheme.error,
        tr('No words heard'),
        tr('Try again, a little louder and closer to the phone.'),
      ),
      _Step.wrong => (
        Icons.cancel,
        scheme.error,
        tr('It sounded like “{text}”', {'text': _heard}),
        tr('Listen to the word once more, then try again.'),
      ),
    };
    return Semantics(
      liveRegion: true,
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, color: color, size: 24),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: inLanguage(
                    _step == _Step.wrong ? _code : '',
                    TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (hint != null) ...[
            const SizedBox(height: 4),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

/// The large round microphone button. Its ring grows with the voice.
class _Microphone extends StatelessWidget {
  const _Microphone({
    required this.listening,
    required this.level,
    required this.onTap,
  });
  final bool listening;
  final double level;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = listening ? Palette.lime : scheme.secondary;
    return Semantics(
      button: true,
      label: listening ? tr('Stop listening') : tr('Say the word'),
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox.square(
        dimension: 104,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: listening ? 80 + 24 * level : 80,
            height: listening ? 80 + 24 * level : 80,
            padding: EdgeInsets.all(listening ? 12 * level : 0),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: .3),
            ),
            child: Material(
              key: const ValueKey('microphone'),
              color: color,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Icon(
                  listening ? Icons.stop_rounded : Icons.mic_rounded,
                  size: 38,
                  color: listening ? Palette.ink : scheme.onSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Saves the words that were said and shows which ones are left.
class _Result extends StatefulWidget {
  const _Result({
    required this.unit,
    required this.code,
    required this.said,
    required this.left,
    required this.onAgain,
  });
  final CourseUnit unit;
  final String code;
  final List<CourseWord> said, left;
  final void Function(List<CourseWord> left) onAgain;

  @override
  State<_Result> createState() => _ResultState();
}

class _ResultState extends State<_Result> {
  late final LearnCubit _book = context.read<LearnCubit>();
  late final int _xpBefore;
  late bool _saving = widget.said.isNotEmpty;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _xpBefore = _book.xp[widget.code] ?? 0;
    if (_saving) _save();
  }

  Future<void> _save() async {
    if (!_saving) setState(() => _saving = true);
    // Never during a build, and after any change that is still on its way.
    do {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    } while (_book.busy);
    final saved = await _book.speak(widget.code, widget.unit, widget.said);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saved = saved;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final said = widget.said.length, left = widget.left;
    final unsaved = said > 0 && !_saved;
    final earned = (_book.xp[widget.code] ?? 0) - _xpBefore;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  child: PageBody(
                    child: Column(
                      children: [
                        PipWithBubble(
                          bubble: SpeechBubble(
                            title: left.isEmpty
                                ? tr('Well said!')
                                : said == 0
                                ? tr('Nothing said yet')
                                : tr('Good practice!'),
                            subtitle: left.isEmpty
                                ? tr('You said every word.')
                                : tr('The other words wait for you here.'),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          tr('{done} of {total} words said', {
                            'done': said,
                            'total': said + left.length,
                          }),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr(widget.unit.title),
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        if (_saved && earned > 0) ...[
                          const SizedBox(height: 8),
                          Text(
                            '+$earned XP',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              color: scheme.tertiary,
                            ),
                          ),
                        ],
                        if (said > 0 && _saved) const SavedOnPhone(),
                        if (unsaved && !_saving) ...[
                          const SizedBox(height: 16),
                          ErrorBanner(
                            tr('These words are not saved yet. {error}', {
                              'error': _book.error ?? tr('Please try again.'),
                            }),
                          ),
                        ],
                        if (left.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final word in left)
                                Pill('${word.emoji} ${word.term(widget.code)}'),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            PageBody(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
              child: Column(
                children: [
                  PrimaryButton(
                    label: unsaved ? tr('Try again') : tr('Continue'),
                    loading: _saving,
                    onPressed: unsaved ? _save : () => Navigator.pop(context),
                  ),
                  if (unsaved && !_saving)
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(tr('Leave without saving')),
                    )
                  else if (left.isNotEmpty && !_saving)
                    TextButton(
                      onPressed: () => widget.onAgain(left),
                      child: Text(tr('Practise the other words')),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
