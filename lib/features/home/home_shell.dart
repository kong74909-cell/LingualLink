import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app.dart' show pushSnackBar;
import '../../app/router.dart';
import '../../core/language/language.dart';
import '../../core/storage/offline_store.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session/session_cubit.dart';
import '../chat/friend_chat.dart';
import '../guide/app_guide.dart';
import '../learn/course.dart';
import '../learn/learn_cubit.dart';
import '../learn/learn_page.dart';
import '../learn/offline_banner.dart';
import '../match/match_controller.dart';
import '../match/match_page.dart';
import '../notifications/notices.dart';
import '../notifications/notices_page.dart';
import '../notifications/push_notifications.dart';
import '../profile/data/models.dart';
import '../profile/view/profile_tab.dart';
import '../progress/progress_tab.dart';
import '../safety/warnings.dart';
import 'home_cards.dart';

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
  final _progress = GlobalKey<ProgressTabState>();

  /// "See all" on Match: Progress, at the list of calls.
  void _showHistory() {
    _select(AppTab.progress);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _progress.currentState?.showHistory(),
    );
  }

  LearnCubit? _learn;
  late final AppLifecycleListener _lifecycle;
  final _subscriptions = <StreamSubscription<Object?>>[];

  void _select(int index) {
    setState(() => _index = index);
    if (index == AppTab.match) context.read<MatchPause>().refresh();
  }

  void _closeGuide() {
    final member = context.read<SessionCubit>().state.profile?.id;
    if (member != null) context.read<AppGuide?>()?.finish(member);
    _select(AppTab.home);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final member = mounted
          ? context.read<SessionCubit>().state.profile?.id
          : null;
      if (member != null) context.read<AppGuide?>()?.begin(member);
    });
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _learn?.reconnect();
        if (_index == AppTab.match) context.read<MatchPause>().refresh();
      },
    );
    _subscriptions.add(context.read<Notices>().opened.listen(_onNotice));
    final push = context.read<PushNotifications?>();
    if (push == null) return;
    _subscriptions
      ..add(push.received.listen(_onReceived))
      ..add(push.opened.listen(_onOpened));
    // A notification tapped while the app was closed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final message = push.takeLaunchMessage();
      if (message != null && mounted) _onOpened(message);
    });
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _lifecycle.dispose();
    super.dispose();
  }

  void _onOpened(PushMessage message) {
    switch (message.type) {
      case PushType.matchFound:
        _select(AppTab.match);
      case PushType.mission:
        _learn?.sync();
        _select(AppTab.learn);
      case PushType.friendMessage:
        final chat = message.chat;
        context.go(
          chat == null ? Routes.friends : Routes.chat(chat),
          extra: _learn,
        );
      case PushType.friendRequest || PushType.friendAccepted:
        context.go(Routes.friends, extra: _learn);
      case PushType.announcement || PushType.report:
        context.go(Routes.notices);
      case PushType.warning:
        context.go(Routes.home);
    }
  }

  /// Tapped under the bell. Back leads there again, except from a tab.
  void _onNotice(Notice notice) {
    switch (notice.type) {
      case NoticeType.mission:
        _learn?.sync();
        _select(AppTab.learn);
        context.go(Routes.home);
      case NoticeType.friendMessage when notice.chat != null:
        context.push(Routes.chat(notice.chat!), extra: _learn);
      case NoticeType.friendMessage ||
          NoticeType.friendRequest ||
          NoticeType.friendAccepted:
        context.push(Routes.friends, extra: _learn);
      default:
        return;
    }
  }

  void _onReceived(PushMessage message) {
    // A partner found needs no banner while the app is open: the search page
    // shows them, and a banner would cover the buttons of the call.
    switch (message.type) {
      case PushType.mission:
        _learn?.sync();
      case PushType.friendMessage ||
          PushType.friendRequest ||
          PushType.friendAccepted ||
          PushType.announcement:
        // Only over the tabs: not over a call, nor over the chat itself.
        if (ModalRoute.of(context)?.isCurrent != true) return;
      default:
        return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      pushSnackBar(
        message,
        action: SnackBarAction(
          label: tr('View'),
          onPressed: () => _onOpened(message),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = context.select((SessionCubit c) => c.state.profile);
    if (profile == null) return const SizedBox.shrink();
    final warning = context.select((Warnings w) => w.state.firstOrNull);
    // A warning comes first: the guide waits until it has been read.
    final guide = warning == null ? context.watch<AppGuide?>()?.state : null;
    final index = guide ?? _index;
    return BlocProvider(
      // Showing a city changes nothing about learning, so the tabs stay as
      // they are.
      key: ValueKey(profile.withLocation(null)),
      create: (context) => _learn = LearnCubit(
        context.read<LearnRepository?>(),
        profile,
        store: context.read<OfflineStore?>(),
        onOnline: () {
          context.read<SessionCubit>().refreshSaved();
          context.read<Warnings>().reconnected();
        },
      )..sync(),
      child: PopScope(
        // Android back returns to Home before it leaves the app.
        canPop: _index == AppTab.home && guide == null,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          guide == null ? _select(AppTab.home) : _closeGuide();
        },
        child: Stack(
          children: [
            ExcludeFocus(
              excluding: warning != null || guide != null,
              child: Scaffold(
                body: SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      const OfflineBanner(),
                      Expanded(
                        child: IndexedStack(
                          index: index,
                          children: [
                            for (final (i, tab) in [
                              HomeTab(onOpenTab: _select),
                              MatchTab(onHistory: _showHistory),
                              const LearnTab(),
                              ProgressTab(
                                key: _progress,
                                active: index == AppTab.progress,
                                onLearn: () => _select(AppTab.learn),
                              ),
                              const ProfileTab(),
                            ].indexed)
                              // Nothing moves in a tab that is not shown.
                              TickerMode(enabled: i == index, child: tab),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                bottomNavigationBar: LinguaTabBar(
                  tabs: AppTab.all,
                  index: index,
                  onSelect: _select,
                  unread: {
                    AppTab.profile: context.watch<ChatInbox>().state.total,
                  },
                ),
              ),
            ),
            if (guide != null)
              Positioned.fill(
                child: BlockSemantics(
                  child: GuideOverlay(
                    tab: guide,
                    tabs: AppTab.all,
                    onTab: (tab) {
                      _select(tab);
                      context.read<AppGuide>().show(tab);
                    },
                    onClose: _closeGuide,
                  ),
                ),
              ),
            // A call or another page stays above it until the member is back.
            if (warning != null)
              Positioned.fill(
                child: BlockSemantics(
                  child: WarningPage(warning, key: ValueKey(warning.id)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Figma "04 Home": finding a partner, then what to practise next. It shows
/// only what the app really knows.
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
    final book = context.watch<LearnCubit>();

    final page = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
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
                        Text(
                          tr('Ready to talk today?'),
                          style: const TextStyle(
                            fontSize: 23,
                            letterSpacing: -.9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const NoticeBell(),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: tr('Your profile'),
                    child: InkResponse(
                      radius: 28,
                      onTap: () => onOpenTab(AppTab.profile),
                      child: SizedBox.square(
                        dimension: 48,
                        child: Center(
                          child: UserAvatar(
                            name: profile.displayName,
                            url: profile.avatarUrl,
                            size: 44,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              PipWithBubble(
                compact: true,
                bubble: SpeechBubble(
                  title: hello.phrase,
                  subtitle: tr(hello.meaning),
                ),
              ),
              const SizedBox(height: 8),
              _MatchCard(
                learning: target,
                onQuickMatch: () => quickMatch(context, profile),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _StatTile(
                    icon: 'Clock507',
                    value: _minutes(profile.weeklyGoalMinutes),
                    label: tr('Weekly goal'),
                    onTap: () => onOpenTab(AppTab.progress),
                  ),
                  const SizedBox(width: 8),
                  _StatTile(
                    icon: 'Languages2266',
                    value: '${profile.learning.length}',
                    label: tr('Learning'),
                    onTap: () => onOpenTab(AppTab.learn),
                  ),
                  const SizedBox(width: 8),
                  _StatTile(
                    icon: 'Star1659',
                    value: '${profile.interests.length}',
                    label: tr('Interests'),
                    onTap: () => context.push(Routes.interests),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              HomeCards(onProgress: () => onOpenTab(AppTab.progress)),
              const SizedBox(height: 22),
              const _PlacesCard(),
              const SizedBox(height: 22),
              SectionHeading(tr('Your languages')),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    for (final s in profile.learning)
                      _SkillRow(
                        skill: s,
                        learning: true,
                        progress: _progress(book, s),
                        onTap: () {
                          book.select(s);
                          onOpenTab(AppTab.learn);
                        },
                      ),
                    for (final s in profile.speaks) _SkillRow(skill: s),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
    if (book.repo == null) return page;
    return RefreshIndicator(onRefresh: book.refresh, child: page);
  }

  /// "10 XP · Lessons done: 1", or null for a language without lessons.
  static String? _progress(LearnCubit book, LanguageSkill skill) {
    final code = skill.code;
    if (!book.loaded || !Course.languages.containsKey(code)) return null;
    final lessons = book.lessons.keys.where((k) => k.startsWith('$code:'));
    return '${book.xp[code] ?? 0} XP · ${tr('Lessons done')}: ${lessons.length}';
  }

  static String _minutes(int? m) {
    if (m == null) return '–';
    return m < 60 ? tr('{n}m', {'n': m}) : tr('{n}h', {'n': m ~/ 60});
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
              tr('Learning {language} · {level}', {
                'language': tr(learning!.name),
                'level': levelName(learning!.level),
              }),
              style: const TextStyle(fontSize: 13, color: ink),
            ),
          const SizedBox(height: 8),
          Text(
            tr('Find a speaking partner now'),
            style: const TextStyle(
              fontSize: 22,
              height: 1.2,
              letterSpacing: -.6,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr('Practise your target language or help another learner.'),
            style: const TextStyle(fontSize: 13, color: ink),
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
            label: Text(tr('Quick Match')),
          ),
        ],
      ),
    );
  }
}

/// Opens the map of public places to practise at.
class _PlacesCard extends StatelessWidget {
  const _PlacesCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TapPanel(
      key: const ValueKey('home-places'),
      onTap: () => context.push(Routes.places),
      child: Row(
        children: [
          Icon(Icons.map_outlined, color: scheme.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Nearby facilities'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('Libraries, cafés and more to practise at'),
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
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
    required this.onTap,
  });

  final String icon;
  final String value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Semantics(
        button: true,
        label: '$label: $value',
        excludeSemantics: true,
        onTap: onTap,
        child: TapPanel(
          padding: const EdgeInsets.all(13),
          color: scheme.surfaceContainerLow,
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Glyph(icon, size: 18, color: scheme.tertiary),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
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
  const _SkillRow({
    required this.skill,
    this.learning = false,
    this.progress,
    this.onTap,
  });
  final LanguageSkill skill;
  final bool learning;
  final String? progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(skill.name),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (progress != null)
                    Text(
                      progress!,
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Pill(
              learning
                  ? tr('Learning · {level}', {'level': levelName(skill.level)})
                  : levelName(skill.level),
              color: learning ? scheme.tertiary : scheme.onSurfaceVariant,
            ),
            // Keeps the labels in line, with and without an arrow.
            SizedBox(
              width: 22,
              child: onTap == null
                  ? null
                  : Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
