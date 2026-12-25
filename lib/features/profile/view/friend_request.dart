import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/language/language.dart';
import '../../../core/network/api_client.dart';
import '../../../core/widgets/brand.dart';
import '../../chat/friend_chat.dart';
import '../../learn/learn_cubit.dart';
import '../../safety/safety_repository.dart';

Future<bool> _ask(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;

Future<bool> confirmAccept(BuildContext context, String nickname) => _ask(
  context,
  title: tr('Accept request?'),
  text: tr('You and {name} will be able to see each other’s real names.', {
    'name': nickname,
  }),
  yes: tr('Accept'),
);

Future<bool> confirmRemove(BuildContext context, String name) => _ask(
  context,
  title: tr('Remove friend?'),
  text: tr(
    'You and {name} will only see each other’s nicknames, and your messages will be deleted for both of you.',
    {'name': name},
  ),
  yes: tr('Remove'),
);

/// Asks to be friends with the partner of a call, and says what came of it.
Future<void> requestFriend(
  BuildContext context,
  String sessionId,
  String nickname,
) async {
  final api = context.read<SafetyRepository>().api;
  final yes = await _ask(
    context,
    title: tr('Add {name}?', {'name': nickname}),
    text: tr(
      'You’ll both see each other’s real names after the request is accepted.',
    ),
    yes: tr('Send request'),
  );
  if (!yes || !context.mounted) return;
  String message;
  try {
    final sent = await api.post('friends', {'sessionId': sessionId});
    // They had asked first, so this was the answer.
    message = sent is Map && sent['state'] == 'friends'
        ? tr('You and {name} are friends now.', {'name': nickname})
        : tr('Request sent. We’ll tell you when {name} accepts.', {
            'name': nickname,
          });
  } on ApiException catch (e) {
    message = e.message;
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// On the summary of a call: a button to become friends, then how far that is.
/// It follows what the partner does, who is often looking at the same page.
class FriendAfterCall extends StatefulWidget {
  const FriendAfterCall({
    super.key,
    required this.sessionId,
    required this.name,
  });

  final String sessionId, name;

  @override
  State<FriendAfterCall> createState() => _FriendAfterCallState();
}

class _FriendAfterCallState extends State<FriendAfterCall> {
  late final ApiClient api = context.read<SafetyRepository>().api;
  late final ChatInbox? inbox = context.read<ChatInbox?>();
  StreamSubscription<FriendNews>? _news;
  late final Timer _timer;

  /// The friendship or the request for one; null when there is neither.
  String? id;
  ContactState? state;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _news = inbox?.stream.listen((_) => _load());
    // For a phone without notifications.
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (state != ContactState.friends &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _load();
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _news?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final now = await api.get('friends/call/${widget.sessionId}') as Map;
      if (!mounted) return;
      setState(() {
        id = now['id'] as String?;
        state = ContactState.values.asNameMap()[now['state']];
      });
    } on ApiException {
      // The button works without knowing, and says what the matter is.
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => busy = true);
    await action();
    await _load();
    if (mounted) setState(() => busy = false);
  }

  Future<void> _add() =>
      _run(() => requestFriend(context, widget.sessionId, widget.name));

  Future<void> _accept() async {
    if (!await confirmAccept(context, widget.name) || !mounted) return;
    await _run(() async {
      try {
        await api.put('friends/$id', {'action': 'accept'});
        unawaited(inbox?.refresh());
      } on ApiException catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final values = {'name': widget.name};
    return switch (state) {
      null => OutlinedButton.icon(
        onPressed: busy ? null : _add,
        icon: const Icon(Icons.person_add_alt),
        label: Text(tr('Add friend')),
      ),
      ContactState.sent => _Status(
        icon: Icons.schedule_rounded,
        title: tr('Request sent to {name}', values),
        text: tr(
          'They can see it on their Friends page. We’ll tell you when they accept.',
        ),
      ),
      ContactState.received => _Status(
        icon: Icons.person_add_alt,
        title: tr('{name} wants to be friends', values),
        text: tr('You can also answer later on your Friends page.'),
        action: FilledButton(
          onPressed: busy ? null : _accept,
          child: Text(tr('Accept')),
        ),
      ),
      ContactState.friends => _Status(
        icon: Icons.check_circle_outline_rounded,
        title: tr('You and {name} are friends now.', values),
        action: OutlinedButton(
          onPressed: () =>
              context.push(Routes.chat(id!), extra: context.read<LearnCubit>()),
          child: Text(tr('Chat')),
        ),
      ),
    };
  }
}

class _Status extends StatelessWidget {
  const _Status({
    required this.icon,
    required this.title,
    this.text,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 22, color: scheme.tertiary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (text != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          text!,
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (action != null) ...[const SizedBox(height: 12), action!],
          ],
        ),
      ),
    );
  }
}
