import '../../core/language/language.dart';
import '../profile/view/friends_page.dart';
import '../safety/safety_repository.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/lingua_theme.dart';
import '../../core/validation/validators.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../learn/course.dart';
import '../learn/learn_cubit.dart';
import '../profile/data/models.dart';

// Calendar dates are represented at UTC midnight so adding one day always
// advances exactly one calendar date, including on daylight-saving weekends.
String dateKey(DateTime date) => date.toIso8601String().substring(0, 10);
DateTime calendarDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

class PracticeStats {
  PracticeStats(this.days, DateTime now) : today = calendarDay(now);
  final Map<String, int> days;
  final DateTime today;
  bool get checked => days.containsKey(dateKey(today));
  int get total => days.values.fold(0, (a, b) => a + b);
  int get streak {
    int n = 0;
    var d = checked ? today : today.subtract(const Duration(days: 1));
    while (days.containsKey(dateKey(d))) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  int get best {
    int best = 0, run = 0;
    DateTime? previous;
    for (final key in days.keys.toList()..sort()) {
      final day = DateTime.parse('${key}T00:00:00Z');
      run = previous != null && day.difference(previous).inDays == 1
          ? run + 1
          : 1;
      best = math.max(run, best);
      previous = day;
    }
    return best;
  }

  List<DateTime> week(int back) => List.generate(
    7,
    (i) => today.add(Duration(days: i + 1 - today.weekday - 7 * back)),
  );
}

String _duration(int ms) {
  final seconds = ms ~/ 1000;
  if (ms > 0 && seconds == 0) return tr('<1 sec');
  if (seconds % 60 == 0) return tr('{n} min', {'n': seconds ~/ 60});
  if (seconds < 60) return tr('{n} sec', {'n': seconds});
  return tr('{m} min {s}s', {'m': seconds ~/ 60, 's': seconds % 60});
}

class ProgressTab extends StatefulWidget {
  const ProgressTab({super.key, required this.active});
  final bool active;
  @override
  State<ProgressTab> createState() => _ProgressTabState();
}

class _ProgressTabState extends State<ProgressTab> with WidgetsBindingObserver {
  int back = 0, limit = 5;

  /// The chart shows XP instead of speaking time.
  bool showXp = false;
  int? selected;
  Timer? midnight;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  void _schedule() {
    midnight?.cancel();
    final now = DateTime.now();
    midnight = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      () {
        if (mounted) {
          setState(() {
            back = 0;
            selected = null;
          });
          _schedule();
        }
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _schedule();
      if (widget.active) {
        setState(() {});
        _refresh();
      }
    }
  }

  @override
  void didUpdateWidget(ProgressTab old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
    }
  }

  Future<void> _refresh() async {
    final book = context.read<LearnCubit>();
    if (!book.busy && book.error == null) await book.sync();
  }

