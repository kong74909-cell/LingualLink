import '../../core/language/language.dart';
import '../profile/view/friends_page.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../learn/catalog.dart';
import '../learn/learn_cubit.dart';
import '../match/match_controller.dart';
import '../profile/data/models.dart';
import '../safety/safety_repository.dart';
import '../safety/safety_sheets.dart';
import '../location/partner_place.dart';

/// What happened during one call, collected when it ends.
class CallSummary {
  const CallSummary({
    required this.partner,
    this.sessionId,
    required this.connected,
    required this.lesson,
    required this.skill,
    required this.wordsAdded,
    this.partnerLeft = false,
  });

  /// The partner as the match API sent it: displayName, country, avatarUrl…
  final Json partner;

  /// Identifies the call for reports and blocks.
  final String? sessionId;

  /// Time this device had a live audio/video connection. Text chat alone
  /// does not count, the same rule Progress uses.
  final Duration connected;

  /// The mission shown by "View mission" during the call.
  final Lesson? lesson;

  /// The learning language the mission was opened in, if any.
  final LanguageSkill? skill;

  /// New words saved to My words during the call.
  final int wordsAdded;

  /// True when the partner hung up first.
  final bool partnerLeft;

  String get partnerName =>
      partner['nickname'] as String? ?? tr('your partner');
}

String formatDuration(Duration d) {
  final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
  if (d.inHours > 0) {
    final minutes = (d.inMinutes % 60).toString().padLeft(2, '0');
    return '${d.inHours}:$minutes:$seconds';
  }
  return '${d.inMinutes}:$seconds';
}

/// Figma "11 Session Summary": shown after every call that both people joined.
class SessionSummaryPage extends StatefulWidget {
  const SessionSummaryPage({
    super.key,
    required this.summary,
    required this.ending,
  });

  final CallSummary summary;

  /// Completes once the API has been told the call is over, which is when it
  /// saves the call to Progress.
  final Future<void> ending;

  @override
  State<SessionSummaryPage> createState() => _SessionSummaryPageState();
}

class _SessionSummaryPageState extends State<SessionSummaryPage> {
  late final SafetyRepository? safety = context.read<SafetyRepository?>();
  bool reported = false, blocked = false;

