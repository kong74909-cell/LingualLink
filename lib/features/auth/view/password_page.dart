import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/language/language.dart';
import '../../../core/validation/validators.dart';
import '../../../core/widgets/widgets.dart';
import '../data/auth_repository.dart';
import 'google_login.dart';

enum PasswordMode { forgot, reset, change }

class PasswordPage extends StatefulWidget {
  const PasswordPage(this.mode, {super.key, this.email = ''});
  final PasswordMode mode;
  final String email;
  @override
  State<PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends State<PasswordPage> {
  late final email = TextEditingController(text: widget.email);
  final proof = TextEditingController(),
      current = TextEditingController(),
      password = TextEditingController(),
      confirm = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false, sent = false, visible = false;
  String? error;
  bool get forgot => widget.mode == PasswordMode.forgot;
  bool get change => widget.mode == PasswordMode.change;
  @override
  void dispose() {
    for (final c in [email, proof, current, password, confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit({bool resend = false}) async {
    if (busy || (!resend && !form.currentState!.validate())) return;
    final auth = context.read<AuthRepository>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (forgot) {
        if (!sent || resend) {
          await auth.sendReset(email.text.trim());
          sent = true;
          proof.clear();
          if (resend && mounted) {
            messenger.showSnackBar(
              const SnackBar(content: Text('Check your email for a new link.')),
            );
          }
        } else {
          await auth.verifyReset(email.text.trim(), proof.text);
        }
      } else {
        await auth.changePassword(
          password.text,
          current: change ? current.text : null,
        );
        if (mounted && change) context.pop();
        messenger.showSnackBar(
          SnackBar(content: Text(tr('Password updated.'))),
        );
      }
    } on AuthFailure catch (e) {
      error = e.message;
    } catch (_) {
      error = tr('Unable to update your account. Please try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = forgot
        ? 'Forgot password?'
        : change
        ? tr('Change password')
        : tr('Reset password');
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        automaticallyImplyLeading: change || forgot,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: PageBody(
            padding: const EdgeInsets.all(22),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    sent
                        ? Icons.mark_email_read_outlined
                        : Icons.lock_outline_rounded,
                    size: 48,
                    color: Theme.of(context).colorScheme.tertiary,
                  ),
                  const SizedBox(height: 22),
                  if (forgot) ...[
                    if (!sent) ...[
                      const Text(
                        'Enter your account email to receive a password reset link.',
                      ),
                      const SizedBox(height: 18),
                      LabeledField(
                        label: tr('Email'),
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        validator: Validators.email,
                        hint: 'name@example.com',
                      ),
                    ] else ...[
                      Text(
                        'If an account exists for ${email.text.trim()}, open the reset email on this phone.',
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'If the link doesn’t open the app, copy the original link from the email or enter the recovery code here. Never share it.',
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Asked more than once? Only the newest email works. Gmail may hide its link: tap ••• at the end of the message.',
                      ),
                      const SizedBox(height: 16),
                      LabeledField(
                        label: 'Reset link or code',
                        controller: proof,
                        obscureText: true,
                        hint: 'Paste link or code',
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'Enter your reset link or code.'
                            : null,
                      ),
                    ],
                  ] else ...[
                    if (change) ...[
                      const NoPasswordYet(),
                      LabeledField(
                        label: tr('Current password'),
                        controller: current,
                        obscureText: true,
                        hint: tr('Current password'),
                        validator: Validators.loginPassword,
                      ),
                      const SizedBox(height: 16),
                    ],
                    LabeledField(
                      label: tr('New password'),
                      controller: password,
                      obscureText: !visible,
                      hint: tr('8+ characters, letters and numbers'),
                      validator: Validators.newPassword,
                      suffix: PasswordToggle(
                        visible: visible,
                        onPressed: () => setState(() => visible = !visible),
                      ),
                    ),
                    const SizedBox(height: 16),
                    LabeledField(
                      label: tr('Confirm new password'),
                      controller: confirm,
                      obscureText: !visible,
                      hint: tr('Repeat new password'),
                      validator: Validators.confirmPassword(
                        () => password.text,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  if (error != null) ErrorBanner(error!),
                  PrimaryButton(
                    label: forgot
                        ? (sent ? 'Verify' : 'Send reset email')
                        : tr('Save password'),
                    loading: busy,
                    onPressed: () => submit(),
                  ),
                  if (sent)
                    TextButton(
                      onPressed: busy ? null : () => submit(resend: true),
                      child: const Text('Resend email'),
                    ),
                  if (!forgot && !change)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => context.read<AuthRepository>().signOut(),
                      child: Text(tr('Cancel and log out')),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
