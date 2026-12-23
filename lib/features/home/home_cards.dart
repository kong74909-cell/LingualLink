import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../learn/course.dart';
import '../learn/course_path.dart';
import '../learn/learn_cubit.dart';
import '../learn/learn_page.dart';
import '../learn/lesson_page.dart';
import '../learn/pronunciation.dart';
import '../learn/speak_page.dart';
import '../learn/speech.dart';
import '../profile/data/models.dart';
import '../progress/progress_tab.dart';

/// What to do next, below the match card of Home: the next lesson, this week,
/// today's quests, a word and a mission. All of it is the member's own
/// progress and the published course; a part without content is left out.
class HomeCards extends StatelessWidget {
  const HomeCards({super.key, required this.onProgress});
  final VoidCallback onProgress;

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    if (!book.loaded) return const LearnStatus();
    final target = book.target;
    final course = book.hasCourse ? book.course : null;
    final level = book.level;
    final lesson = course?.next(book.lessons, target.level, target.code);
    final word = course?.wordOf(DateTime.now(), level);
    final mission = book.missionsLeft.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (course != null && lesson != null) ...[
          SectionHeading(tr('Keep learning')),
          _NextLesson(
            course: course,
            level: level,
            unit: lesson.unit,
            number: lesson.number,
          ),
          const SizedBox(height: 14),
        ],
        _ThisWeek(onTap: onProgress),
        if (course != null) ...[
          const SizedBox(height: 14),
          const DailyQuests(),
        ],
        if (word != null) ...[
          const SizedBox(height: 22),
          SectionHeading(tr('Word of the day')),
          _WordOfTheDay(unit: word.unit, word: word.word),
        ],
        if (mission != null) ...[
          const SizedBox(height: 22),
          SectionHeading(tr('Speak with a partner')),
          MissionCard(mission),
        ],
      ],
    );
  }
}

/// The lesson to do next. A tap starts it.
class _NextLesson extends StatelessWidget {
  const _NextLesson({
    required this.course,
    required this.level,
    required this.unit,
    required this.number,
  });
  final Course course;
  final String level;
  final CourseUnit unit;
  final int number;

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final scheme = Theme.of(context).colorScheme;
    final target = book.target;
    final muted = TextStyle(fontSize: 13, color: scheme.onSurfaceVariant);
    final done = course.doneIn(book.lessons, target.code, level);
    final total = course.level(level).length * lessonsPerUnit;
    return TapPanel(
      key: const ValueKey('home-lesson'),
      onTap: () => openLesson(context, unit, number),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(unit.emoji, style: const TextStyle(fontSize: 34)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${tr(target.name)} · ${tr('UNIT {n}', {'n': course.units.indexOf(unit) + 1})}',
                      style: muted,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${tr(unit.title)} · ${tr(lessonNames[number - 1])}',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${tr('Start')} · +${lessonXp(number)} XP',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.tertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const CircleAvatar(
                radius: 22,
                backgroundColor: Palette.lime,
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 28,
                  color: Palette.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: done / total,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
              color: Palette.darkViolet,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${tr('{level} lessons', {'level': levelName(level)})} · $done/$total',
            style: muted,
          ),
        ],
      ),
    );
  }
}

/// The streak, the days practised this week and the weekly goal, as on
/// Progress, which a tap opens.
class _ThisWeek extends StatelessWidget {
  const _ThisWeek({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final scheme = Theme.of(context).colorScheme;
    final stats = PracticeStats(book.days, DateTime.now());
    final goal = book.profile.weeklyGoalMinutes ?? 0;
    return TapPanel(
      key: const ValueKey('home-week'),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Glyph('Flame507', color: scheme.tertiary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('{n}-day streak', {'n': stats.streak}),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                '${tr('Today')} · ${book.study[dateKey(stats.today)]?.xp ?? 0} XP',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.tertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          WeekDays(stats),
          if (goal > 0) ...[
            const SizedBox(height: 14),
            WeeklyGoalBar(minutes: goal, spoken: stats.spokenIn(0)),
          ],
        ],
      ),
    );
  }
}

/// A course word that changes every day, to hear, say and keep.
class _WordOfTheDay extends StatelessWidget {
  const _WordOfTheDay({required this.unit, required this.word});
  final CourseUnit unit;
  final CourseWord word;

  Future<void> _listen(BuildContext context, Speech speech) async {
    final target = context.read<LearnCubit>().target;
    final messenger = ScaffoldMessenger.of(context);
    if (await speech.say(toSayAloud(word, target.code), target.code)) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'This phone has no voice for {language}. You can still say the word.',
            {'language': tr(target.name)},
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final speech = context.read<Speech?>();
    final scheme = Theme.of(context).colorScheme;
    final code = book.target.code;
    final term = word.term(code), reading = word.reading(code);
    final saved = book.saved(code, term);
    const small = Size(0, 44);
    return Panel(
      color: Color.alphaBlend(
        Palette.darkViolet.withValues(alpha: .14),
        scheme.surfaceContainer,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(word.emoji, style: const TextStyle(fontSize: 38)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      term,
                      style: inLanguage(
                        code,
                        const TextStyle(
                          fontSize: 24,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (reading.isNotEmpty)
                      Text(
                        reading,
                        style: TextStyle(fontSize: 14, color: scheme.tertiary),
                      ),
                    Text(
                      word.term(book.meanings),
                      style: inLanguage(
                        book.meanings,
                        TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: saved
                    ? tr('Remove from My words')
                    : tr('Keep in My words'),
                onPressed: book.busy
                    ? null
                    : () => saved
                          ? book.remove(code, term)
                          : book.save(
                              code,
                              word.card(code, book.meanings),
                              unit.title,
                            ),
                icon: Icon(
                  saved ? Icons.bookmark : Icons.bookmark_border,
                  color: scheme.tertiary,
                ),
              ),
            ],
          ),
          if (speech != null) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: small),
                    onPressed: () => _listen(context, speech),
                    icon: const Icon(Icons.volume_up_rounded, size: 20),
                    label: Text(tr('Listen')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: small),
                    onPressed: () => openSpeaking(context, unit, [word]),
                    icon: const Icon(Icons.mic_rounded, size: 20),
                    label: Text(tr('Say it')),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
