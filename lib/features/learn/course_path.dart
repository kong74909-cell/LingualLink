import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../profile/data/models.dart';
import '../progress/progress_tab.dart' show PracticeStats, dateKey;
import 'course.dart';
import 'learn_cubit.dart';
import 'lesson_page.dart';

const _gap = SizedBox(height: 14);

/// The practice half of the Missions tab: today's quests, the three levels
/// and the lessons of the chosen one.
class CoursePath extends StatelessWidget {
  const CoursePath({super.key, required this.level, required this.onLevel});
  final String level;
  final ValueChanged<String> onLevel;

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final target = book.target;
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 13, color: scheme.onSurfaceVariant);
    if (!book.hasCourse) {
      return Panel(
        child: Text(
          tr(
            'Practice lessons are ready for English, Mandarin, Malay and '
            'Japanese. There are none for {language} yet, but you can '
            'practise it with a partner in the missions below.',
            {'language': tr(target.name)},
          ),
          style: muted,
        ),
      );
    }
    final course = book.course;
    if (course == null) {
      if (book.courseError == null) return const SizedBox.shrink();
      return Panel(
        child: Row(
          children: [
            Expanded(
              child: Text(
                tr('The practice lessons could not be loaded. {error}', {
                  'error': '${book.courseError}',
                }),
              ),
            ),
            TextButton(
              onPressed: book.busy ? null : book.refresh,
              child: Text(tr('Retry')),
            ),
          ],
        ),
      );
    }
    final units = course.level(level);
    // The unit being worked on is the one that starts unfolded.
    final current =
        units
            .where(
              (u) => [for (var n = 1; n <= lessonsPerUnit; n++) n].any(
                (n) =>
                    !book.lessons.containsKey(
                      Course.key(target.code, u.id, n),
                    ) &&
                    course.open(
                      book.lessons,
                      target.level,
                      target.code,
                      u.id,
                      n,
                    ),
              ),
            )
            .firstOrNull ??
        units.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DailyQuests(compact: true),
        _gap,
        LevelCards(
          level: level,
          onLevel: onLevel,
          done: (l) => course.doneIn(book.lessons, target.code, l),
          total: (l) => course.level(l).length * lessonsPerUnit,
          open: (l) => _levelOpen(course, book, l),
          about: '{done} of {total} lessons done',
        ),
        _gap,
        if (!_levelOpen(course, book, level))
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Panel(
              child: Row(
                children: [
                  Icon(Icons.lock_outline, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tr(
                        'Finish every {previous} lesson to open {level}. If '
                        'you already know more, change your level in Profile.',
                        {
                          'previous': levelName(
                            courseLevels[courseLevels.indexOf(level) - 1],
                          ),
                          'level': levelName(level),
                        },
                      ),
                      style: muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        for (final unit in units)
          _UnitPath(
            key: ValueKey('${target.code}-${unit.id}'),
            current: unit == current,
            course: course,
            unit: unit,
            place: course.units.indexOf(unit) + 1,
          ),
      ],
    );
  }

  static bool _levelOpen(Course course, LearnCubit book, String level) {
    final first = course.level(level).firstOrNull;
    return first != null &&
        course.open(
          book.lessons,
          book.target.level,
          book.target.code,
          first.id,
          1,
        );
  }
}

/// Streak and XP, beside the title of the Learn tab.
class LearnScore extends StatelessWidget {
  const LearnScore({super.key});
  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final scheme = Theme.of(context).colorScheme;
    final streak = PracticeStats(book.days, DateTime.now()).streak;
    final xp = book.xp[book.target.code] ?? 0;
    Widget item(IconData icon, Color color, int value, String label) =>
        Semantics(
          label: label,
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 3),
              Text(
                '$value',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        item(
          Icons.local_fire_department,
          streak > 0 ? const Color(0xfff97316) : scheme.onSurfaceVariant,
          streak,
          tr('{n} day streak', {'n': streak}),
        ),
        const SizedBox(width: 10),
        item(
          Icons.bolt,
          scheme.tertiary,
          xp,
          tr('{n} XP in {language}', {
            'n': xp,
            'language': tr(book.target.name),
          }),
        ),
      ],
    );
  }
}

