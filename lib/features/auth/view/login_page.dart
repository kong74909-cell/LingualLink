import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/validation/validators.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/widgets.dart';
import '../bloc/auth_form_cubits.dart';
import '../data/auth_repository.dart';
import 'google_login.dart';

class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => LoginCubit(context.read<AuthRepository>()),
    child: const _LoginView(),
  );
}

class _LoginView extends StatefulWidget {
  const _LoginView();
  @override
  State<_LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<_LoginView> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _showPassword = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    context.read<LoginCubit>().submit(
      email: _email.text,
      password: _password.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: PageBody(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
            child: BlocBuilder<LoginCubit, AuthFormState>(
              builder: (context, state) => AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: RoundBackButton(
                          onPressed: () => leaveAuthPage(context),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'Welcome back 👋',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Log in to continue your practice.',
                        style: TextStyle(
                          fontSize: 15,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 28),
                      LabeledField(
                        label: 'Email',
                        fieldKey: const ValueKey('login-email'),
                        controller: _email,
                        hint: 'name@example.com',
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        validator: Validators.email,
                      ),
                      const SizedBox(height: 18),
                      LabeledField(
                        label: 'Password',
                        fieldKey: const ValueKey('login-password'),
                        controller: _password,
                        obscureText: !_showPassword,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        validator: Validators.loginPassword,
                        onFieldSubmitted: (_) => _submit(),
                        suffix: PasswordToggle(
                          visible: _showPassword,
                          onPressed: () =>
                              setState(() => _showPassword = !_showPassword),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => context.push(
                            Routes.forgot,
                            extra: _email.text.trim(),
                          ),
                          child: const Text('Forgot password?'),
                        ),
                      ),
                      if (state.failure != null) ...[
                        ErrorBanner(
                          state.failure!.message,
                          action:
                              state.failure!.kind ==
                                  AuthFailureKind.emailNotConfirmed
                              ? TextButton(
                                  onPressed: () => context
                                      .read<LoginCubit>()
                                      .resendConfirmation(_email.text),
                                  child: const Text('Send the link again'),
                                )
                              : null,
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (state.info != null) ...[
                        Text(
                          state.info!,
                          style: TextStyle(color: scheme.tertiary),
                        ),
                        const SizedBox(height: 16),
                      ],
                      PrimaryButton(
                        label: 'Log in',
                        loading: state.submitting,
                        onPressed: _submit,
                      ),
                      const SizedBox(height: 18),
                      const OrDivider(),
                      const SizedBox(height: 18),
                      const GoogleLogin(),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () =>
                            context.pushReplacement(Routes.register),
                        child: const Text('New here? Create an account · 18+'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