  @override
  void initState() {
    super.initState();
    final book = context.read<LearnCubit>();
    // Reload so Progress, objectives and words include this call.
    widget.ending.catchError((_) {}).whenComplete(() {
      if (mounted) book.sync();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final book = context.watch<LearnCubit>();
    final key = s.skill == null || s.lesson == null
        ? null
        : '${s.skill!.code}:${s.lesson!.id}';
    final objectives = key == null ? 0 : book.count(key);
    final spoke = s.connected.inSeconds > 0;
    final place = PartnerPlace(s.partner).label;

    return Scaffold(
      // Pinned, so messages such as "Report sent" appear above it.
      bottomNavigationBar: SafeArea(
        child: PageBody(
          maxWidth: 640,
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 15),
          child: PrimaryButton(
            label: tr('Done'),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            PageBody(
              maxWidth: 640,
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      s.connected.inMinutes >= 1
                          ? tr('Great session! 🎉')
                          : tr('Session ended'),
                      style: theme.textTheme.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      UserAvatar(
                        name: s.partnerName,
                        url: s.partner['avatarUrl'] as String?,
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          [
                            s.partnerLeft
                                ? tr('{name} ended the call', {
                                    'name': s.partnerName,
                                  })
                                : tr('You practised with {name}', {
                                    'name': s.partnerName,
                                  }),
                            ?place,
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      _Tile(
                        glyph: 'Clock507',
                        value: formatDuration(s.connected),
                        label: tr('Duration'),
                      ),
                      const SizedBox(width: 8),
                      _Tile(
                        glyph: 'Target507',
                        value: '$objectives/${s.lesson?.goals.length ?? 3}',
                        label: tr('Objectives'),
                      ),
                      const SizedBox(width: 8),
                      _Tile(
                        glyph: 'Bookmark1463',
                        value: '${s.wordsAdded}',
                        label: s.wordsAdded == 1
                            ? tr('Word saved')
                            : tr('Words saved'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    spoke
                        ? tr('Your speaking time is added to Progress.')
                        : tr(
                            'Video never connected, so no speaking time was '
                            'added to Progress.',
                          ),
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (key != null) _mission(context, book, key),
                  if (s.sessionId != null && safety != null) ...[
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: () =>
                          requestFriend(context, s.sessionId!, s.partnerName),
                      icon: const Icon(Icons.person_add_alt),
                      label: Text(tr('Add friend')),
                    ),
                    _safety(context, s.sessionId!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Figma's Report and Block links. Both name the call, not the person.
  Widget _safety(BuildContext context, String sessionId) {
    final scheme = Theme.of(context).colorScheme;
    final name = widget.summary.partnerName;
    final muted = scheme.onSurfaceVariant;
    Widget action(String glyph, String label, VoidCallback? onPressed) =>
        TextButton.icon(
          onPressed: onPressed,
          style: TextButton.styleFrom(foregroundColor: muted),
          icon: Glyph(glyph, size: 17, color: onPressed == null ? null : muted),
          label: Text(label),
        );
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Did something go wrong?'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              "Reports go to the LinguaLink team. {name} isn't told who sent them.",
              {'name': name},
            ),
            style: TextStyle(fontSize: 13, color: muted),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              action(
                'Flag1659',
                reported ? tr('Reported') : tr('Report'),
                reported
                    ? null
                    : () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final outcome = await showReportSheet(
                          context,
                          repository: safety!,
                          sessionId: sessionId,
                          name: name,
                        );
                        if (outcome == null || !mounted) return;
                        setState(() {
                          reported = true;
                          blocked |=
                              outcome == ReportOutcome.reportedAndBlocked;
                        });
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              outcome == ReportOutcome.reportedAndBlocked
                                  ? tr('Report sent and {name} is blocked.', {
                                      'name': name,
                                    })
                                  : tr('Report sent. Thank you.'),
                            ),
                          ),
                        );
                      },
              ),
              action(
                'Ban1659',
                blocked ? tr('Blocked') : tr('Block'),
                blocked
                    ? null
                    : () async {
                        final done = await confirmBlock(
                          context,
                          repository: safety!,
                          sessionId: sessionId,
                          name: name,
                        );
                        if (done && mounted) setState(() => blocked = true);
                      },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mission(BuildContext context, LearnCubit book, String key) {
    final s = widget.summary;
    final scheme = Theme.of(context).colorScheme;
    final lesson = s.lesson!;
    final complete = book.count(key) == lesson.goals.length;
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  lesson.title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Pill(tr(complete ? 'Completed' : s.skill!.name)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            tr('Tick the objectives you covered.'),
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          if (book.error != null && !book.busy)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      book.error!,
                      style: TextStyle(color: scheme.error, fontSize: 13),
                    ),
                  ),
                  TextButton(
                    onPressed: book.retry,
                    child: Text(tr('Try again')),
                  ),
                ],
              ),
            ),
          for (int i = 0; i < lesson.goals.length; i++)
            CheckboxListTile(
              key: ValueKey('summary-objective-$i'),
              value: book.done.contains('$key:$i'),
              onChanged: !book.loaded || book.busy
                  ? null
                  : (v) => book.sync({
                      'type': 'objective',
                      'mission': key,
                      'index': i,
                      'done': v,
                    }),
              checkboxShape: const CircleBorder(),
              activeColor: Palette.lime,
              checkColor: Palette.ink,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: Text(lesson.goals[i]),
            ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.glyph, required this.value, required this.label});
  final String glyph, value, label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: MergeSemantics(
        child: Panel(
          radius: 18,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Glyph(glyph, size: 17, color: scheme.primary),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
