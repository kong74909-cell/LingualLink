import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/language/language.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/widgets.dart';
import '../data/auth_repository.dart';

/// "Continue with Google", for log in and sign up alike: Google opens in the
/// browser, and the app moves on by itself once it is back.
class GoogleLogin extends StatefulWidget {
  const GoogleLogin({super.key});
  @override
  State<GoogleLogin> createState() => _GoogleLoginState();
}

class _GoogleLoginState extends State<GoogleLogin> {
  bool _busy = false;
  String? _error;

  Future<void> _open() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AuthRepository>().signInWithGoogle();
    } on AuthFailure catch (e) {
      _error = e.message;
    }
    // Not busy while the browser is open: the member may come back without
    // having logged in.
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('google-login'),
          onPressed: _busy ? null : _open,
          icon: ExcludeSemantics(
            child: SvgPicture.asset(
              'assets/design/google.svg',
              width: 20,
              height: 20,
            ),
          ),
          label: const Text('Continue with Google'),
        ),
        // A new account is made on the first login, without the tick box of
        // the sign-up form.
        TextButton(
          onPressed: () => showGuidelines(context),
          child: Text(
            'With Google you confirm that you are 18 or older and agree to '
            'the community guidelines.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 6),
          ErrorBanner(_error!),
        ],
      ],
    );
  }
}

/// A line with "or" between Google and the form.
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(child: Divider(color: scheme.outline)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('or', style: TextStyle(color: scheme.onSurfaceVariant)),
        ),
        Expanded(child: Divider(color: scheme.outline)),
      ],
    );
  }
}

/// Where the app asks for the current password: members who log in with
/// Google may not have one yet. Shows nothing to everybody else.
class NoPasswordYet extends StatefulWidget {
  const NoPasswordYet({super.key});
  @override
  State<NoPasswordYet> createState() => _NoPasswordYetState();
}

class _NoPasswordYetState extends State<NoPasswordYet> {
  bool _busy = false;
  String? _note;

  Future<void> _send(String email) async {
    setState(() => _busy = true);
    try {
      await context.read<AuthRepository>().sendReset(email);
      _note = tr('We sent a link to {email}. Open it on this phone.', {
        'email': email,
      });
    } on AuthFailure catch (e) {
      _note = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final email = context.read<AuthRepository>().googleOnlyEmail;
    if (email == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'You log in with Google. If you have no LinguaLink password '
                'yet, set one with a link we email you.',
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: _busy ? null : () => _send(email),
              child: Text(tr('Email me the link')),
            ),
            if (_note != null) Text(_note!),
          ],
        ),
      ),
    );
  }
}
