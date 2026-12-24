import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/network/api_client.dart';
import '../../core/validation/validators.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import 'safety_repository.dart';

/// Profile → Privacy & safety: who you blocked, what is kept, and the rules.
class PrivacySafetyPage extends StatefulWidget {
  const PrivacySafetyPage({super.key});

  @override
  State<PrivacySafetyPage> createState() => _PrivacySafetyPageState();
}

class _PrivacySafetyPageState extends State<PrivacySafetyPage> {
  late final SafetyRepository? repository = context.read<SafetyRepository?>();
  List<BlockedPerson>? people;
  String? error;
  final busy = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = repository;
    if (repo == null) return;
    setState(() => error = null);
    try {
      final list = await repo.blocks();
      if (mounted) setState(() => people = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  Future<void> _unblock(BlockedPerson person) async {
    final messenger = ScaffoldMessenger.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Unblock {name}?', {'name': person.displayName})),
        content: Text(tr('You may be matched with each other again.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Unblock')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => busy.add(person.id));
    try {
      await repository!.unblock(person.id);
      if (!mounted) return;
      setState(() => people?.removeWhere((p) => p.id == person.id));
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tr('{name} is unblocked.', {'name': person.displayName}),
          ),
        ),
      );
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => busy.remove(person.id));
    }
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
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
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
                              tr('Privacy & safety'),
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
                    const SizedBox(height: 26),
                    SectionTitle(tr('Blocked people')),
                    Text(
                      tr(
                        "People you block are never matched with you, and they "
                        "aren't told. To block or report someone, use the "
                        'buttons on the summary after a call.',
                      ),
                      style: muted,
                    ),
                    const SizedBox(height: 12),
                    _blocked(context),
                    const SizedBox(height: 26),
                    SectionTitle(tr('What LinguaLink keeps')),
                    Panel(
                      child: Text(
                        tr(
                          'Who you practised with and when, so a report can '
                          'point to a real call. Audio and video are never '
                          'stored. Chat messages in a call are encrypted while '
                          'they wait on our server, and deleted once delivered '
                          'or when the call ends. Messages between friends are '
                          'encrypted and kept until you stop being friends. '
                          'Your date of birth is never shown to other people. '
                          'You can delete your account, and this with it, in '
                          'Account settings.',
                        ),
                        style: muted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Panel(
                      child: Text(
                        tr(
                          'When you practise saying a word, the speech service '
                          'of your phone (Google on most phones) turns your '
                          'voice into text, and may do so online. LinguaLink '
                          'only keeps which words you said correctly, never a '
                          'recording.',
                        ),
                        style: muted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Panel(
                      child: Text(
                        tr(
                          'Partners see the country of your profile when you '
                          'match and in calls. Your phone finds it when you '
                          'tap Country, and only the country is saved. They '
                          'see your city only after you press Show my city in '
                          'Profile, and you can stop that there at any time. '
                          'LinguaLink saves the city and an area about 11 km '
                          'wide, never your exact position and not where you '
                          'were before. Android asks Google for the name of '
                          'the place, with your position rounded to about '
                          '1 km. The map pictures come from OpenStreetMap, '
                          'which can tell what part of the map is open.',
                        ),
                        style: muted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Panel(
                      child: Text(
                        tr(
                          'Nearby facilities uses your location only while '
                          'that page is open, and only if you allow it. The '
                          'list of places is part of the app, so your location '
                          'stays on this phone and is not saved.',
                        ),
                        style: muted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Panel(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        leading: Glyph('Shield2266', color: scheme.primary),
                        title: Text(tr('Community guidelines')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => showGuidelines(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _blocked(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (repository == null) {
      return Panel(child: Text(tr('Blocked people are not available.')));
    }
    if (error != null) {
      return Panel(
        child: Row(
          children: [
            Expanded(
              child: Text(error!, style: TextStyle(color: scheme.error)),
            ),
            TextButton(onPressed: _load, child: Text(tr('Try again'))),
          ],
        ),
      );
    }
    final list = people;
    if (list == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (list.isEmpty) {
      return Panel(
        child: Row(
          children: [
            Glyph('Ban2266', color: scheme.onSurfaceVariant),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                tr("You haven't blocked anyone."),
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
    }
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, person) in list.indexed) ...[
            if (i > 0) Divider(height: 1, color: scheme.outline),
            ListTile(
              leading: UserAvatar(
                name: person.displayName,
                url: person.avatarUrl,
                size: 36,
              ),
              title: Text(person.displayName),
              subtitle: person.blockedAt == null
                  ? null
                  : Text(
                      tr('Blocked {date}', {
                        'date': displayDate(person.blockedAt!),
                      }),
                    ),
              trailing: TextButton(
                onPressed: busy.contains(person.id)
                    ? null
                    : () => _unblock(person),
                child: Text(tr('Unblock')),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
