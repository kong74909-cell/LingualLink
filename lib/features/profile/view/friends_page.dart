import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/language/language.dart';
import '../../../core/network/api_client.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/widgets.dart';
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

class FriendsPage extends StatefulWidget {
  const FriendsPage({super.key});
  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  List<Map<String, dynamic>>? contacts;
  bool busy = false;
  String? error;
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    load();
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
    super.dispose();
  }

  Future<void> load([String? id, String? action]) async {
    if (busy) return;
    final api = context.read<SafetyRepository>().api;
    setState(() {
      busy = true;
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
      if (mounted) setState(() => busy = false);
    }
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
                ? tr('You and {name} will only see each other’s nicknames.', {
                    'name': row['nickname'] as String,
                  })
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

  Widget group(String key, String label) {
    final rows = contacts!.where((r) => r['state'] == key);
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
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Panel(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  UserAvatar(
                    name: (r['name'] ?? r['nickname']) as String,
                    url: r['avatarUrl'] as String?,
                    size: 36,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (r['name'] ?? r['nickname']) as String,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          key == 'friends'
                              ? r['nickname'] as String
                              : key == 'sent'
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
                      onPressed: busy ? null : () => act(r, 'accept'),
                      child: Text(tr('Accept')),
                    ),
                  ] else if (key == 'sent')
                    TextButton(
                      onPressed: busy ? null : () => act(r, 'cancel'),
                      child: Text(tr('Cancel')),
                    )
                  else
                    IconButton(
                      tooltip: tr('Remove friend'),
                      onPressed: busy ? null : () => act(r, 'remove'),
                      icon: const Icon(Icons.person_remove_outlined),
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
            if (busy) const LinearProgressIndicator(),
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
