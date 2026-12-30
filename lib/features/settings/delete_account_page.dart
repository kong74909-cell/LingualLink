import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/network/api_client.dart';
import '../../core/validation/validators.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../auth/data/auth_repository.dart';
import '../auth/session/session_cubit.dart';
import '../auth/view/google_login.dart';

/// "Delete account" from Account settings: says what is deleted and what
/// stays, then asks for the password and once more before doing it.
class DeleteAccountPage extends StatefulWidget {
  const DeleteAccountPage({super.key});

  @override
  State<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends State<DeleteAccountPage> {
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  bool _visible = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || !_form.currentState!.validate()) return;
    final session = context.read<SessionCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete your account for good?')),
        content: Text(tr('This cannot be undone.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel')),
          ),
          TextButton(
            key: const ValueKey('delete-account-confirm'),
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // The Welcome page is in English, but this is still for the same reader.
    final done = tr('Your account was deleted.');
    try {
      await session.deleteAccount(_password.text);
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } on AuthFailure catch (e) {
      _error = e.message;
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Delete account'))),
        body: SafeArea(
          child: SingleChildScrollView(
            child: PageBody(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 26),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr(
                        'Your account and everything in it is deleted right '
                        'away. This cannot be undone.',
                      ),
                    ),
                    const SizedBox(height: 22),
                    SectionTitle(tr('What is deleted')),
                    _Points(
                      icon: Icons.close_rounded,
                      color: scheme.error,
                      points: [
                        tr('Your profile, photo, city and login'),
                        tr('Your lessons, saved words, notes and call history'),
                        tr(
                          'Your friends and all messages with them, for both '
                          'of you',
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    SectionTitle(tr('What stays')),
                    _Points(
                      icon: Icons.info_outline_rounded,
                      color: scheme.tertiary,
                      points: [
                        tr(
                          'People you practised with still see your nickname '
                          'in their own call history.',
                        ),
                        tr(
                          'Reports you made stay with the moderators, without '
                          'your name.',
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    const NoPasswordYet(),
                    LabeledField(
                      key: const ValueKey('delete-account-password'),
                      label: tr('Current password'),
                      controller: _password,
                      obscureText: !_visible,
                      hint: tr('Current password'),
                      validator: Validators.loginPassword,
                      suffix: PasswordToggle(
                        visible: _visible,
                        onPressed: () => setState(() => _visible = !_visible),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (_error != null) ...[
                      ErrorBanner(_error!),
                      const SizedBox(height: 14),
                    ],
                    PrimaryButton(
                      key: const ValueKey('delete-account-button'),
                      label: tr('Delete my account'),
                      loading: _busy,
                      danger: true,
                      onPressed: _delete,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Points extends StatelessWidget {
  const _Points({
    required this.icon,
    required this.color,
    required this.points,
  });

  final IconData icon;
  final Color color;
  final List<String> points;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      children: [
        for (final (i, point) in points.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(width: 12),
                Expanded(child: Text(point)),
              ],
            ),
          ),
      ],
    ),
  );
}
