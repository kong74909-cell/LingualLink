import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/language/language.dart';
import '../../core/validation/validators.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import 'announcements.dart';

/// The bell at the top of Home, with the number of new announcements.
class AnnouncementBell extends StatelessWidget {
  const AnnouncementBell({super.key});

  @override
  Widget build(BuildContext context) {
    final unread = context.select((Announcements a) => a.state.unread);
    return Stack(
      children: [
        IconButton(
          key: const ValueKey('announcement-bell'),
          tooltip: tr('Announcements'),
          onPressed: () {
            // The banner of a new one says what the page says.
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            context.push(Routes.announcements);
          },
          icon: const Icon(Icons.notifications_none_rounded, size: 26),
        ),
        if (unread > 0)
          Positioned(
            top: 4,
            right: 4,
            child: IgnorePointer(child: CountBadge(unread)),
          ),
      ],
    );
  }
}

/// Everything the admins announced, newest first. Announcements are written in
/// English, and so is this page, whatever the app's language is.
class AnnouncementsPage extends StatefulWidget {
  const AnnouncementsPage({super.key});

  @override
  State<AnnouncementsPage> createState() => _AnnouncementsPageState();
}

class _AnnouncementsPageState extends State<AnnouncementsPage> {
  late final Announcements _news = context.read<Announcements>();

  /// What had been seen when the page opened: later ones are marked "New" for
  /// as long as it is open.
  DateTime? _seen;

  @override
  void initState() {
    super.initState();
    _seen = _news.state.seen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _news.markSeen();
      unawaited(_news.refresh());
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: 13.5,
      height: 1.4,
      color: scheme.onSurfaceVariant,
    );
    return Scaffold(
      body: SafeArea(
        child: BlocConsumer<Announcements, AnnouncementsState>(
          // One that arrives while the page is open has been seen as well.
          listener: (_, state) {
            // Null when a notification started the app at this page.
            _seen ??= state.seen;
            _news.markSeen();
          },
          builder: (context, state) => RefreshIndicator(
            onRefresh: _news.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                PageBody(
                  padding: const EdgeInsets.fromLTRB(22, 14, 22, 26),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          RoundBackButton(onPressed: () => context.pop()),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: const Text(
                                'Announcements',
                                style: TextStyle(
                                  fontSize: 20,
                                  letterSpacing: -.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      if (state.failed) ...[
                        Text(
                          state.loaded
                              ? "Can't reach LinguaLink. Newer announcements "
                                    'may be missing.'
                              : 'The announcements could not be loaded. Check '
                                    'your internet connection.',
                          style: muted,
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: _news.refresh,
                            child: const Text('Try again'),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (state.loaded && state.items.isEmpty)
                        Panel(
                          child: Text(
                            'No announcements yet. News from the LinguaLink '
                            'team appears here.',
                            style: muted,
                          ),
                        )
                      else if (!state.loaded && !state.failed)
                        const Padding(
                          padding: EdgeInsets.only(top: 40),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      for (final a in state.items) ...[
                        _Card(a, fresh: AnnouncementsState.isAfter(a, _seen)),
                        const SizedBox(height: 12),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.announcement, {required this.fresh});
  final Announcement announcement;
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  englishDate(announcement.sentAt.toLocal()),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (fresh) Pill('New', color: scheme.tertiary),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            announcement.title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          SelectableText(
            announcement.body,
            style: const TextStyle(fontSize: 14, height: 1.45),
          ),
        ],
      ),
    );
  }
}
