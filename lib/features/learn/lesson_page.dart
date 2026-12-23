import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../profile/data/models.dart';
import 'course.dart';
import 'course_path.dart';
import 'exercise_views.dart';
import 'learn_cubit.dart';
import 'offline_banner.dart';

void openLesson(BuildContext context, CourseUnit unit, int number) {
  final book = context.read<LearnCubit>();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => BlocProvider.value(
        value: book,
        child: LessonPage(unit: unit, number: number),
      ),
    ),
  );
}

/// A lesson: one exercise at a time, then the result.
class LessonPage extends StatefulWidget {
  const LessonPage({
    super.key,
    required this.unit,
    required this.number,
    this.random,
  });
  final CourseUnit unit;
  final int number;

  /// Set by tests to get the same exercises every time.
  final Random? random;

  @override
  State<LessonPage> createState() => _LessonPageState();
}

class _LessonPageState extends State<LessonPage> {
  late final Random _random = widget.random ?? Random();
  late final String _code, _meanings;
  late final LessonRun _run;

  /// Names this attempt, so that sending it twice cannot count it twice.
  late final String _attempt = [
    for (var i = 0; i < 20; i++)
      'abcdefghijklmnopqrstuvwxyz0123456789'[_random.nextInt(36)],
  ].join();

  /// Whether the answer given so far is right; null while there is none.
  bool? _answer;
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    final book = context.read<LearnCubit>();
    _code = book.target.code;
    _meanings = book.meanings;
    _run = LessonRun(
      buildLesson(
        widget.unit,
        widget.number,
        code: _code,
        meanings: _meanings,
        random: _random,
      ),
    );
  }

  void _check() {
    if (_answer == null || _checked) return;
    FocusScope.of(context).unfocus();
    _answer! ? HapticFeedback.lightImpact() : HapticFeedback.heavyImpact();
    setState(() => _checked = true);
  }

  void _next() => setState(() {
    _run.answer(_answer ?? true);
    _answer = null;
    _checked = false;
  });

  Future<void> _leave() async {
    final navigator = Navigator.of(context);
    final leave = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Leave this lesson?')),
        content: Text(tr('Your answers in this lesson will be lost.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Leave')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('Keep going')),
          ),
        ],
      ),
    );
    if (leave == true && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final exercise = _run.current;
    if (exercise == null) {
      return _Result(
        unit: widget.unit,
        number: widget.number,
        code: _code,
        mistakes: _run.mistakes,
        attempt: _attempt,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final intro = exercise is IntroExercise;
    void answer(bool? value) {
      setState(() => _answer = value);
      // The last pair ends the exercise by itself.
      if (exercise is MatchExercise && value != null) _check();
    }

    return PopScope(
      canPop: false,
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
                      tooltip: tr('Leave lesson'),
                      onPressed: _leave,
                      icon: const Icon(Icons.close),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Semantics(
                        label: tr('Lesson progress'),
                        value: '${(_run.progress * 100).round()}%',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(end: _run.progress),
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
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  // A new step starts at the top with nothing chosen.
                  key: ValueKey(_run.step),
                  child: PageBody(
                    padding: const EdgeInsets.fromLTRB(22, 10, 22, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          tr(exercise.title),
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 18),
                        switch (exercise) {
                          final IntroExercise e => IntroView(
                            e,
                            _code,
                            _meanings,
                          ),
                          final ChoiceExercise e => ChoiceView(
                            e,
                            _code,
                            _meanings,
                            checked: _checked,
                            onAnswer: answer,
                          ),
                          final TypeExercise e => TypeView(
                            e,
                            _meanings,
                            checked: _checked,
                            onAnswer: answer,
                            onSubmit: _check,
                          ),
                          final MatchExercise e => MatchView(
                            e,
                            _code,
                            _meanings,
                            onAnswer: answer,
                          ),
                          final OrderExercise e => OrderView(
                            e,
                            _meanings,
                            checked: _checked,
                            onAnswer: answer,
                          ),
                        },
                      ],
                    ),
                  ),
                ),
              ),
              if (_checked)
                _Feedback(
                  exercise: exercise,
                  correct: _answer!,
                  code: _code,
                  meanings: _meanings,
                ),
              PageBody(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
                child: PrimaryButton(
                  label: intro || _checked ? tr('Continue') : tr('Check'),
                  onPressed: intro || _checked
                      ? _next
                      : _answer == null
                      ? null
                      : _check,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Says whether the answer was right, and what the right one is.
class _Feedback extends StatelessWidget {
  const _Feedback({
    required this.exercise,
    required this.correct,
    required this.code,
    required this.meanings,
  });
  final Exercise exercise;
  final bool correct;
  final String code, meanings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = correct ? scheme.tertiary : scheme.error;
    final muted = TextStyle(color: scheme.onSurfaceVariant);
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        color: color.withValues(alpha: .12),
        child: PageBody(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                correct ? Icons.check_circle : Icons.cancel,
                color: color,
                size: 26,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      correct
                          ? tr('Correct!')
                          : exercise is MatchExercise
                          ? tr('All matched, with a miss or two')
                          : tr('The right answer is:'),
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.5,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                    if (exercise.solution.isNotEmpty)
                      Text(
                        exercise.solution,
                        style: inLanguage(
                          code,
                          const TextStyle(
                            fontSize: 17,
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (exercise.solutionReading.isNotEmpty)
                      Text(exercise.solutionReading, style: muted),
                    if (exercise.solutionMeaning.isNotEmpty)
                      Text(
                        exercise.solutionMeaning,
                        style: inLanguage(meanings, muted),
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
}

/// Saves the lesson and shows what it earned.
class _Result extends StatefulWidget {
  const _Result({
    required this.unit,
    required this.number,
    required this.code,
    required this.mistakes,
    required this.attempt,
  });
  final CourseUnit unit;
  final int number, mistakes;
  final String code, attempt;
  @override
  State<_Result> createState() => _ResultState();
}

class _ResultState extends State<_Result> {
  late final LearnCubit _book = context.read<LearnCubit>();
  // As it was before this lesson is saved.
  late final int _xpBefore;
  late final bool _levelWasDone;
  bool _saving = true, _saved = false;

  bool get _levelDone =>
      _book.course?.levelDone(_book.lessons, widget.code, widget.unit.level) ??
      false;

  @override
  void initState() {
    super.initState();
    _xpBefore = _book.xp[widget.code] ?? 0;
    _levelWasDone = _levelDone;
    _save();
  }

  Future<void> _save() async {
    if (!_saving) setState(() => _saving = true);
    // Never during a build, and after any change that is still on its way.
    do {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    } while (_book.busy);
    final saved = await _book.finish(
      Course.key(widget.code, widget.unit.id, widget.number),
      min(widget.mistakes, 200),
      widget.attempt,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saved = saved;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final next = courseLevels.indexOf(widget.unit.level) + 1;
    final (title, subtitle) = _saved && !_levelWasDone && _levelDone
        ? (
            tr('{level} complete!', {'level': levelName(widget.unit.level)}),
            next < courseLevels.length
                ? tr('{level} is open now.', {
                    'level': levelName(courseLevels[next]),
                  })
                : tr('You finished the whole course.'),
          )
        : switch (widget.mistakes) {
            0 => (tr('Perfect!'), tr('Not a single mistake.')),
            <= 2 => (tr('Well done!'), tr('Nearly perfect.')),
            _ => (tr('Lesson complete!'), tr('Practise again for more stars.')),
          };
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
                            title: title,
                            subtitle: subtitle,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Stars(starsFor(widget.mistakes), size: 52),
                        const SizedBox(height: 14),
                        Text(
                          '${tr(widget.unit.title)} · ${tr(lessonNames[widget.number - 1])}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        if (_saved) ...[
                          Text(
                            '+${(_book.xp[widget.code] ?? 0) - _xpBefore} XP',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              color: scheme.tertiary,
                            ),
                          ),
                          const SavedOnPhone(),
                          const SizedBox(height: 20),
                          const DailyQuests(),
                        ] else if (!_saving)
                          ErrorBanner(
                            tr('This lesson is not saved yet. {error}', {
                              'error': _book.error ?? tr('Please try again.'),
                            }),
                          ),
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
                    label: _saved ? tr('Continue') : tr('Try again'),
                    loading: _saving,
                    onPressed: _saved ? () => Navigator.pop(context) : _save,
                  ),
                  if (!_saving && !_saved)
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(tr('Leave without saving')),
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
