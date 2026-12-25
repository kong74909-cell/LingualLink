import '../../core/language/language.dart';
import '../profile/view/friend_request.dart';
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
import '../learn/learn_page.dart';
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

  /// Milliseconds spoken in a whole week, this one or [back] weeks ago.
  int spokenIn(int back) =>
      week(back).fold(0, (n, day) => n + (days[dateKey(day)] ?? 0));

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

/// "5m" or "8s", where there is no room for more.
String _short(int ms) => ms == 0 || ms >= 60000
    ? tr('{n}m', {'n': ms ~/ 60000})
    : tr('{n}s', {'n': (ms / 1000).ceil()});

class ProgressTab extends StatefulWidget {
  const ProgressTab({super.key, required this.active, required this.onLearn});
  final bool active;

  /// Opens Learn, in the language shown here.
  final VoidCallback onLearn;
  @override
  State<ProgressTab> createState() => ProgressTabState();
}

class ProgressTabState extends State<ProgressTab> with WidgetsBindingObserver {
  int back = 0, limit = 5;
  final _history = GlobalKey();

  /// Scrolls to the calls, for "See all" on Match.
  void showHistory() {
    final calls = _history.currentContext;
    if (calls == null) return;
    Scrollable.ensureVisible(
      calls,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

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
  void didUpdateWidget(ProgressTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
    }
  }

  Future<void> _refresh() async {
    final book = context.read<LearnCubit>();
    if (!book.busy && book.error == null) await book.sync();
  }

  /// By hand, a failed change is sent again instead.
  Future<void> _pull() async {
    final book = context.read<LearnCubit>();
    await (book.error == null ? book.sync() : book.retry());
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
    return RefreshIndicator(
      onRefresh: _pull,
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
                // The line has its own place, so that nothing moves with it.
                if (book.error == null)
                  SizedBox(
                    height: 14,
                    child: book.busy
                        ? const Center(child: LearnStatus())
                        : null,
                  )
                else
                  const LearnStatus(),
                if (book.loaded) ...[
                  _week(context, stats, book),
                  const SizedBox(height: 14),
                  _chart(context, stats, book),
                  const SizedBox(height: 24),
                  SectionHeading(tr('All time')),
                  _totals(context, stats, book),
                  const SizedBox(height: 24),
                  SectionHeading(tr('Your languages')),
                  _language(context, book.target, book),
                  const SizedBox(height: 24),
                  SectionHeading(tr('History'), key: _history),
                  _calls(context, book),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The weekly goal, the streak and today's check-in.
  Widget _week(BuildContext context, PracticeStats stats, LearnCubit book) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final goal = book.profile.weeklyGoalMinutes ?? 0;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (goal > 0) ...[
            _WeeklyGoal(minutes: goal, spoken: stats.spokenIn(0)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Divider(height: 1, color: scheme.outline),
            ),
          ],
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
          WeekDays(stats),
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
          else ...[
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
        ],
      ),
    );
  }

  /// Everything since the account was made, in all languages together.
  Widget _totals(BuildContext context, PracticeStats stats, LearnCubit book) {
    final scheme = Theme.of(context).colorScheme;
    Widget drawn(String asset) => SvgPicture.asset(
      'assets/design/$asset.svg',
      width: 19,
      height: 19,
      colorFilter: ColorFilter.mode(scheme.tertiary, BlendMode.srcIn),
    );
    Widget total(Widget icon, String value, String label) => Expanded(
      child: Panel(
        color: scheme.surfaceContainerLow,
        padding: const EdgeInsets.all(12),
        radius: 17,
        child: MergeSemantics(
          child: Row(
            children: [
              icon,
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    Widget pair(Widget a, Widget b) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [a, const SizedBox(width: 8), b],
      ),
    );
    return Column(
      children: [
        pair(
          total(
            drawn('952486ddfa9c03cc'),
            _short(stats.total),
            tr('Total speaking'),
          ),
          total(
            Icon(Icons.bolt, size: 20, color: scheme.tertiary),
            '${book.xp.values.fold(0, (a, b) => a + b)}',
            tr('Total XP'),
          ),
        ),
        const SizedBox(height: 8),
        pair(
          total(
            Icon(Icons.menu_book_outlined, size: 19, color: scheme.tertiary),
            '${book.lessons.length}',
            tr('Lessons done'),
          ),
          total(
            drawn('fc73fba857509a88'),
            '${lessonsCompleted(book.done).length}',
            tr('Missions done'),
          ),
        ),
      ],
    );
  }

  Widget _calls(BuildContext context, LearnCubit book) {
    if (book.history.isEmpty) {
      return Panel(child: Text(tr('Your connected calls will appear here.')));
    }
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (context.read<SafetyRepository?>() != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr('Tap a call to add that partner as a friend.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          for (final item in book.history.take(limit)) CallTile(item),
          if (limit < book.history.length)
            TextButton(
              onPressed: () => setState(() => limit += 10),
              child: Text(tr('Show more')),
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
          if (book.profile.learning.length > 1) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final other in book.profile.learning)
                  SelectChip(
                    label: tr(other.name),
                    selected: other == skill,
                    violet: true,
                    onTap: () => book.select(other),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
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
          const SizedBox(height: 14),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
            onPressed: widget.onLearn,
            child: Text(tr('Keep learning')),
          ),
        ],
      ),
    );
  }

  /// One week of speaking time or XP, day by day.
  Widget _chart(BuildContext context, PracticeStats stats, LearnCubit book) {
    // This week's goal has its own place above.
    final goal = showXp || back == 0 ? 0 : book.profile.weeklyGoalMinutes ?? 0;
    int on(DateTime date) =>
        (showXp ? book.study[dateKey(date)]?.xp : stats.days[dateKey(date)]) ??
        0;
    int sum(Iterable<DateTime> dates) => dates.fold(0, (n, d) => n + on(d));
    String amount(int value) => showXp ? '$value XP' : _duration(value);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dates = stats.week(back);
    final values = [for (final date in dates) on(date)];
    final peak = values.reduce(math.max);
    final shown = selected ?? (back == 0 ? stats.today.weekday - 1 : null);
    final title = back == 0
        ? tr('This week')
        : tr('{from} – {to}, {year}', {
            'from': displayDay(dates.first),
            'to': displayDay(dates.last),
            'year': dates.last.year,
          });
    // There is nothing to see before the first day with practice.
    final first = dateKey(dates.first);
    final earlier = [
      ...stats.days.keys,
      ...book.study.keys,
    ].any((day) => day.compareTo(first) < 0);
    void turn(int weeks) => setState(() {
      back += weeks;
      selected = null;
    });

    Widget bar(int i) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (values[i] > 0) ...[
          // The same height with any font size, so that the bar still fits.
          SizedBox(
            height: 15,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                showXp ? '${values[i]}' : _short(values[i]),
                style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
            ),
          ),
          const SizedBox(height: 3),
        ],
        AnimatedContainer(
          // An empty week is lower; bars must not still be shrinking in it.
          key: ValueKey(peak == 0),
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
          width: 22,
          height: values[i] == 0 ? 3 : math.max(6.0, 92.0 * values[i] / peak),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            color: values[i] == 0
                ? colors.outline
                : shown == i
                ? Palette.darkViolet
                : theme.brightness == Brightness.dark
                ? Palette.lime
                : Palette.lightAccentText,
          ),
        ),
      ],
    );

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
            children: [
              IconButton(
                tooltip: tr('Previous week'),
                onPressed: earlier ? () => turn(1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                    Text(
                      amount(sum(dates)),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (earlier)
                      Text(
                        tr('Week before · {amount}', {
                          'amount': amount(sum(stats.week(back + 1))),
                        }),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Next week'),
                onPressed: back == 0 ? null : () => turn(-1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (peak == 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                showXp
                    ? tr('No XP in this week.')
                    : tr('No speaking time in this week.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (int i = 0; i < 7; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: shown == i,
                    label: '${displayDay(dates[i])} · ${amount(values[i])}',
                    excludeSemantics: true,
                    onTap: () => setState(() => selected = i),
                    child: InkWell(
                      key: ValueKey('day-$i'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => selected = i),
                      child: Column(
                        children: [
                          SizedBox(
                            height: peak == 0 ? 12 : 118,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: bar(i),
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
                          const SizedBox(height: 4),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (shown != null) ...[
            const SizedBox(height: 8),
            _DayDetails(
              date: dates[shown],
              today: dates[shown] == stats.today,
              spoken: stats.days[dateKey(dates[shown])] ?? 0,
              study: book.study[dateKey(dates[shown])],
            ),
          ],
          if (goal > 0) ...[
            const SizedBox(height: 14),
            WeeklyGoalBar(minutes: goal, spoken: sum(dates)),
          ],
        ],
      ),
    );
  }
}

/// How far the weekly goal is, as a ring with what is left beside it.
class _WeeklyGoal extends StatelessWidget {
  const _WeeklyGoal({required this.minutes, required this.spoken});

  /// The goal, and the milliseconds spoken this week.
  final int minutes, spoken;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ratio = spoken / (minutes * 60000);
    final left = minutes - spoken / 60000;
    return MergeSemantics(
      child: Row(
        children: [
          SizedBox.square(
            dimension: 82,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ExcludeSemantics(
                  child: CircularProgressIndicator(
                    value: ratio.clamp(0, 1),
                    strokeWidth: 9,
                    strokeAlign: BorderSide.strokeAlignInside,
                    strokeCap: spoken == 0 ? StrokeCap.butt : StrokeCap.round,
                    color: scheme.tertiary,
                    backgroundColor: scheme.surfaceContainerHighest,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${(ratio * 100).floor()}%',
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Weekly goal'),
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_duration(spoken)} / ${tr('{n} min', {'n': minutes})}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  left > 0
                      ? tr('{n} min to go', {'n': left.ceil()})
                      : tr('Goal reached!'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.tertiary,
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

/// Everything done on the day that is chosen in the chart.
class _DayDetails extends StatelessWidget {
  const _DayDetails({
    required this.date,
    required this.today,
    required this.spoken,
    required this.study,
  });
  final DateTime date;
  final bool today;
  final int spoken;
  final DayTotals? study;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            today ? tr('Today') : displayDay(date),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            [
              _duration(spoken),
              '${study?.xp ?? 0} XP',
              '${tr('Lessons done')}: ${study?.lessons ?? 0}',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// A finished call. A tap asks to be friends with that partner.
class CallTile extends StatelessWidget {
  const CallTile(this.call, {super.key});
  final LibraryData call;

  @override
  Widget build(BuildContext context) {
    final partner = call['partner'] as String, id = call['id'];
    return ListTile(
      onTap: id is String && context.read<SafetyRepository?>() != null
          ? () => requestFriend(context, id, partner)
          : null,
      contentPadding: EdgeInsets.zero,
      leading: UserAvatar(name: partner, size: 34),
      title: Text(partner, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        (call['languages'] as List).map((l) => tr(l as String)).join(' ↔ '),
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            _duration(call['ms'] as int),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          Text(
            call['day'] == dateKey(calendarDay(DateTime.now()))
                ? tr('Today')
                : call['day'] as String,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// The seven days of this week, ticked when the member practised.
class WeekDays extends StatelessWidget {
  const WeekDays(this.stats, {super.key});
  final PracticeStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        for (final d in stats.week(0))
          Expanded(child: _day(d, theme, scheme, stats.days[dateKey(d)])),
      ],
    );
  }

  Widget _day(
    DateTime d,
    ThemeData theme,
    ColorScheme scheme,
    int? spoken,
  ) => Column(
    children: [
      Text(tr('MTWTFSS')[d.weekday - 1], style: theme.textTheme.bodySmall),
      const SizedBox(height: 6),
      Semantics(
        label:
            '${displayDay(d)} ${spoken != null ? tr('checked in') : tr('no check-in')}',
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: spoken != null
                ? Palette.lime
                : d.isAfter(stats.today)
                ? null
                : scheme.surfaceContainerHighest,
            border: d == stats.today && spoken == null
                ? Border.all(color: scheme.tertiary, width: 1.5)
                : null,
          ),
          child: spoken != null
              ? const Icon(Icons.check, color: Palette.ink, size: 16)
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
  );
}

/// How much of the weekly goal was [spoken], in milliseconds.
class WeeklyGoalBar extends StatelessWidget {
  const WeeklyGoalBar({super.key, required this.minutes, required this.spoken});
  final int minutes, spoken;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = spoken / (minutes * 60000);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(
          value: ratio.clamp(0, 1),
          minHeight: 6,
          borderRadius: BorderRadius.circular(5),
          color: theme.colorScheme.tertiary,
        ),
        const SizedBox(height: 6),
        Text(
          tr('Weekly goal · {goal} min · {percent}%', {
            'goal': minutes,
            'percent': (ratio * 100).floor(),
          }),
          style: theme.textTheme.bodySmall,
        ),
      ],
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
