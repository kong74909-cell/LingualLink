import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/language/language.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/widgets.dart';
import '../data/auth_repository.dart';
import '../session/session_cubit.dart';

/// Shown while a saved session is restored and the profile loads.
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});
  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  bool _slow = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // A free server sleeps when idle; say so if loading takes a while.
    _timer = Timer(
      const Duration(seconds: 5),
      () => setState(() => _slow = true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: PageBody(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LinguaLogo(size: 26),
            const SizedBox(height: 32),
            const CircularProgressIndicator(),
            const SizedBox(height: 20),
            Semantics(
              liveRegion: true,
              child: Text(
                _slow
                    ? tr('Waking up the server. This can take up to a minute.')
                    : tr('Loading your profile…'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class VerifyEmailPage extends StatefulWidget {
  const VerifyEmailPage({super.key, required this.email});
  final String email;
  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  String? _note;
  bool _sending = false;

  Future<void> _resend() async {
    setState(() => _sending = true);
    try {
      await context.read<AuthRepository>().resendConfirmation(widget.email);
      _note = 'We sent another link to ${widget.email}.';
    } on AuthFailure catch (f) {
      _note = f.message;
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: PageBody(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.mark_email_unread_outlined,
                  size: 56,
                  color: scheme.tertiary,
                ),
                const SizedBox(height: 20),
                Text(
                  'Check your email',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                Text(
                  'We sent a confirmation link to ${widget.email}. Open it, '
                  'then come back and log in to build your profile.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
                ),
                const SizedBox(height: 32),
                PrimaryButton(
                  label: 'Go to log in',
                  onPressed: () => context.go(Routes.login),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _sending ? null : _resend,
                  child: const Text('Send the link again'),
                ),
                if (_note != null) ...[
                  const SizedBox(height: 16),
                  Text(_note!, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 16),
                Text(
                  "Can't find it? Check your spam folder.",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Signed in, but the profile could not be loaded from the API.
class OfflinePage extends StatelessWidget {
  const OfflinePage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionCubit>();
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LoadFailure(
                message:
                    session.state.message ??
                    tr(
                      "Can't reach LinguaLink. Check your internet connection.",
                    ),
                onRetry: session.loadProfile,
              ),
            ),
            TextButton(onPressed: session.signOut, child: Text(tr('Log out'))),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class SuspendedPage extends StatelessWidget {
  const SuspendedPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: PageBody(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.block_rounded, size: 52, color: scheme.error),
                const SizedBox(height: 16),
                Text(
                  tr('Your account is suspended'),
                  style: Theme.of(context).textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  tr(
                    'A moderator suspended this account for breaking the '
                    'community guidelines. You cannot match or chat until the '
                    'suspension ends.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 24),
                OutlinedButton(
                  onPressed: context.read<SessionCubit>().signOut,
                  child: Text(tr('Log out')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
