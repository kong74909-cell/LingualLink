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
import '../data/models.dart';

/// Figma "14 Profile & Connections": who you are, what you speak, and the
/// way into preferences and settings.
class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});

  static String _skills(List<LanguageSkill> skills) =>
      skills.map((s) => '${tr(s.name)} (${levelName(s.level)})').join(', ');

  @override
  Widget build(BuildContext context) {
    final profile = context.select((SessionCubit c) => c.state.profile);
    if (profile == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final joined = profile.joinedAt?.toLocal();
    final place = [
      if (profile.country case final country?) tr(country),
      if (joined != null) tr('Joined {date}', {'date': displayMonth(joined)}),
    ].join(' · ');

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
                            fontSize: 25,
                            letterSpacing: -1,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          profile.nickname.isEmpty
                              ? tr('Set your nickname')
                              : tr('Nickname · {name}', {
                                  'name': profile.nickname,
                                }),
                          style: TextStyle(
                            color: scheme.primary,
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
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Speaks: {languages}', {
                        'languages': _skills(profile.speaks),
                      }),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr('Learning: {languages}', {
                        'languages': _skills(profile.learning),
                      }),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (profile.interests.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final i in profile.interests)
                            Pill(tr(i.label), color: scheme.secondary),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Text(
                tr('Connections'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              Panel(
                padding: EdgeInsets.zero,
                child: _SettingsRow(
                  icon: 'User12266',
                  label: tr('Friends & requests'),
                  onTap: () => context.push(Routes.friends),
                ),
              ),
              const SizedBox(height: 22),
              Panel(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _SettingsRow(
                      icon: 'User2266',
                      label: tr('Edit profile'),
                      onTap: () => context.push(Routes.editProfile),
                    ),
                    Divider(height: 1, color: scheme.outline),
                    _SettingsRow(
                      icon: 'Languages2266',
                      label: tr('Language preferences'),
                      onTap: () => context.push(Routes.languages),
                    ),
                    Divider(height: 1, color: scheme.outline),
                    _SettingsRow(
                      icon: 'User2266',
                      label: tr('Account settings'),
                      onTap: () => context.push(Routes.settings),
                    ),
                    Divider(height: 1, color: scheme.outline),
                    _SettingsRow(
                      icon: 'Shield2266',
                      label: tr('Privacy & safety'),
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
    required this.onTap,
  });

  final String icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Glyph(icon, size: 18, color: scheme.tertiary),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: scheme.onSurfaceVariant,
      ),
      onTap: onTap,
    );
  }
}
