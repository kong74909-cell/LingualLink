import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme_cubit.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session/session_cubit.dart';

/// "Account settings" from the Profile tab: appearance, account and log out.
/// The light/dark choice lives here, not in a top bar.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  Future<void> _confirmSignOut(BuildContext context) async {
    final session = context.read<SessionCubit>();
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'You can log back in with your email and password.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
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
                          child: const Text(
                            'Account settings',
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
                  const SizedBox(height: 26),
                  const SectionTitle('Appearance'),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      key: const ValueKey('theme-mode'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_outlined),
                          label: Text('Light'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode_outlined),
                          label: Text('Dark'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.brightness_auto_outlined),
                          label: Text('System'),
                        ),
                      ],
                      selected: {mode},
                      onSelectionChanged: (s) =>
                          context.read<ThemeCubit>().select(s.first),
                    ),
                  ),
                  const SizedBox(height: 26),
                  const SectionTitle('Account'),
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
                          title: const Text('Email'),
                          subtitle: Text(profile.email ?? ''),
                        ),
                        Divider(height: 1, color: scheme.outline),
                        ListTile(
                          leading: Glyph(
                            'Shield2266',
                            size: 18,
                            color: scheme.tertiary,
                          ),
                          title: const Text('Community guidelines'),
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
                            'Log out',
                            style: TextStyle(color: scheme.error),
                          ),
                          onTap: () => _confirmSignOut(context),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'LinguaLink 1.0.0',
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
