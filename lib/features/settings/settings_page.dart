import '../../app/router.dart';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/storage/offline_store.dart';
import '../../core/theme/theme_cubit.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session/session_cubit.dart';
import '../guide/app_guide.dart';
import '../notifications/push_notifications.dart';

/// As in pubspec.yaml; settings_test.dart checks that they are the same.
const appVersion = '1.7.0';

/// "Account settings" from the Profile tab: appearance, app language,
/// notifications, account, log out and deleting the account.
/// The light/dark choice lives here, not in a top bar.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  Future<void> _confirmSignOut(BuildContext context) async {
    final session = context.read<SessionCubit>();
    final store = context.read<OfflineStore?>();
    final member = session.state.profile?.id;
    final waiting = member == null
        ? 0
        : (await store?.pending(member))?.length ?? 0;
    if (!context.mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Log out?')),
        content: Text(
          waiting == 0
              ? tr('You can log back in with your email and password.')
              : tr(
                  'Not uploaded yet: {n}. Logging out deletes this from the phone. To keep it, connect to the internet first.',
                  {'n': waiting},
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Log out')),
          ),
        ],
      ),
    );
    if (yes == true) await session.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final profile = context.select((SessionCubit c) => c.state.profile);
    final mode = context.watch<ThemeCubit>().state;
    final scheme = Theme.of(context).colorScheme;
    if (profile == null) return const Scaffold();

    return Scaffold(
      body: SafeArea(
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
                            tr('Account settings'),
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
                  SectionTitle(tr('Appearance')),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      key: const ValueKey('theme-mode'),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: const Icon(Icons.light_mode_outlined),
                          label: Text(tr('Light')),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: const Icon(Icons.dark_mode_outlined),
                          label: Text(tr('Dark')),
                        ),
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: const Icon(Icons.brightness_auto_outlined),
                          label: Text(tr('System')),
                        ),
                      ],
                      selected: {mode},
                      onSelectionChanged: (s) =>
                          context.read<ThemeCubit>().select(s.first),
                    ),
                  ),
                  const SizedBox(height: 26),
                  SectionTitle(tr('App language')),
                  const _LanguageChoice(),
                  if (context.read<PushNotifications?>() != null) ...[
                    const SizedBox(height: 26),
                    SectionTitle(tr('Notifications')),
                    const _NotificationsSwitch(),
                  ],
                  const SizedBox(height: 26),
                  SectionTitle(tr('Account')),
                  Panel(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        ListTile(
                          leading: Icon(
                            Icons.mail_outline_rounded,
                            color: scheme.tertiary,
                            size: 20,
                          ),
                          title: Text(tr('Email')),
                          subtitle: Text(profile.email ?? ''),
                        ),
                        Divider(height: 1, color: scheme.outline),
                        ListTile(
                          leading: Icon(
                            Icons.lock_outline,
                            color: scheme.tertiary,
                          ),
                          title: Text(tr('Change password')),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push(Routes.password),
                        ),
                        Divider(height: 1, color: scheme.outline),
                        if (context.read<AppGuide?>() case final guide?) ...[
                          ListTile(
                            leading: Icon(
                              Icons.explore_outlined,
                              color: scheme.tertiary,
                              size: 20,
                            ),
                            title: Text(tr('Show the app guide')),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: scheme.onSurfaceVariant,
                            ),
                            onTap: () {
                              guide.replay();
                              context.go(Routes.home);
                            },
                          ),
                          Divider(height: 1, color: scheme.outline),
                        ],
                        ListTile(
                          leading: Glyph(
                            'Shield2266',
                            size: 18,
                            color: scheme.tertiary,
                          ),
                          title: Text(tr('Community guidelines')),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: scheme.onSurfaceVariant,
                          ),
                          onTap: () => showGuidelines(context),
                        ),
                        Divider(height: 1, color: scheme.outline),
                        ListTile(
                          leading: Icon(
                            Icons.logout_rounded,
                            color: scheme.error,
                            size: 20,
                          ),
                          title: Text(
                            tr('Log out'),
                            style: TextStyle(color: scheme.error),
                          ),
                          onTap: () => _confirmSignOut(context),
                        ),
                        Divider(height: 1, color: scheme.outline),
                        ListTile(
                          leading: Icon(
                            Icons.delete_outline_rounded,
                            color: scheme.error,
                            size: 20,
                          ),
                          title: Text(
                            tr('Delete account'),
                            style: TextStyle(color: scheme.error),
                          ),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: scheme.onSurfaceVariant,
                          ),
                          onTap: () => context.push(Routes.deleteAccount),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'LinguaLink $appVersion',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The language of the app itself. Each is listed under its own name, so that
/// nobody gets stuck in one they cannot read.
class _LanguageChoice extends StatelessWidget {
  const _LanguageChoice();

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageCubit>();
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      padding: EdgeInsets.zero,
      child: RadioGroup<AppLanguage>(
        groupValue: language.state,
        onChanged: (choice) => language.select(choice!),
        child: Column(
          children: [
            for (final (i, choice) in AppLanguage.values.indexed) ...[
              if (i > 0) Divider(height: 1, color: scheme.outline),
              RadioListTile(
                key: ValueKey('language-${choice.name}'),
                value: choice,
                activeColor: scheme.tertiary,
                title: Text(
                  choice.label,
                  style: inLanguage(choice.name, const TextStyle()),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Push notifications on this phone: partner found, friends, new missions,
/// announcements and changes to the account.
class _NotificationsSwitch extends StatelessWidget {
  const _NotificationsSwitch();

  Future<void> _toggle(BuildContext context, bool on) async {
    final push = context.read<PushNotifications>();
    final messenger = ScaffoldMessenger.of(context);
    await push.setEnabled(on);
    if (!on || !push.state.blocked) return;
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          tr(
            'Notifications are blocked for LinguaLink in your phone settings.',
          ),
        ),
        action: SnackBarAction(
          label: tr('Open settings'),
          onPressed: () =>
              const MethodChannel('lingual_link/app_settings')
                  .invokeMethod<void>('open')
                  .catchError((Object _) {}),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PushNotifications>().state;
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      padding: EdgeInsets.zero,
      child: SwitchListTile(
        key: const ValueKey('push-switch'),
        secondary: Icon(
          Icons.notifications_none_rounded,
          color: scheme.tertiary,
          size: 20,
        ),
        title: Text(tr('Push notifications')),
        subtitle: Text(
          state.enabled && state.blocked
              ? tr('Blocked in your phone settings')
              : tr(
                  'Partner found, friends, new missions, announcements and account updates',
                ),
        ),
        value: state.on,
        onChanged: state.busy ? null : (on) => _toggle(context, on),
      ),
    );
  }
}
