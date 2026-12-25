import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/language/language.dart';
import '../../../core/validation/validators.dart';
import '../../../core/theme/lingua_theme.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/session/session_cubit.dart';
import '../../chat/friend_chat.dart';
import '../../learn/learn_cubit.dart';
import '../data/models.dart';
import '../../location/location_card.dart';
import '../../location/member_location.dart';

/// Figma "14 Profile & Connections": who you are, what partners are matched
/// on, your friends, and settings. Each part has its own way to change it.
class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});

  @override
  Widget build(BuildContext context) {
    final profile = context.select((SessionCubit c) => c.state.profile);
    if (profile == null) return const SizedBox.shrink();
    final friends = context.watch<ChatInbox>().state;
    final scheme = Theme.of(context).colorScheme;
    const section = SizedBox(height: 22);
    // A heading with a button is taller by itself.
    const editable = SizedBox(height: 12);

    Widget edit(String key, String page, String route) => Semantics(
      label: '${tr('Edit')}: $page',
      button: true,
      excludeSemantics: true,
      onTap: () => context.push(route),
      child: TextButton(
        key: ValueKey(key),
        onPressed: () => context.push(route),
        child: Text(tr('Edit')),
      ),
    );

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        PageBody(
          maxWidth: 640,
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AboutCard(profile),
              section,
              SectionHeading(tr('Your location')),
              LocationCard(profile),
              editable,
              SectionHeading(
                tr('Languages & goals'),
                action: edit(
                  'edit-languages',
                  tr('Language preferences'),
                  Routes.languages,
                ),
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Skills(tr('Speaks'), profile.speaks),
                    const SizedBox(height: 14),
                    _Skills(tr('Learning'), profile.learning, learning: true),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Divider(height: 1, color: scheme.outline),
                    ),
                    _Fact(tr('Weekly goal'), switch (profile
                        .weeklyGoalMinutes) {
                      null => '–',
                      final m when m % 60 == 0 => tr('{n} hr', {'n': m ~/ 60}),
                      final m => tr('{n} min', {'n': m}),
                    }),
                    const SizedBox(height: 10),
                    _Fact(
                      tr('Exchange type'),
                      profile.exchangeType?.label ?? '–',
                    ),
                  ],
                ),
              ),
              editable,
              SectionHeading(
                tr('Interests'),
                action: edit(
                  'edit-interests',
                  tr('Your interests'),
                  Routes.interests,
                ),
              ),
              Panel(
                child: profile.interests.isEmpty
                    ? Text(tr('Shared topics make conversations easier.'))
                    : Wrap(
                        spacing: 7,
                        runSpacing: 8,
                        children: [
                          for (final i in profile.interests)
                            Pill(tr(i.label), color: scheme.secondary),
                        ],
                      ),
              ),
              section,
              SectionHeading(tr('Connections')),
              Panel(
                padding: EdgeInsets.zero,
                child: _SettingsRow(
                  icon: Icons.group_outlined,
                  label: tr('Friends & requests'),
                  about: switch (friends) {
                    FriendNews(requests: > 0) => tr('Requests to answer: {n}', {
                      'n': friends.requests,
                    }),
                    FriendNews(accepted: > 0) => tr(
                      'Your friend request was accepted',
                    ),
                    _ => tr('Chat with friends and answer requests'),
                  },
                  unread: friends.total,
                  onTap: () => context.push(
                    Routes.friends,
                    extra: context.read<LearnCubit>(),
                  ),
                ),
              ),
              section,
              SectionHeading(tr('Settings')),
              Panel(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _SettingsRow(
                      icon: Icons.settings_outlined,
                      label: tr('Account settings'),
                      about: tr('Theme, app language, password and log out'),
                      onTap: () => context.push(Routes.settings),
                    ),
                    Divider(height: 1, color: scheme.outline),
                    _SettingsRow(
                      icon: Icons.shield_outlined,
                      label: tr('Privacy & safety'),
                      about: tr('Blocked people and community guidelines'),
                      onTap: () => context.push(Routes.privacy),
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

/// Photo, names, place and bio, with the button that changes them.
class _AboutCard extends StatelessWidget {
  const _AboutCard(this.profile);
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final joined = profile.joinedAt?.toLocal();
    final place = [
      if (profile.country case final country?) countryLabel(country),
      if (joined != null) tr('Joined {date}', {'date': displayMonth(joined)}),
    ].join(' · ');
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _AvatarWithBadge(
                name: profile.displayName,
                url: profile.avatarUrl,
                onTap: () => context.push(Routes.photo),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.displayName,
                      style: const TextStyle(
                        fontSize: 24,
                        letterSpacing: -.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      profile.nickname.isEmpty
                          ? tr('Set your nickname')
                          : tr('Nickname · {name}', {'name': profile.nickname}),
                      style: TextStyle(
                        color: scheme.tertiary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (place.isNotEmpty)
                      Text(
                        place,
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (profile.bio.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(profile.bio, style: const TextStyle(height: 1.4)),
          ],
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              backgroundColor: scheme.surfaceContainerHighest,
            ),
            onPressed: () => context.push(Routes.editProfile),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(tr('Edit profile')),
          ),
        ],
      ),
    );
  }
}

/// Languages with their levels under a small label.
class _Skills extends StatelessWidget {
  const _Skills(this.label, this.skills, {this.learning = false});
  final String label;
  final List<LanguageSkill> skills;
  final bool learning;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
        for (final skill in skills)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: MergeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(skill.name),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Pill(
                    levelName(skill.level),
                    color: learning ? scheme.tertiary : scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A label with its value on the right.
class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

/// The violet avatar with the lime camera badge from the design.
class _AvatarWithBadge extends StatelessWidget {
  const _AvatarWithBadge({
    required this.name,
    required this.url,
    required this.onTap,
  });

  final String name;
  final String? url;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tr('Edit profile photo'),
    excludeSemantics: true,
    child: InkResponse(
      onTap: onTap,
      radius: 40,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          UserAvatar(name: name, url: url, size: 64),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: Palette.lime,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.surface,
                  width: 2,
                ),
              ),
              child: const Icon(
                Icons.photo_camera_rounded,
                size: 12,
                color: Palette.ink,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.label,
    required this.about,
    required this.onTap,
    this.unread = 0,
  });

  final IconData icon;
  final int unread;

  /// The page it opens, and what can be done there.
  final String label, about;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(icon, size: 22, color: scheme.tertiary),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        about,
        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (unread > 0) CountBadge(unread),
          const SizedBox(width: 6),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}
