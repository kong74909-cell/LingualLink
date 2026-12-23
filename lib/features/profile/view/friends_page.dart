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

Future<void> requestFriend(
  BuildContext context,
  String sessionId,
  String nickname,
) async {
  final api = context.read<SafetyRepository>().api;
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr('Add {name}?', {'name': nickname})),
      content: Text(
        tr(
          'You’ll both see each other’s real names after the request is accepted.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(tr('Send request')),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  String message;
  try {
    await api.post('friends', {'sessionId': sessionId});
    message = tr('Friend request sent.');
  } on ApiException catch (e) {
    message = e.message;
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Friends with their last message, and requests in both directions.
class FriendsPage extends StatefulWidget {
  const FriendsPage({super.key, this.learn});

  /// Passed on to the chats, to save words from messages.
  final LearnCubit? learn;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  List<Map<String, dynamic>>? contacts;
  bool busy = false;

  /// A request is being answered, cancelled or a friend removed.
  bool acting = false;
  Future<void>? _loading;
  String? error;
  late final Timer timer;
  late final LearnCubit? learn;
  final inbox = <StreamSubscription<dynamic>>[];
  @override
  void initState() {
    super.initState();
    learn = widget.learn;
    load();
    // A message arrived, or was read in a chat opened from a notification.
    if (context.read<ChatInbox?>() case final chats?) {
      inbox
        ..add(chats.stream.listen((_) => load()))
        ..add(chats.closed.listen(_chatClosed));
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
    for (final s in inbox) {
      s.cancel();
    }
    super.dispose();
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
      error = null;
    });
    try {
      if (id != null) await api.put('friends/$id', {'action': action});
      final data = await api.get('friends');
      contacts = (data['contacts'] as List).cast<Map<String, dynamic>>();
    } on ApiException catch (e) {
      error = e.message;
      contacts = null;
    } finally {
      busy = acting = false;
      if (mounted) setState(() {});
    }
  }

  /// Shows what was last said at once: reading the whole list takes seconds.
  void _chatClosed(({String id, ChatMessage? last}) chat) {
    final row = contacts?.where((r) => r['id'] == chat.id).firstOrNull;
    if (chat.last case final last? when row != null) {
      setState(() {
        row['unread'] = 0;
        row['last'] = {
          'mine': last.mine,
          'text': last.text,
          'at': last.at.toUtc().toIso8601String(),
        };
      });
    }
    load();
  }

  Future<void> act(Map<String, dynamic> row, String action) async {
    if (action == 'remove' || action == 'accept') {
      final remove = action == 'remove';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(remove ? tr('Remove friend?') : tr('Accept request?')),
          content: Text(
            remove
                ? tr(
                    'You and {name} will only see each other’s nicknames, and your messages will be deleted for both of you.',
                    {'name': row['name'] as String},
                  )
                : tr(
                    'You and {name} will be able to see each other’s real names.',
                    {'name': row['nickname'] as String},
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(remove ? tr('Remove') : tr('Accept')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await load(row['id'] as String, action);
  }

  /// A friend with the last message; a tap opens the chat.
  Widget friend(Map<String, dynamic> r) {
    final scheme = Theme.of(context).colorScheme;
    final name = r['name'] as String, nickname = r['nickname'] as String;
    final unread = r['unread'] as int? ?? 0;
    final last = r['last'] as Map<String, dynamic>?;
    final muted = TextStyle(fontSize: 13, color: scheme.onSurfaceVariant);
    final preview = switch (last) {
      null => tr('Tap to start chatting'),
      {'text': null} => tr("This message can't be read any more."),
      {'mine': true, 'text': final String text} => tr('You: {text}', {
        'text': text,
      }),
      _ => last['text'] as String,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: TapPanel(
        key: ValueKey('friend-${r['id']}'),
        onTap: () => context.push(Routes.chat(r['id'] as String), extra: learn),
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          children: [
            UserAvatar(name: name, url: r['avatarUrl'] as String?, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // On a narrow screen the nickname gives way first.
                  Text.rich(
                    TextSpan(
                      text: name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      children: [
                        TextSpan(
                          text: '  $nickname',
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: unread > 0
                        ? muted.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          )
                        : muted,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (last != null)
                  Text(
                    messageTime(
                      context,
                      DateTime.parse(last['at'] as String).toLocal(),
                    ),
                    style: muted.copyWith(fontSize: 12),
                  ),
                if (unread > 0) ...[
                  const SizedBox(height: 5),
                  CountBadge(unread),
                ],
              ],
            ),
            PopupMenuButton<String>(
              tooltip: tr('More'),
              enabled: !busy,
              icon: Icon(Icons.more_vert, color: scheme.onSurfaceVariant),
              onSelected: (action) => act(r, action),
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

  Widget group(String key, String label) {
    final rows = contacts!.where((r) => r['state'] == key).toList();
    if (key == 'friends') {
      String at(Map<String, dynamic> r) =>
          (r['last'] as Map?)?['at'] as String? ?? '';
      // Whoever wrote last comes first; the others stay in order of nickname.
      rows.sort(
        (a, b) => switch (at(b).compareTo(at(a))) {
          0 => (a['nickname'] as String).compareTo(b['nickname'] as String),
          final order => order,
        },
      );
    }
    if (rows.isEmpty && key != 'friends') return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 20),
        Text(
          '$label · ${rows.length}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        if (rows.isEmpty)
          Panel(
            child: Text(
              tr(
                'After a call, tap Add friend in the summary or select a call in Progress → History.',
              ),
            ),
          ),
        if (key == 'friends')
          for (final r in rows) friend(r)
        else
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Panel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    UserAvatar(name: r['nickname'] as String, size: 36),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r['nickname'] as String,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            key == 'sent'
                                ? tr('Pending')
                                : tr('Friend request'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (key == 'received') ...[
                      IconButton(
                        tooltip: tr('Reject'),
                        onPressed: busy ? null : () => act(r, 'reject'),
                        icon: const Icon(Icons.close),
                      ),
                      FilledButton.tonal(
                        style: const ButtonStyle(
                          padding: WidgetStatePropertyAll(
                            EdgeInsets.symmetric(horizontal: 14),
                          ),
                        ),
                        onPressed: busy ? null : () => act(r, 'accept'),
                        child: Text(tr('Accept')),
                      ),
                    ] else
                      TextButton(
                        onPressed: busy ? null : () => act(r, 'cancel'),
                        child: Text(tr('Cancel')),
                      ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('Friends')),
      actions: [
        IconButton(
          tooltip: tr('Refresh'),
          onPressed: busy ? null : () => load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: () => load(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Text(tr('Only friends can see your real name.')),
            SizedBox(
              height: 4,
              child: acting || (busy && contacts == null)
                  ? const LinearProgressIndicator()
                  : null,
            ),
            if (error != null)
              ErrorBanner(
                error!,
                action: TextButton(
                  onPressed: () => load(),
                  child: Text(tr('Retry')),
                ),
              ),
            if (contacts != null) ...[
              group('received', tr('Requests')),
              group('friends', tr('Friends')),
              group('sent', tr('Sent requests')),
            ],
          ],
        ),
      ),
    ),
  );
}
