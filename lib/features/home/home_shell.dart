import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session/session_cubit.dart';
import '../profile/data/models.dart';
import '../profile/view/profile_tab.dart';

/// The five tabs of the Figma "Learner navigation" bar.
abstract final class AppTab {
  static const home = 0;
  static const match = 1;
  static const learn = 2;
  static const progress = 3;
  static const profile = 4;

  static const all = [
    TabSpec('Home', '867fc3aa7555288a'),
    TabSpec('Match', 'cb477479c14ce484'),
    TabSpec('Learn', '8aeb25e8cec63565'),
    TabSpec('Progress', '1be6a96378e93f62'),
    TabSpec('Profile', '8632eba0a251a85c'),
  ];
}

/// The signed-in app: a page per tab and the design's bottom bar.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = AppTab.home;

  void _select(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) => PopScope(
    // Android back returns to Home before it leaves the app.
    canPop: _index == AppTab.home,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _select(AppTab.home);
    },
    child: Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _index,
          children: [
            HomeTab(onOpenTab: _select),
            const ComingSoonTab(
              icon: 'Zap507',
              title: 'Find a partner',
              text:
                  'Quick Match and Preference Match will live here: pick a '
                  'language, a level and who you want to talk to.',
            ),
            const ComingSoonTab(
              icon: 'BookOpen507',
              title: 'Learn',
              text:
                  'Conversation missions, the words you save in calls and '
                  'your notes will live here.',
            ),
            const ComingSoonTab(
              icon: 'ChartColumn507',
              title: 'Progress',
              text:
                  'Your speaking minutes, finished missions and streak will '
                  'show here once you start practising.',
            ),
            const ProfileTab(),
          ],
        ),
      ),
      bottomNavigationBar: LinguaTabBar(
        tabs: AppTab.all,
        index: _index,
        onSelect: _select,
      ),
    ),
  );
}

