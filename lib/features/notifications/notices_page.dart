import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../core/language/language.dart';
import '../../core/validation/validators.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import 'notices.dart';

/// The bell at the top of Home, with the number of new notices.
class NoticeBell extends StatelessWidget {
  const NoticeBell({super.key});

  @override
  Widget build(BuildContext context) {
    final unread = context.select((Notices n) => n.state.unread);
    return Stack(
      children: [
        IconButton(
          key: const ValueKey('notification-bell'),
          tooltip: tr('Notifications'),
          onPressed: () {
            // The banner of a new one says what the page says.
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            context.push(Routes.notices);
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

/// Everything there is to tell the member, newest first. What an admin wrote
/// is in English, whatever the app's language is.
class NoticesPage extends StatefulWidget {
  const NoticesPage({super.key});

  @override
  State<NoticesPage> createState() => _NoticesPageState();
}

class _NoticesPageState extends State<NoticesPage> {
  late final Notices _notices = context.read<Notices>();

  /// What had been seen when the page opened: later ones are marked "New" for
  /// as long as it is open.
  DateTime? _seen;

  @override
  void initState() {
    super.initState();
    _seen = _notices.state.seen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _notices.markSeen();
      unawaited(_notices.refresh());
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
        child: BlocConsumer<Notices, NoticesState>(
          // One that arrives while the page is open has been seen as well.
          listener: (_, state) {
            // Null when a notification started the app at this page.
            _seen ??= state.seen;
            _notices.markSeen();
          },
          builder: (context, state) {
            final read = state.items.where((n) => !n.isNew(_seen)).toList();
            return RefreshIndicator(
              onRefresh: _notices.refresh,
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
                                child: Text(
                                  tr('Notifications'),
                                  style: const TextStyle(
                                    fontSize: 20,
                                    letterSpacing: -.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (read.isNotEmpty)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              key: const ValueKey('clear-read'),
                              onPressed: () => _notices.dismiss(read),
                              icon: const Icon(
                                Icons.done_all_rounded,
                                size: 18,
                              ),
                              label: Text(tr('Clear read')),
                            ),
                          ),
                        const SizedBox(height: 8),
                        if (state.failed) ...[
                          Text(
                            tr(
                              state.loaded
                                  ? "Can't reach LinguaLink. Newer notifications may be missing."
                                  : 'Your notifications could not be loaded. Check your internet connection.',
                            ),
                            style: muted,
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: _notices.refresh,
                              child: Text(tr('Try again')),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (state.loaded && state.items.isEmpty)
                          Panel(
                            child: Text(
                              tr(
                                'Nothing here right now. Messages from friends, new missions and news from the LinguaLink team appear here.',
                              ),
                              style: muted,
                            ),
                          )
                        else if (!state.loaded && !state.failed)
                          const Padding(
                            padding: EdgeInsets.only(top: 40),
                            child: Center(child: CircularProgressIndicator()),
                          ),
                        for (final n in state.items) ...[
                          _Card(
                            n,
                            key: ValueKey(n.id),
                            fresh: n.isNew(_seen),
                            onDismiss: () => _notices.dismiss([n]),
                            onOpen: _opens(n) ? () => _notices.open(n) : null,
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// The others say everything there is to say.
  static bool _opens(Notice n) => switch (n.type) {
    NoticeType.mission ||
    NoticeType.friendRequest ||
    NoticeType.friendAccepted ||
    NoticeType.friendMessage => true,
    _ => false,
  };
}

/// The words of a notice: what the app says, and what an admin wrote.
({IconData icon, String title, String? body, String? quote}) _words(Notice n) =>
    switch (n.type) {
      NoticeType.announcement => (
        icon: Icons.campaign_outlined,
        title: n.title ?? '',
        body: null,
        quote: n.body,
      ),
      NoticeType.mission => (
        icon: Icons.school_outlined,
        title: tr(n.deck ? 'New vocabulary deck' : 'New mission'),
        body: n.title,
        quote: null,
      ),
      NoticeType.report => (
        icon: Icons.flag_outlined,
        title: tr('Report reviewed'),
        body: tr('Thanks for your report. Our team has reviewed it.'),
        quote: null,
      ),
      NoticeType.warning => (
        icon: Icons.warning_amber_rounded,
        title: tr('A warning from the moderators'),
        body: null,
        quote: n.body,
      ),
      NoticeType.appeal => (
        icon: Icons.gavel_rounded,
        title: tr('Your appeal was not accepted'),
        body: n.body == null ? null : tr('Reply from the moderators'),
        quote: n.body,
      ),
      NoticeType.restored => (
        icon: Icons.verified_user_outlined,
        title: tr('Welcome back'),
        body: tr('Your suspension has been lifted. You can practise again.'),
        quote: null,
      ),
      NoticeType.friendRequest => (
        icon: Icons.person_add_alt_1_outlined,
        title: tr('New friend request'),
        body: tr('{name} wants to be friends', {'name': n.name ?? ''}),
        quote: null,
      ),
      NoticeType.friendAccepted => (
        icon: Icons.people_outline_rounded,
        title: tr('Friend request accepted'),
        body: tr('You and {name} are friends now.', {'name': n.name ?? ''}),
        quote: null,
      ),
      NoticeType.friendMessage => (
        icon: Icons.chat_bubble_outline_rounded,
        title: tr('New message'),
        body: '${n.name ?? ''} · ${tr('{n} unread', {'n': n.count})}',
        quote: null,
      ),
    };

class _Card extends StatelessWidget {
  const _Card(
    this.notice, {
    super.key,
    required this.fresh,
    required this.onDismiss,
    this.onOpen,
  });

  final Notice notice;
  final bool fresh;
  final VoidCallback onDismiss;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final words = _words(notice);
    final at = notice.time.toLocal();
    final today = DateUtils.isSameDay(at, DateTime.now());
    return Panel(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(19),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(words.icon, size: 18, color: scheme.tertiary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      today ? displayTime(context, at) : displayDate(at),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (fresh) Pill(tr('New'), color: scheme.tertiary),
                  IconButton(
                    key: ValueKey('dismiss-${notice.id}'),
                    tooltip: tr('Dismiss'),
                    onPressed: onDismiss,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            words.title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (words.body case final body?) ...[
                            const SizedBox(height: 4),
                            Text(
                              body,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.45,
                                // Only says whose words come next.
                                color: words.quote == null
                                    ? null
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          if (words.quote case final quote?) ...[
                            const SizedBox(height: 6),
                            SelectableText(
                              quote,
                              style: const TextStyle(
                                fontSize: 14,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (onOpen != null) ...[
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
