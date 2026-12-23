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
import '../profile/data/models.dart';
import 'match_controller.dart';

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
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BlocProvider(
        create: (_) => MatchController(repository)..start(input),
        child: BlocProvider.value(value: learn, child: _SearchPage(summary)),
      ),
    ),
  );
}

class MatchTab extends StatelessWidget {
  const MatchTab({super.key});
  @override
  Widget build(BuildContext context) {
    final profile = context.select((SessionCubit c) => c.state.profile);
    if (profile == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget card(bool quick, String title, String body, VoidCallback tap) =>
        Panel(
          padding: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: tap,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 25,
                    backgroundColor: quick ? Palette.lime : Palette.darkViolet,
                    child: Glyph(
                      quick ? 'Zap507' : 'SlidersHorizontal743',
                      size: 23,
                      color: quick ? Palette.ink : Colors.white,
                    ),
                  ),
                  const SizedBox(height: 11),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    body,
                    style: TextStyle(
                      fontSize: 15,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    return ListView(
      children: [
        PageBody(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Find a partner'), style: theme.textTheme.headlineMedium),
              _gap,
              Text(
                tr(
                  'Practise with fluent speakers or fellow learners. You both decide whether to match.',
                ),
                style: TextStyle(fontSize: 16, color: scheme.onSurfaceVariant),
              ),
              _gap,
              card(
                true,
                tr('Quick Match'),
                profile.learning.isEmpty
                    ? tr(
                        'Practise together or help someone in a language you speak.',
                      )
                    : tr(
                        'Practise {language} or help someone in a language you speak.',
                        {'language': _learning(profile)},
                      ),
                () => quickMatch(context, profile),
              ),
              _gap,
              card(
                false,
                tr('Preference Match'),
                tr('Choose level, interests and exchange type.'),
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => BlocProvider.value(
                      value: context.read<LearnCubit>(),
                      child: _Preferences(profile),
                    ),
                  ),
                ),
              ),
              _gap,
              Panel(
                color: scheme.surfaceContainerLow,
                child: Row(
                  children: [
                    Glyph('Shield743', color: scheme.tertiary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        tr('You can decline a match or leave at any time.'),
                      ),
                    ),
                  ],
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
  const _Preferences(this.profile);
  final Profile profile;
  @override
  State<_Preferences> createState() => _PreferencesState();
}

class _PreferencesState extends State<_Preferences> {
  late final profile = widget.profile;
  late var target = profile.learning.firstOrNull;
  late ExchangeType exchange = profile.exchangeType == ExchangeType.any
      ? ExchangeType.mutual
      : profile.exchangeType ?? ExchangeType.mutual;
  String level = 'any';
  final topics = <int>{};
  @override
  Widget build(BuildContext context) {
    final fellow = exchange == ExchangeType.fellow;
    Widget group(String label, List<Widget> items) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _gap,
        Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 7, runSpacing: 7, children: items),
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
                          for (final type in ExchangeType.values.where(
                            (t) => t != ExchangeType.any,
                          ))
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
                        ]),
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
                            Text(
                              tr(
                                'With Any, you can also meet someone who is learning the same language. Choose Fluent to meet fluent speakers only.',
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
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
                              Text(tr(partner['country'] as String? ?? '')),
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
