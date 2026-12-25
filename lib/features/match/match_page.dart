import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session/session_cubit.dart';
import '../call/call_page.dart';
import '../call/session_summary.dart';
import '../learn/learn_cubit.dart';
import '../learn/learn_page.dart';
import '../profile/data/models.dart';
import '../progress/progress_tab.dart';
import 'match_controller.dart';
import '../location/partner_place.dart';

const _gap = SizedBox(height: 18);

/// Quick Match looks for a partner in all of these at once.
String _learning(Profile profile) =>
    profile.learning.map((s) => tr(s.name)).join(', ');

void quickMatch(BuildContext context, Profile profile) {
  _search(
    context,
    {
      'mode': 'quick',
      if (profile.learning.isNotEmpty)
        'languageId': profile.learning.first.languageId,
    },
    '${tr('Quick Match')} · ${profile.learning.isEmpty ? tr('Open practice') : _learning(profile)}',
  );
}

void practise(
  BuildContext context,
  LanguageSkill skill,
  String lesson,
  String title,
) {
  _search(context, {
    'mode': 'quick',
    'languageId': skill.languageId,
    'lesson': lesson,
  }, '${tr(skill.name)} · $title');
}

void _search(BuildContext context, Json input, String summary) {
  final repository = context.read<MatchRepository>();
  final learn = context.read<LearnCubit>();
  final pause = context.read<MatchPause>();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BlocProvider(
        create: (_) =>
            MatchController(repository, onPause: pause.show)..start(input),
        child: BlocProvider.value(value: learn, child: _SearchPage(summary)),
      ),
    ),
  );
}

class MatchTab extends StatelessWidget {
  const MatchTab({super.key, required this.onHistory});

  /// Opens Progress, which lists every call.
  final VoidCallback onHistory;