/// Three small goals that start again every day.
class DailyQuests extends StatelessWidget {
  const DailyQuests({super.key, this.compact = false});

  /// Side by side, with a word for each instead of the whole sentence.
  final bool compact;

  static const _icons = [
    Icons.bolt,
    Icons.menu_book_outlined,
    Icons.star_outline_rounded,
  ];
  static const _short = ['XP', 'Lessons', 'No mistakes'];

  Widget _cell(BuildContext context, Quest quest, int i) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    return Semantics(
      label: '${tr(quest.title)}, ${quest.shown}/${quest.goal}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                quest.done ? Icons.check_circle : _icons[i],
                size: 18,
                color: quest.done ? scheme.tertiary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${quest.shown}/${quest.goal}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: quest.shown / quest.goal,
            minHeight: 6,
            borderRadius: BorderRadius.circular(6),
            color: Palette.lime,
            backgroundColor: scheme.surfaceContainerHighest,
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(tr(_short[i]), style: muted),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final scheme = Theme.of(context).colorScheme;
    final quests = Quest.today(book.study[dateKey(DateTime.now())]);
    final done = quests.where((q) => q.done).length;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Daily quests'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                done == quests.length ? tr('All done today') : '$done/3',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.tertiary,
                ),
              ),
            ],
          ),
          if (compact) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                for (final (i, quest) in quests.indexed) ...[
                  if (i > 0) const SizedBox(width: 14),
                  Expanded(child: _cell(context, quest, i)),
                ],
              ],
            ),
          ] else
            for (final (i, quest) in quests.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  children: [
                    Icon(
                      quest.done ? Icons.check_circle : _icons[i],
                      color: quest.done
                          ? scheme.tertiary
                          : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr(quest.title),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: quest.shown / quest.goal,
                              minHeight: 8,
                              color: Palette.lime,
                              backgroundColor: scheme.surfaceContainerHighest,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    // The same width in every row, so that the bars line up.
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 42),
                      child: Text(
                        '${quest.shown}/${quest.goal}',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// The three levels, with how much of each is done.
class LevelCards extends StatelessWidget {
  const LevelCards({
    super.key,
    required this.level,
    required this.onLevel,
    required this.done,
    required this.total,
    required this.about,
    this.open,
  });
  final String level;
  final ValueChanged<String> onLevel;
  final int Function(String level) done, total;

  /// Reads [done] and [total] aloud.
  final String about;

  /// Without it every level is open.
  final bool Function(String level)? open;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final l in courseLevels) ...[
        if (l != courseLevels.first) const SizedBox(width: 8),
        Expanded(
          child: _LevelCard(
            level: l,
            done: done(l),
            total: total(l),
            about: about,
            open: open?.call(l) ?? true,
            selected: l == level,
            onTap: () => onLevel(l),
          ),
        ),
      ],
    ],
  );
}