/// Figma "04 Home", showing only what the app really knows so far.
class HomeTab extends StatelessWidget {
  const HomeTab({super.key, required this.onOpenTab});
  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final profile = context.select((SessionCubit c) => c.state.profile);
    if (profile == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final target = profile.learning.firstOrNull;
    final hello = Greeting.forLanguage(target?.code);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        PageBody(
          maxWidth: 640,
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${hello.word}, ${profile.displayName}',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Ready to talk today?',
                          style: TextStyle(
                            fontSize: 23,
                            letterSpacing: -.9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Tooltip(
                    message: 'Your profile',
                    child: InkResponse(
                      radius: 28,
                      onTap: () => onOpenTab(AppTab.profile),
                      child: UserAvatar(
                        name: profile.displayName,
                        url: profile.avatarUrl,
                        size: 44,
                      ),
                    ),
                  ),
                ],
              ),
              PipWithBubble(
                compact: true,
                bubble: SpeechBubble(
                  title: hello.phrase,
                  subtitle: hello.meaning,
                ),
              ),
              const SizedBox(height: 8),
              _MatchCard(
                learning: target,
                onQuickMatch: () => onOpenTab(AppTab.match),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _StatTile(
                    icon: 'Clock507',
                    value: _minutes(profile.weeklyGoalMinutes),
                    label: 'Weekly goal',
                  ),
                  const SizedBox(width: 8),
                  _StatTile(
                    icon: 'Languages2266',
                    value: '${profile.learning.length}',
                    label: 'Learning',
                  ),
                  const SizedBox(width: 8),
                  _StatTile(
                    icon: 'Star1659',
                    value: '${profile.interests.length}',
                    label: 'Interests',
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Text(
                'Your languages',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              Panel(
                child: Column(
                  children: [
                    for (final s in profile.learning)
                      _SkillRow(skill: s, learning: true),
                    for (final s in profile.speaks) _SkillRow(skill: s),
                  ],
                ),
              ),
              if (profile.interests.isNotEmpty) ...[
                const SizedBox(height: 22),
                Text(
                  'Your interests',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 7,
                  runSpacing: 8,
                  children: [
                    for (final i in profile.interests)
                      Pill(i.label, color: scheme.secondary),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static String _minutes(int? m) {
    if (m == null) return '–';
    return m < 60 ? '${m}m' : '${m ~/ 60}h';
  }
}

/// "Hello" in the language the user is learning, for the Home greeting and
/// Pip's speech bubble.
class Greeting {
  const Greeting(this.word, this.phrase, this.meaning);
  final String word;
  final String phrase;
  final String meaning;

  static const _byCode = {
    'ja': Greeting('こんにちは', 'Konnichiwa! (こんにちは)', 'Hello in Japanese!'),
    'ko': Greeting('안녕하세요', 'Annyeong! (안녕)', 'Hello in Korean!'),
    'zh': Greeting('你好', 'Nǐ hǎo! (你好)', 'Hello in Mandarin!'),
    'es': Greeting('Hola', '¡Hola!', 'Hello in Spanish!'),
    'fr': Greeting('Bonjour', 'Bonjour !', 'Hello in French!'),
    'de': Greeting('Hallo', 'Hallo!', 'Hello in German!'),
    'it': Greeting('Ciao', 'Ciao!', 'Hello in Italian!'),
    'pt': Greeting('Olá', 'Olá!', 'Hello in Portuguese!'),
    'ms': Greeting('Hai', 'Apa khabar?', '"How are you?" in Malay'),
    'id': Greeting('Halo', 'Apa kabar?', '"How are you?" in Indonesian'),
    'th': Greeting('สวัสดี', 'Sawasdee! (สวัสดี)', 'Hello in Thai!'),
    'vi': Greeting('Xin chào', 'Xin chào!', 'Hello in Vietnamese!'),
    'hi': Greeting('नमस्ते', 'Namaste! (नमस्ते)', 'Hello in Hindi!'),
    'ta': Greeting('வணக்கம்', 'Vanakkam! (வணக்கம்)', 'Hello in Tamil!'),
    'ar': Greeting('مرحبا', 'Marhaba! (مرحبا)', 'Hello in Arabic!'),
  };

  static Greeting forLanguage(String? code) =>
      _byCode[code] ??
      const Greeting('Hi', 'Hi there!', 'Ready for some practice?');
}

/// The lime "Find a speaking partner now" card.
class _MatchCard extends StatelessWidget {
  const _MatchCard({required this.learning, required this.onQuickMatch});
  final LanguageSkill? learning;
  final VoidCallback onQuickMatch;

  @override
  Widget build(BuildContext context) {
    const ink = Palette.ink;
    return Container(
      padding: const EdgeInsets.all(21),
      decoration: BoxDecoration(
        color: Palette.lime,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (learning != null)
            Text(
              'Learning ${learning!.name} · ${levelName(learning!.level)}',
              style: const TextStyle(fontSize: 13, color: ink),
            ),
          const SizedBox(height: 8),
          const Text(
            'Find a speaking partner now',
            style: TextStyle(
              fontSize: 22,
              height: 1.2,
              letterSpacing: -.6,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Live matching opens in the next update.',
            style: TextStyle(fontSize: 13, color: ink),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: ink,
              foregroundColor: Colors.white,
              minimumSize: const Size(140, 44),
            ),
            onPressed: onQuickMatch,
            icon: const Glyph('Zap507', size: 17, color: Colors.white),
            label: const Text('Quick Match'),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.value,
    required this.label,
  });

  final String icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Semantics(
        label: '$label: $value',
        excludeSemantics: true,
        child: Panel(
          padding: const EdgeInsets.all(13),
          color: scheme.surfaceContainerLow,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Glyph(icon, size: 18, color: scheme.tertiary),
              const SizedBox(height: 8),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              FittedBox(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SkillRow extends StatelessWidget {
  const _SkillRow({required this.skill, this.learning = false});
  final LanguageSkill skill;
  final bool learning;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              skill.name,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          Pill(
            learning
                ? 'Learning · ${levelName(skill.level)}'
                : levelName(skill.level),
            color: learning ? scheme.tertiary : scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// A tab whose feature is still being built. Says so plainly.
class ComingSoonTab extends StatelessWidget {
  const ComingSoonTab({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
  });

  final String icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        PageBody(
          maxWidth: 640,
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 18),
              Panel(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: scheme.secondary,
                      child: Glyph(icon, size: 26, color: scheme.onSecondary),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      text,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Pill('Coming soon'),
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