  void _prefer(BuildContext context, Profile profile, [LanguageSkill? skill]) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BlocProvider.value(
            value: context.read<LearnCubit>(),
            child: _Preferences(profile, target: skill),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final profile = context.select((SessionCubit c) => c.state.profile);
    if (profile == null) return const SizedBox.shrink();
    final book = context.watch<LearnCubit>();
    final pause = context.watch<MatchPause>();
    final paused = pause.state;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final missions = book.missionsLeft.take(3);
    const section = SizedBox(height: 24);
    const between = SizedBox(height: 10);

    final page = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        PageBody(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Find a partner'), style: theme.textTheme.headlineMedium),
              between,
              Text(
                tr(
                  'Practise with fluent speakers or fellow learners. You both decide whether to match.',
                ),
                style: TextStyle(fontSize: 16, color: scheme.onSurfaceVariant),
              ),
              _gap,
              if (paused != null) ...[
                _PauseNotice(paused, onCheck: pause.refresh),
                const SizedBox(height: 12),
              ],
              _MatchChoice(
                icon: 'Zap507',
                title: tr('Quick Match'),
                body: profile.learning.isEmpty
                    ? tr(
                        'Practise together or help someone in a language you speak.',
                      )
                    : tr(
                        'Practise {language} or help someone in a language you speak.',
                        {'language': _learning(profile)},
                      ),
                // Grey like the other one while neither can be used.
                main: paused == null,
                onTap: paused == null
                    ? () => quickMatch(context, profile)
                    : null,
              ),
              const SizedBox(height: 12),
              _MatchChoice(
                icon: 'SlidersHorizontal743',
                title: tr('Preference Match'),
                body: tr('Choose level, interests and exchange type.'),
                onTap: paused == null ? () => _prefer(context, profile) : null,
              ),
              // With one language, Preference Match already starts with it.
              if (profile.learning.length > 1) ...[
                section,
                SectionHeading(tr('Choose one language')),
                Panel(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (final skill in profile.learning)
                        ListTile(
                          key: ValueKey('match-${skill.code}'),
                          enabled: paused == null,
                          leading: Glyph(
                            'Languages2266',
                            size: 18,
                            color: scheme.tertiary,
                          ),
                          title: Text(
                            tr(skill.name),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(levelName(skill.level)),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: scheme.onSurfaceVariant,
                          ),
                          onTap: () => _prefer(context, profile, skill),
                        ),
                    ],
                  ),
                ),
              ],
              if (!book.loaded) ...[
                if (book.busy || book.error != null) section,
                const LearnStatus(),
              ] else ...[
                if (missions.isNotEmpty) ...[
                  section,
                  SectionHeading(tr('Missions to do together')),
                  for (final (i, mission) in missions.indexed) ...[
                    if (i > 0) between,
                    MissionCard(mission),
                  ],
                ],
                // A heading with a button is taller by itself.
                SizedBox(height: book.history.isEmpty ? 24 : 14),
                SectionHeading(
                  tr('Recent calls'),
                  action: book.history.isEmpty
                      ? null
                      : TextButton(
                          onPressed: onHistory,
                          child: Text(tr('See all')),
                        ),
                ),
                Panel(
                  padding: book.history.isEmpty
                      ? const EdgeInsets.all(16)
                      : const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: book.history.isEmpty
                      ? Text(tr('Your connected calls will appear here.'))
                      : Column(
                          children: [
                            for (final call in book.history.take(3))
                              CallTile(call),
                          ],
                        ),
                ),
              ],
              section,
              SectionHeading(tr('How it works')),
              Panel(
                child: Column(
                  children: [
                    _Step(
                      1,
                      tr('Choose how to match'),
                      tr(
                        'Quick Match looks in all your languages, first for the kind of partner in your profile. With Preference Match you choose the language, level and topics.',
                      ),
                    ),
                    _gap,
                    _Step(
                      2,
                      tr('You both accept'),
                      tr(
                        'You see each other’s nickname, languages and interests first. The call starts only when both accept.',
                      ),
                    ),
                    _gap,
                    _Step(
                      3,
                      tr('Talk and practise'),
                      tr(
                        'Talk by video and chat. Your speaking time counts towards your weekly goal.',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TapPanel(
                color: scheme.surfaceContainerLow,
                onTap: () => showGuidelines(context),
                child: Row(
                  children: [
                    Glyph('Shield743', color: scheme.tertiary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('You can decline a match or leave at any time.'),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tr('Community guidelines'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: scheme.tertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
    if (book.repo == null) return page;
    return RefreshIndicator(
      onRefresh: () => Future.wait([book.refresh(), pause.refresh()]),
      child: page,
    );
  }
}

/// Above the ways to match while an admin has paused them.
class _PauseNotice extends StatelessWidget {
  const _PauseNotice(this.message, {required this.onCheck});
  final String message;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Panel(
        key: const ValueKey('match-paused'),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        color: scheme.surfaceContainerHighest,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.pause_circle_outline_rounded,
              size: 24,
              color: scheme.tertiary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Matching is paused'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  // In English like announcements, whatever the app's language.
                  Text(message, style: const TextStyle(height: 1.4)),
                  TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: onCheck,
                    child: Text(tr('Check again')),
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

/// One of the two ways to find a partner. The [main] one stands out.
class _MatchChoice extends StatelessWidget {
  const _MatchChoice({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
    this.main = false,
  });
  final String icon, title, body;

  /// Null while matching is paused.
  final VoidCallback? onTap;
  final bool main;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = main ? Palette.ink : null;
    final choice = TapPanel(
      color: main ? Palette.lime : null,
      padding: const EdgeInsets.all(18),
      onTap: onTap,
      child: Row(
        children: [
          CircleAvatar(
            radius: 25,
            backgroundColor: main ? Palette.ink : Palette.darkViolet,
            child: Glyph(
              icon,
              size: 23,
              color: main ? Palette.lime : Colors.white,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.35,
                    color: ink ?? scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            Icons.chevron_right_rounded,
            color: ink ?? scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
    return onTap == null ? Opacity(opacity: .45, child: choice) : choice;
  }
}

/// A numbered step of "How it works".
class _Step extends StatelessWidget {
  const _Step(this.number, this.title, this.body);
  final int number;
  final String title, body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 14,
          backgroundColor: scheme.surfaceContainerHighest,
          child: Text(
            '$number',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.tertiary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                body,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Preferences extends StatefulWidget {
  const _Preferences(this.profile, {this.target});
  final Profile profile;

  /// The language to begin with, instead of the first one.
  final LanguageSkill? target;
  @override
  State<_Preferences> createState() => _PreferencesState();
}

class _PreferencesState extends State<_Preferences> {
  late final profile = widget.profile;
  late var target = widget.target ?? profile.learning.firstOrNull;
  late var exchange = profile.exchangeType ?? ExchangeType.mutual;
  String level = 'any';
  final topics = <int>{};
  @override
  Widget build(BuildContext context) {
    final fellow = exchange == ExchangeType.fellow;
    // Chips bring space above and below themselves.
    Widget group(String label, List<Widget> items, {bool chips = true}) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _gap,
            Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            SizedBox(height: chips ? 4 : 8),
            Wrap(spacing: 7, runSpacing: chips ? 0 : 7, children: items),
          ],
        );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Matching preferences'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                children: [
                  PageBody(
                    child: Column(
                      children: [
                        group(tr('Exchange type'), [
                          for (final type in ExchangeType.values)
                            SizedBox(
                              width: double.infinity,
                              child: OptionCard(
                                title: type.label,
                                subtitle: type.description,
                                selected: type == exchange,
                                onTap: () => setState(() {
                                  exchange = type;
                                  level = 'any';
                                }),
                              ),
                            ),
                        ], chips: false),
                        group(tr('Target language'), [
                          for (final skill in profile.learning)
                            SelectChip(
                              label: tr(skill.name),
                              selected: skill == target,
                              onTap: () => setState(() => target = skill),
                            ),
                        ]),
                        group(tr('Partner level'), [
                          for (final value in [
                            'any',
                            if (fellow) ...[
                              'beginner',
                              'intermediate',
                              'advanced',
                            ] else
                              'fluent',
                          ])
                            SelectChip(
                              label: levelName(value),
                              selected: level == value,
                              violet: true,
                              onTap: () => setState(() => level = value),
                            ),
                          if (!fellow)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                tr(
                                  'With Any, you can also meet someone who is learning the same language. Choose Fluent to meet fluent speakers only.',
                                ),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                        ]),
                        group(tr('Topics · optional'), [
                          for (final i in profile.interests)
                            SelectChip(
                              label: tr(i.label),
                              selected: topics.contains(i.id),
                              onTap: () => setState(() {
                                if (!topics.add(i.id)) topics.remove(i.id);
                              }),
                            ),
                        ]),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            PageBody(
              child: SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  label: tr('Start matching'),
                  onPressed: target == null
                      ? null
                      : () => _search(
                          context,
                          {
                            'mode': 'preference',
                            'languageId': target!.languageId,
                            'exchange': exchange.code,
                            'level': level,
                            'topics': topics.toList(),
                          },
                          [
                            tr(target!.name),
                            exchange.label,
                            if (level != 'any') levelName(level),
                            for (final i in profile.interests)
                              if (topics.contains(i.id)) tr(i.label),
                          ].join(' · '),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchPage extends StatelessWidget {
  const _SearchPage(this.summary);
  final String summary;
  @override
  Widget build(BuildContext context) {
    final controller = context.read<MatchController>();
    void leave() {
      controller.stop();
      Navigator.of(context).pop();
    }

    final theme = Theme.of(context);
    void finish(CallSummary summary) {
      final ending = controller.stop();
      final learn = context.read<LearnCubit>();
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => BlocProvider.value(
            value: learn,
            child: SessionSummaryPage(summary: summary, ending: ending),
          ),
        ),
      );
    }

    final active = context.select(
      (MatchController c) => c.state['state'] == 'confirmed',
    );
    if (active) return CallPage(controller: controller, onEnd: finish);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) controller.stop();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: PageBody(
                child: BlocBuilder<MatchController, Json>(
                  builder: (context, data) {
                    final state = data['state'];

                    final canAccept = state == 'found';
                    final partner = data['partner'] as Json?;
                    Widget title(String label) => Text(
                      label,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge,
                    );
                    Widget cancel(String label) =>
                        OutlinedButton(onPressed: leave, child: Text(label));
                    if (state == 'searching') {
                      return Column(
                        children: [
                          const _Radar(),
                          _gap,
                          title(tr('Looking for a partner…')),
                          _gap,
                          Text(summary, textAlign: TextAlign.center),
                          _gap,
                          cancel(tr('Cancel')),
                        ],
                      );
                    }
                    if (partner == null) {
                      return Column(
                        children: [
                          title(switch (state) {
                            'declined' => tr('Your partner declined'),
                            'left' => tr('Your partner left'),
                            'timeout' => tr('Invitation expired'),
                            'error' => tr('Unable to match'),
                            'paused' => tr('Matching is paused'),
                            _ => tr('Match ended'),
                          }),
                          _gap,
                          Text(
                            data['message'] as String? ??
                                tr('You can start another search.'),
                            textAlign: TextAlign.center,
                          ),
                          _gap,
                          cancel(tr('Back')),
                        ],
                      );
                    }
                    final exchange = ExchangeType.fromCode(
                      data['exchange'] as String,
                    )!;
                    Widget skills(String label, String key) => Expanded(
                      child: Panel(
                        padding: const EdgeInsets.all(10),
                        color: theme.colorScheme.surfaceContainerLow,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: theme.textTheme.bodySmall),
                            for (final skill in partner[key] as List)
                              Text(
                                '${tr(skill['name'] as String)} · ${levelName(skill['level'] as String)}',
                              ),
                          ],
                        ),
                      ),
                    );
                    return Column(
                      children: [
                        Text(
                          tr('MATCH FOUND'),
                          style: TextStyle(
                            letterSpacing: 2,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.tertiary,
                          ),
                        ),
                        _gap,
                        Panel(
                          child: Column(
                            children: [
                              UserAvatar(
                                name:
                                    partner['nickname'] as String? ??
                                    tr('LinguaLink member'),
                                url: partner['avatarUrl'] as String?,
                                size: 82,
                              ),
                              _gap,
                              title(
                                partner['nickname'] as String? ??
                                    tr('LinguaLink member'),
                              ),
                              PartnerPlaceView(
                                PartnerPlace(partner),
                                me: context.select(
                                  (SessionCubit c) => c.state.profile?.location,
                                ),
                              ),
                              _gap,
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  skills(tr('Speaks'), 'speaks'),
                                  const SizedBox(width: 8),
                                  skills(tr('Learning'), 'learning'),
                                ],
                              ),
                              _gap,
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final i in partner['interests'] as List)
                                    Pill(tr(i['label'] as String)),
                                ],
                              ),
                              _gap,
                              Panel(
                                color: Palette.darkViolet.withValues(
                                  alpha: .14,
                                ),
                                child: Text(
                                  '${exchange.label} · ${(data['languages'] as List).map((l) => tr(l as String)).join(' ↔ ')}',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _gap,
                        ...[
                          Text(
                            [
                              canAccept
                                  ? tr('Accept to match')
                                  : state == 'accepting'
                                  ? tr('Accepting…')
                                  : tr('Waiting for your partner…'),
                              tr('{n}s left', {'n': '${data['seconds']}'}),
                            ].join(' · '),
                            textAlign: TextAlign.center,
                          ),
                          _gap,
                          if (canAccept)
                            Row(
                              children: [
                                Expanded(child: cancel(tr('Decline'))),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: PrimaryButton(
                                    label: tr('Accept'),
                                    onPressed: data['seconds'] == 0
                                        ? null
                                        : controller.accept,
                                  ),
                                ),
                              ],
                            )
                          else
                            cancel(tr('Cancel')),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Radar extends StatefulWidget {
  const _Radar();
  @override
  State<_Radar> createState() => _RadarState();
}

class _RadarState extends State<_Radar> with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
    lowerBound: .78,
    upperBound: 1,
  )..repeat(reverse: true);
  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      ScaleTransition(
        scale: MediaQuery.disableAnimationsOf(context)
            ? const AlwaysStoppedAnimation(1.0)
            : pulse,
        child: CircleAvatar(
          radius: 99,
          backgroundColor: Palette.lime.withValues(alpha: .08),
          child: CircleAvatar(
            radius: 73,
            backgroundColor: Palette.lime.withValues(alpha: .13),
          ),
        ),
      ),
      const CircleAvatar(
        radius: 40,
        backgroundColor: Palette.lime,
        child: Glyph('Languages2630', size: 35, color: Palette.ink),
      ),
    ],
  );
}