  @override
  void dispose() {
    midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final book = context.watch<LearnCubit>();
    final stats = PracticeStats(book.days, DateTime.now());
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final lessonsDone = lessonsCompleted(book.done);
    Widget drawn(String asset) => SvgPicture.asset(
      'assets/design/$asset.svg',
      width: 17,
      height: 17,
      colorFilter: ColorFilter.mode(scheme.tertiary, BlendMode.srcIn),
    );
    Widget metric(Widget icon, String value, String label) => Expanded(
      child: Panel(
        color: scheme.surfaceContainerLow,
        padding: const EdgeInsets.all(12),
        radius: 17,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            icon,
            const SizedBox(height: 5),
            Text(
              value,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [
          PageBody(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 30),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('Your progress'),
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: 14),
                if (book.busy) const LinearProgressIndicator(minHeight: 2),
                if (book.error != null)
                  Row(
                    children: [
                      Expanded(child: Text(book.error!)),
                      TextButton(
                        onPressed: book.busy ? null : book.retry,
                        child: Text(tr('Retry')),
                      ),
                    ],
                  ),
                if (book.loaded) ...[
                  Row(
                    children: [
                      metric(
                        drawn('952486ddfa9c03cc'),
                        stats.total >= 60000
                            ? tr('{n}m', {'n': stats.total ~/ 60000})
                            : _duration(stats.total),
                        tr('Total speaking'),
                      ),
                      const SizedBox(width: 8),
                      metric(
                        drawn('fc73fba857509a88'),
                        '${lessonsDone.length}',
                        tr('Missions done'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      metric(
                        Icon(
                          Icons.menu_book_outlined,
                          size: 17,
                          color: scheme.tertiary,
                        ),
                        '${book.lessons.length}',
                        tr('Lessons done'),
                      ),
                      const SizedBox(width: 8),
                      metric(
                        Icon(Icons.bolt, size: 17, color: scheme.tertiary),
                        '${book.xp.values.fold(0, (a, b) => a + b)}',
                        tr('Total XP'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _chart(context, stats, book),
                  const SizedBox(height: 14),
                  Panel(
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
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            Text(
                              tr('Best · {n}', {'n': stats.best}),
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            for (final d in stats.week(0))
                              Expanded(
                                child: Column(
                                  children: [
                                    Text(
                                      tr('MTWTFSS')[d.weekday - 1],
                                      style: theme.textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 6),
                                    Semantics(
                                      label:
                                          '${displayDay(d)} ${book.days.containsKey(dateKey(d)) ? tr('checked in') : tr('no check-in')}',
                                      child: CircleAvatar(
                                        radius: 14,
                                        backgroundColor:
                                            book.days.containsKey(dateKey(d))
                                            ? Palette.lime
                                            : scheme.surfaceContainerHighest,
                                        child: book.days.containsKey(dateKey(d))
                                            ? const Icon(
                                                Icons.check,
                                                color: Palette.ink,
                                                size: 16,
                                              )
                                            : Text(
                                                '${d.day}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: d == stats.today
                                                      ? scheme.tertiary
                                                      : scheme.onSurfaceVariant,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (stats.checked)
                          Text(
                            tr('Checked in today'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: scheme.tertiary,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        else
                          PrimaryButton(
                            label: tr('Check in today'),
                            onPressed: book.busy ? null : book.checkIn,
                          ),
                        const SizedBox(height: 8),
                        Text(
                          tr(
                            'Finish a lesson or a call, say a course word, check off an objective or save a word to check in automatically.',
                          ),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  for (final skill in book.profile.learning) ...[
                    const SizedBox(height: 14),
                    _language(context, skill, book),
                  ],
                  const SizedBox(height: 20),
                  Text(tr('History'), style: theme.textTheme.titleMedium),
                  if (book.history.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(tr('Your connected calls will appear here.')),
                    ),
                  for (final item in book.history.take(limit))
                    ListTile(
                      onTap:
                          item['id'] is String &&
                              context.read<SafetyRepository?>() != null
                          ? () => requestFriend(
                              context,
                              item['id'] as String,
                              item['partner'] as String,
                            )
                          : null,
                      contentPadding: EdgeInsets.zero,
                      leading: UserAvatar(
                        name: item['partner'] as String,
                        size: 34,
                      ),
                      title: Text(
                        item['partner'] as String,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        (item['languages'] as List)
                            .map((l) => tr(l as String))
                            .join(' ↔ '),
                      ),
                      trailing: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(_duration(item['ms'] as int)),
                          Text(
                            item['day'] == dateKey(stats.today)
                                ? tr('Today')
                                : item['day'] as String,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  if (limit < book.history.length)
                    TextButton(
                      onPressed: () => setState(() => limit += 10),
                      child: Text(tr('Show more')),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _language(BuildContext context, LanguageSkill skill, LearnCubit book) {
    final missions = book.missions;
    final total = missions.fold<int>(0, (n, m) => n + m.goals.length);
    final count = missions.fold<int>(
      0,
      (n, m) => n + book.count('${skill.code}:${m.id}'),
    );
    final words = book.words.where((w) => w['code'] == skill.code).length;
    final code = skill.code, course = book.course;
    final hasCourse = Course.languages.containsKey(code);
    final theme = Theme.of(context);

    /// A number with its bar. Without a [total] there is only the number.
    Widget row(String label, int done, int total) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
                const SizedBox(width: 8),
                Text(
                  total == 0 ? '$done' : '$done/$total',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            if (total > 0) ...[
              const SizedBox(height: 6),
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: done / total,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(10),
                  color: Palette.darkViolet,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    // The same numbers as on the Learn page.
    final List<Widget> practice;
    if (!hasCourse) {
      practice = const [];
    } else if (course == null) {
      int mine(Iterable<String> keys) =>
          keys.where((k) => k.startsWith('$code:')).length;
      practice = [
        row(tr('Lessons done'), mine(book.lessons.keys), 0),
        row(tr('Words said'), book.saidIn(code), 0),
      ];
    } else {
      final level = course.currentLevel(book.lessons, skill.level, code);
      practice = [
        row(
          tr('{level} lessons', {'level': levelName(level)}),
          course.doneIn(book.lessons, code, level),
          course.level(level).length * lessonsPerUnit,
        ),
        row(
          tr('Words said'),
          book.saidIn(code),
          course.units.fold(0, (n, u) => n + u.words.length),
        ),
      ];
    }
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${tr(skill.name)} · ${levelName(skill.level)}',
            style: theme.textTheme.titleMedium,
          ),
          ...practice,
          row(tr('Mission objectives'), count, total),
          const SizedBox(height: 10),
          Text(
            [
              if (hasCourse) '${book.xp[code] ?? 0} XP',
              tr(words == 1 ? '{n} word saved' : '{n} words saved', {
                'n': words,
              }),
            ].join(' · '),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _chart(BuildContext context, PracticeStats stats, LearnCubit book) {
    final goal = showXp ? 0 : book.profile.weeklyGoalMinutes ?? 0;
    String amount(int value) => showXp ? '$value XP' : _duration(value);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dates = stats.week(back);
    final values = [
      for (final date in dates)
        (showXp ? book.study[dateKey(date)]?.xp : stats.days[dateKey(date)]) ??
            0,
    ];
    final peak = values.reduce(math.max);
    final total = values.reduce((a, b) => a + b);
    final ratio = goal > 0 ? total / (goal * 60000) : 0.0;
    final title = back == 0
        ? tr('This week')
        : tr('{from} – {to}, {year}', {
            'from': displayDay(dates.first),
            'to': displayDay(dates.last),
            'year': dates.last.year,
          });
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$title · ${amount(total)}',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: tr('Previous week'),
                onPressed: () => setState(() {
                  back++;
                  selected = null;
                }),
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: tr('Next week'),
                onPressed: back == 0
                    ? null
                    : () => setState(() {
                        back--;
                        selected = null;
                      }),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final v in [false, true])
                SelectChip(
                  label: v ? 'XP' : tr('Speaking time'),
                  selected: showXp == v,
                  onTap: () => setState(() => showXp = v),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (int i = 0; i < 7; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    label: '${displayDay(dates[i])} · ${amount(values[i])}',
                    child: InkWell(
                      onTap: () =>
                          setState(() => selected = selected == i ? null : i),
                      child: Column(
                        children: [
                          SizedBox(
                            height: 102,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeOut,
                                width: 22,
                                height: values[i] == 0
                                    ? 3
                                    : math.max(6.0, 98.0 * values[i] / peak),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  color: selected == i
                                      ? Palette.darkViolet
                                      : values[i] == 0
                                      ? colors.outline
                                      : theme.brightness == Brightness.dark
                                      ? Palette.lime
                                      : Palette.lightAccentText,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            tr('MTWTFSS')[i],
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: dates[i] == stats.today
                                  ? colors.tertiary
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (selected != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '${displayDay(dates[selected!])} · ${amount(values[selected!])}',
                textAlign: TextAlign.center,
              ),
            ),
          if (goal > 0) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: ratio.clamp(0, 1),
              minHeight: 6,
              borderRadius: BorderRadius.circular(5),
              color: colors.tertiary,
            ),
            const SizedBox(height: 6),
            Text(
              tr('Weekly goal · {goal} min · {percent}%', {
                'goal': goal,
                'percent': (ratio * 100).floor(),
              }),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

Set<String> lessonsCompleted(Set<String> done) {
  return {
    for (final key
        in done
            .where((s) => s.endsWith(':0'))
            .map((s) => s.substring(0, s.length - 2)))
      if (done.contains('$key:1') && done.contains('$key:2')) key,
  };
}