class _LevelCard extends StatelessWidget {
  const _LevelCard({
    required this.level,
    required this.done,
    required this.total,
    required this.about,
    required this.open,
    required this.selected,
    required this.onTap,
  });
  final String level, about;
  final int done, total;
  final bool open, selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final finished = done == total && total > 0;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '${levelName(level)}, ${open ? tr(about, {'done': done, 'total': total}) : tr('locked')}',
      excludeSemantics: true,
      child: Material(
        color: selected ? scheme.secondary : scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? scheme.secondary : scheme.outline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('level-$level'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    levelName(level),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? scheme.onSecondary : scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (!open || finished)
                      Icon(
                        finished ? Icons.check_circle : Icons.lock_outline,
                        size: 14,
                        color: selected
                            ? scheme.onSecondary
                            : finished
                            ? scheme.tertiary
                            : scheme.onSurfaceVariant,
                      )
                    else
                      Text(
                        '$done/$total',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.17,
                          color: selected
                              ? scheme.onSecondary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Chooses the language that meanings are shown in.
class MeaningsMenu extends StatelessWidget {
  const MeaningsMenu({super.key, required this.book});
  final LearnCubit book;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: 13, color: scheme.onSurfaceVariant);
    return PopupMenuButton<String>(
      tooltip: tr('Language of the meanings'),
      initialValue: book.meanings,
      onSelected: book.showMeaningsIn,
      itemBuilder: (_) => [
        for (final MapEntry(:key, :value) in Course.languages.entries)
          if (key != book.target.code)
            PopupMenuItem(
              value: key,
              child: Text(value, style: inLanguage(key, const TextStyle())),
            ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${tr('Meanings in')} ', style: style),
            Text(
              Course.languages[book.meanings]!,
              style: inLanguage(
                book.meanings,
                style.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(Icons.expand_more, size: 18, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// A unit and its lessons. A tap on the unit folds and unfolds them.
class _UnitPath extends StatefulWidget {
  const _UnitPath({
    super.key,
    required this.course,
    required this.unit,
    required this.place,
    required this.current,
  });
  final Course course;
  final CourseUnit unit;
  final int place;

  /// Whether this is the unit being worked on.
  final bool current;

  @override
  State<_UnitPath> createState() => _UnitPathState();
}

class _UnitPathState extends State<_UnitPath> {
  /// What the learner chose; until then only the current unit is unfolded.
  bool? _unfolded;

  // How far each lesson sits from the middle, for a winding path.
  static const _bend = [0.0, 76.0, 0.0, -76.0];

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final scheme = Theme.of(context).colorScheme;
    final target = book.target;
    final Course course = widget.course;
    final CourseUnit unit = widget.unit;
    int? stars(int n) => book.lessons[Course.key(target.code, unit.id, n)];
    bool open(int n) =>
        course.open(book.lessons, target.level, target.code, unit.id, n);
    final numbers = [for (var n = 1; n <= lessonsPerUnit; n++) n];
    final done = numbers.where((n) => stars(n) != null).length;
    final next = numbers.where((n) => stars(n) == null && open(n)).firstOrNull;
    final finished = done == lessonsPerUnit;
    final unfolded = _unfolded ?? widget.current;
    return Column(
      children: [
        Semantics(
          expanded: unfolded,
          child: TapPanel(
            key: ValueKey('unit-${unit.id}'),
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            onTap: () => setState(() => _unfolded = !unfolded),
            child: Row(
              children: [
                Text(unit.emoji, style: const TextStyle(fontSize: 28)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('UNIT {n}', {'n': widget.place}),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        tr(unit.title),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (finished)
                  Icon(
                    Icons.check_circle,
                    color: scheme.tertiary,
                    semanticLabel: tr('Completed'),
                  )
                else if (done == 0 && !open(1))
                  Icon(
                    Icons.lock_outline,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                    semanticLabel: tr('locked'),
                  )
                else
                  Pill('$done/$lessonsPerUnit'),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: unfolded ? .5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    Icons.expand_more_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: unfolded ? 12 : 10),
        if (unfolded) ...[
          for (final n in numbers)
            CustomPaint(
              key: ValueKey('trail-${unit.id}-$n'),
              painter: n == lessonsPerUnit
                  ? null
                  : _TrailPainter(
                      from: _bend[n - 1],
                      to: _bend[n],
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.white
                          : scheme.onSurfaceVariant,
                    ),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.only(
                  left: _bend[n - 1] > 0 ? _bend[n - 1] * 2 : 0,
                  right: _bend[n - 1] < 0 ? -_bend[n - 1] * 2 : 0,
                  bottom: 16,
                ),
                child: _LessonButton(
                  unit: unit,
                  number: n,
                  stars: stars(n),
                  open: open(n),
                  next: n == next,
                ),
              ),
            ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// The dotted line from a lesson to the one below it. It leaves the button at
/// the side, so that it goes around the name of the lesson.
class _TrailPainter extends CustomPainter {
  const _TrailPainter({
    required this.from,
    required this.to,
    required this.color,
  });

  /// How far the two lessons sit from the middle.
  final double from, to;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    const ring = _LessonButton.ring;
    final start = Offset(
      middle + from + (to > from ? 1 : -1) * (ring / 2 + 3),
      ring / 2,
    );
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(middle + to, start.dy, middle + to, size.height);
    final paint = Paint()..color = color;
    for (final line in path.computeMetrics()) {
      // Whole steps, so that the last dot is always at the next lesson.
      final steps = (line.length / 10).round();
      for (var i = 0; i <= steps; i++) {
        final dot = line.getTangentForOffset(line.length * i / steps);
        if (dot != null) canvas.drawCircle(dot.position, 2.4, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_TrailPainter old) =>
      old.from != from || old.to != to || old.color != color;
}

class _LessonButton extends StatelessWidget {
  const _LessonButton({
    required this.unit,
    required this.number,
    required this.stars,
    required this.open,
    required this.next,
  });
  final CourseUnit unit;
  final int number;

  /// Null until the lesson has been finished once.
  final int? stars;
  final bool open, next;

  /// The width of the round button with the ring around it.
  static const ring = 78.0;

  static const _icons = [
    Icons.menu_book_rounded,
    Icons.auto_stories_rounded,
    Icons.forum_rounded,
    Icons.emoji_events_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = tr(lessonNames[number - 1]);
    final done = stars != null;
    final fill = done
        ? Palette.lime
        : open
        ? scheme.secondary
        : scheme.surfaceContainerHighest;
    final ink = done
        ? Palette.ink
        : open
        ? scheme.onSecondary
        : scheme.onSurfaceVariant;
    return Column(
      children: [
        Semantics(
          button: true,
          label:
              '${tr(unit.title)}, $name, ${done
                  ? tr('{n} of 3 stars', {'n': stars!})
                  : open
                  ? tr('open')
                  : tr('locked')}',
          excludeSemantics: true,
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: next ? scheme.secondary : Colors.transparent,
                width: 3,
              ),
            ),
            padding: const EdgeInsets.all(4),
            // The darker lower edge makes it look like a real button.
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Color.alphaBlend(Colors.black26, fill),
              ),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Material(
                  color: fill,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey('lesson-${unit.id}-$number'),
                    onTap: () => _openSheet(context),
                    child: SizedBox.square(
                      dimension: 64,
                      child: Icon(
                        open || done ? _icons[number - 1] : Icons.lock_rounded,
                        size: 30,
                        color: ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        if (done)
          Stars(stars!, size: 16)
        else
          Text(
            next ? '${tr('Start')} · $name' : name,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: next ? FontWeight.w700 : FontWeight.w500,
              color: next ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  void _openSheet(BuildContext context) {
    final book = context.read<LearnCubit>();
    final code = book.target.code;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) {
        final scheme = Theme.of(sheet).colorScheme;
        final words = [for (final w in unit.wordsIn(number)) w.term(code)]
            .join(code == 'en' || code == 'ms' ? ', ' : '、');
        return SafeArea(
          child: PageBody(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${tr(unit.title)} · ${tr(lessonNames[number - 1])}',
                  style: Theme.of(sheet).textTheme.titleMedium,
                ),
                if (stars != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Stars(stars!, size: 22),
                  ),
                ],
                const SizedBox(height: 8),
                Text(switch (number) {
                  1 || 2 => tr('Learn these words:'),
                  3 => tr('Use the words of this unit in sentences:'),
                  _ => tr('Show that you know the whole unit:'),
                }, style: TextStyle(color: scheme.onSurfaceVariant)),
                const SizedBox(height: 4),
                Text(
                  words,
                  style: inLanguage(
                    code,
                    const TextStyle(fontSize: 16, height: 1.5),
                  ),
                ),
                const SizedBox(height: 18),
                PrimaryButton(
                  label: !open
                      ? tr('Finish the lesson before this one first')
                      : stars == null
                      ? '${tr('Start')} · +${lessonXp(number)} XP'
                      : '${tr('Practise again')} · +$againXp XP',
                  onPressed: !open
                      ? null
                      : () {
                          Navigator.pop(sheet);
                          openLesson(context, unit, number);
                        },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class Stars extends StatelessWidget {
  const Stars(this.count, {super.key, this.size = 18});
  final int count;
  final double size;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: tr('{n} of 3 stars', {'n': count}),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Icon(
              i < count ? Icons.star_rounded : Icons.star_outline_rounded,
              size: size,
              color: i < count ? scheme.tertiary : scheme.onSurfaceVariant,
            ),
        ],
      ),
    );
  }
}
