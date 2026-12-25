import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/language/language.dart';
import '../../../core/network/api_client.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/widgets.dart';
import '../../chat/friend_chat.dart';
import '../../chat/friend_chat_page.dart' show messageTime;
import '../../learn/learn_cubit.dart';
import '../../safety/safety_repository.dart';
import 'friend_request.dart';

/// Friends with their last message, and requests in both directions.
class FriendsPage extends StatefulWidget {
  const FriendsPage({super.key, this.learn});

  /// Passed on to the chats, to save words from messages.
  final LearnCubit? learn;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  /// With more friends than this there is a box to search them.
  static const _searchFrom = 8;

  late final ChatInbox? inbox = context.read<ChatInbox?>();

  /// What the page showed last time, until the list has been read again.
  late List<Contact>? contacts = inbox?.contacts;

  /// Friends who accepted since the member last looked. They stay marked for
  /// as long as the page is open.
  final _fresh = <String>{};
  final _search = TextEditingController();
  bool busy = false;

  /// A request is being answered, cancelled or a friend removed.
  bool acting = false;
  Future<void>? _loading;
  String? error;
  late final Timer timer;
  final _subscriptions = <StreamSubscription<dynamic>>[];

  @override
  void initState() {
    super.initState();
    load();
    if (inbox case final inbox?) {
      var before = inbox.state;
      _subscriptions
        // A message, a request or an answer arrived.
        ..add(
          inbox.stream.listen((now) {
            final more = now.moreThan(before);
            before = now;
            if (more) load();
          }),
        )
        ..add(inbox.closed.listen(_chatClosed));
    }
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        load();
      }
    });
  }

  @override
  void dispose() {
    timer.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _search.dispose();
    super.dispose();
  }

  void _show(List<Contact> rows) {
    if (!mounted) return;
    inbox?.contacts = rows;
    setState(() => contacts = rows);
  }

  /// Reads the list again, after doing [action] if there is one. Reading twice
  /// at once is no use, but an action waits for its turn.
  Future<void> load([String? id, String? action]) async {
    if (id == null && busy) return;
    while (busy) {
      await _loading;
    }
    if (mounted) await (_loading = _load(id, action));
  }

  Future<void> _load(String? id, String? action) async {
    final api = context.read<SafetyRepository>().api;
    setState(() {
      busy = true;
      acting = id != null;
    });
    String? failed;
    if (id != null) {
      try {
        await api.put('friends/$id', {'action': action});
        // Shown at once: reading the whole list takes seconds.
        _show([
          for (final c in contacts ?? const <Contact>[])
            if (c.id != id) c else if (action == 'accept') c.accepted(),
        ]);
        unawaited(inbox?.refresh());
      } on ApiException catch (e) {
        failed = e.message;
      }
      if (mounted) setState(() => acting = false);
    }
    try {
      final data = await api.get('friends') as Map;
      _show([
        for (final c in data['contacts'] as List)
          Contact.fromJson(c as Map<String, dynamic>),
      ]);
      unawaited(_seen(api));
    } on ApiException catch (e) {
      // What was read before stays on the page.
      failed ??= e.message;
    }
    busy = false;
    if (mounted) setState(() => error = failed);
  }

  /// The badge goes once the member has seen who accepted.
  Future<void> _seen(ApiClient api) async {
    final fresh = [
      for (final c in contacts ?? const <Contact>[])
        if (c.fresh && _fresh.add(c.id)) c.id,
    ];
    if (fresh.isEmpty) return;
    try {
      for (final id in fresh) {
        await api.put('friends/$id', {'action': 'seen'});
      }
      await inbox?.refresh();
    } on ApiException {
      // Marked again the next time the page opens.
    }
  }

  /// Shows what was last said at once: reading the whole list takes seconds.
  void _chatClosed(({String id, ChatMessage? last}) chat) {
    if (chat.last case final last?) {
      _show([
        for (final c in contacts ?? const <Contact>[])
          c.id == chat.id ? c.read(last) : c,
      ]);
    }
    load();
  }

  Future<void> _act(Contact c, String action) async {
    final sure = switch (action) {
      'accept' => confirmAccept(context, c.nickname),
      'remove' => confirmRemove(context, c.name),
      _ => null,
    };
    if (await sure ?? true) await load(c.id, action);
  }

  List<Contact> _of(ContactState state) => [
    for (final c in contacts ?? const <Contact>[])
      if (c.state == state) c,
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              PageBody(
                maxWidth: 640,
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
                              tr('Friends'),
                              style: const TextStyle(
                                fontSize: 20,
                                letterSpacing: -.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Refresh'),
                          onPressed: busy ? null : load,
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                      ],
                    ),
                    SizedBox(
                      height: 20,
                      child: acting || (busy && error != null)
                          ? const Center(child: LinearProgressIndicator())
                          : null,
                    ),
                    if (error != null) ...[
                      ErrorBanner(
                        error!,
                        action: TextButton(
                          onPressed: busy ? null : load,
                          child: Text(tr('Retry')),
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                    if (contacts == null && busy)
                      const Padding(
                        padding: EdgeInsets.only(top: 60),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (contacts?.isEmpty ?? false)
                      ..._nobody(scheme)
                    else if (contacts != null) ...[
                      ..._received(_of(ContactState.received), scheme),
                      ..._friends(_of(ContactState.friends), scheme),
                      ..._sent(_of(ContactState.sent), scheme),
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

  List<Widget> _nobody(ColorScheme scheme) => [
    PipWithBubble(
      compact: true,
      bubble: SpeechBubble(
        title: tr('No friends yet'),
        subtitle: tr('Practise with someone, then add them.'),
      ),
    ),
    const SizedBox(height: 18),
    Panel(child: Text(_howTo)),
    _privacy(scheme),
  ];

  String get _howTo => tr(
    'After a call, tap Add friend in the summary or select a call in Progress → History.',
  );

  Widget _privacy(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      children: [
        Icon(
          Icons.lock_outline_rounded,
          size: 15,
          color: scheme.onSurfaceVariant,
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            tr('Only friends can see your real name.'),
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    ),
  );

  Widget _heading(String text, int count) => SectionHeading('$text · $count');

  /// Requests to answer, before everything else.
  List<Widget> _received(List<Contact> rows, ColorScheme scheme) => [
    if (rows.isNotEmpty) _heading(tr('Requests'), rows.length),
    for (final c in rows)
      Padding(
        key: ValueKey('request-${c.id}'),
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          color: Color.alphaBlend(
            scheme.primary.withValues(alpha: .1),
            scheme.surfaceContainer,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  UserAvatar(name: c.nickname, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _Lines(
                      c.nickname,
                      tr('Wants to be friends'),
                      at: c.since,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: acting ? null : () => _act(c, 'reject'),
                      child: Text(tr('Reject')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: acting ? null : () => _act(c, 'accept'),
                      child: Text(tr('Accept')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    if (rows.isNotEmpty) const SizedBox(height: 14),
  ];

  List<Widget> _friends(List<Contact> all, ColorScheme scheme) {
    final searching = all.length >= _searchFrom;
    final words = searching ? _search.text.trim().toLowerCase() : '';
    final rows = [
      for (final c in all)
        if (c.name.toLowerCase().contains(words) ||
            c.nickname.toLowerCase().contains(words))
          c,
    ];
    // Whoever wrote last or became a friend last comes first; the others stay
    // in order of nickname.
    final never = DateTime(0);
    rows.sort(
      (a, b) => switch ((b.latest ?? never).compareTo(a.latest ?? never)) {
        0 => a.nickname.compareTo(b.nickname),
        final order => order,
      },
    );
    return [
      _heading(tr('Friends'), all.length),
      if (searching)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: tr('Search friends'),
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        ),
      if (rows.isEmpty)
        Panel(child: Text(all.isEmpty ? _howTo : tr('Nobody by that name.')))
      else
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, c) in rows.indexed) ...[
                if (i > 0) Divider(height: 1, color: scheme.outline),
                _friend(c, scheme),
              ],
            ],
          ),
        ),
      _privacy(scheme),
    ];
  }

  /// A friend with the last message; a tap opens the chat.
  Widget _friend(Contact c, ColorScheme scheme) {
    final muted = TextStyle(fontSize: 13, color: scheme.onSurfaceVariant);
    final fresh = _fresh.contains(c.id) && c.last == null;
    final preview = switch (c.last) {
      null when fresh => tr('Accepted your request. Say hello!'),
      null => tr('Tap to start chatting'),
      (mine: _, text: null, at: _) => tr(
        "This message can't be read any more.",
      ),
      (mine: true, text: final text?, at: _) => tr('You: {text}', {
        'text': text,
      }),
      (mine: false, text: final text?, at: _) => text,
    };
    return InkWell(
      key: ValueKey('friend-${c.id}'),
      borderRadius: BorderRadius.circular(20),
      onTap: () => context.push(Routes.chat(c.id), extra: widget.learn),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 4, 11),
        child: Row(
          children: [
            UserAvatar(name: c.name, url: c.avatarUrl, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // On a narrow screen the nickname gives way first.
                  Text.rich(
                    TextSpan(
                      text: c.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      children: [
                        if (c.nickname != c.name)
                          TextSpan(
                            text: '  ${c.nickname}',
                            style: muted.copyWith(fontWeight: FontWeight.w400),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    preview,
                    maxLines: fresh ? 4 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: c.unread > 0
                        ? muted.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          )
                        : fresh
                        ? muted.copyWith(color: scheme.tertiary)
                        : muted,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (fresh)
                  Semantics(
                    label: tr('New'),
                    child: Container(
                      key: ValueKey('new-${c.id}'),
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                if (c.last case final last?)
                  Text(
                    messageTime(context, last.at),
                    style: muted.copyWith(fontSize: 12),
                  ),
                if (c.unread > 0) ...[
                  const SizedBox(height: 5),
                  CountBadge(c.unread),
                ],
              ],
            ),
            PopupMenuButton<String>(
              tooltip: tr('More'),
              enabled: !acting,
              icon: Icon(Icons.more_vert, color: scheme.onSurfaceVariant),
              onSelected: (action) => _act(c, action),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'remove',
                  child: Text(tr('Remove friend')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _sent(List<Contact> rows, ColorScheme scheme) => [
    if (rows.isNotEmpty) ...[
      const SizedBox(height: 24),
      _heading(tr('Sent requests'), rows.length),
      Panel(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (i, c) in rows.indexed) ...[
              if (i > 0) Divider(height: 1, color: scheme.outline),
              Padding(
                key: ValueKey('sent-${c.id}'),
                padding: const EdgeInsets.fromLTRB(14, 9, 8, 9),
                child: Row(
                  children: [
                    UserAvatar(name: c.nickname, size: 38),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Lines(
                        c.nickname,
                        tr('Waiting for an answer'),
                        at: c.since,
                      ),
                    ),
                    TextButton(
                      onPressed: acting ? null : () => _act(c, 'cancel'),
                      child: Text(tr('Cancel')),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          tr(
            'They can see your request on their Friends page. We’ll tell you when they accept.',
          ),
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
      ),
    ],
  ];
}

/// A nickname, and under it how far a request is and since when.
class _Lines extends StatelessWidget {
  const _Lines(this.name, this.text, {this.at});
  final String name, text;
  final DateTime? at;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 2),
      Text(
        // The time stays in one piece when the line is too long.
        [
          text,
          if (at case final at?)
            messageTime(context, at).replaceAll(' ', '\u00a0'),
        ].join(' · '),
        style: TextStyle(
          fontSize: 13,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );
}
