import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../core/validation/validators.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/widgets.dart';
import '../../onboarding/view/step_header.dart';
import '../bloc/auth_form_cubits.dart';
import '../data/auth_repository.dart';
import 'google_login.dart';

class RegisterPage extends StatelessWidget {
  const RegisterPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => RegisterCubit(context.read<AuthRepository>()),
    child: const _RegisterView(),
  );
}

class _RegisterView extends StatefulWidget {
  const _RegisterView();
  @override
  State<_RegisterView> createState() => _RegisterViewState();
}

class _RegisterViewState extends State<_RegisterView> {
  final _form = GlobalKey<FormState>();
  final _nickname = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _birth = TextEditingController();
  DateTime? _dateOfBirth;
  bool _agreed = false;
  bool _showAgreementError = false;
  bool _showPassword = false;

  @override
  void dispose() {
    for (final c in [_nickname, _name, _email, _password, _confirm, _birth]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dateOfBirth ?? DateTime(now.year - 20, now.month, now.day),
      firstDate: DateTime(now.year - 100),
      lastDate: now,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      helpText: 'Date of birth',
    );
    if (picked == null) return;
    setState(() {
      _dateOfBirth = picked;
      _birth.text = displayDate(picked);
    });
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    final valid = _form.currentState!.validate();
    setState(() => _showAgreementError = !_agreed);
    if (!valid || !_agreed) return;
    context.read<RegisterCubit>().submit(
      nickname: _nickname.text,
      displayName: _name.text,
      email: _email.text,
      password: _password.text,
      dateOfBirth: _dateOfBirth!,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return BlocListener<RegisterCubit, AuthFormState>(
      listenWhen: (_, s) => s.outcome == SignUpOutcome.confirmEmail,
      listener: (context, state) => context.pushReplacement(
        Uri(
          path: Routes.verifyEmail,
          queryParameters: {'email': _email.text.trim()},
        ).toString(),
      ),
      child: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            child: PageBody(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
              child: BlocBuilder<RegisterCubit, AuthFormState>(
                builder: (context, state) => AutofillGroup(
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FlowTopBar(
                          progress: 1 / 7,
                          onBack: () => leaveAuthPage(context),
                        ),
                        const SizedBox(height: 22),
                        const StepHeader(
                          step: 1,
                          of: 7,
                          title: 'Create your account',
                          subtitle: 'Next you will build your language profile. It takes about 2 minutes.',
                        ),
                        const SizedBox(height: 24),
                        // First, because it makes the form unnecessary.
                        const GoogleLogin(),
                        const SizedBox(height: 10),
                        const OrDivider(),
                        const SizedBox(height: 18),
                        LabeledField(
                          label: 'Your name',
                          fieldKey: const ValueKey('register-name'),
                          controller: _name,
                          hint: 'Your private name',
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.givenName],
                          maxLength: 40,
                          validator: Validators.displayName,
                        ),
                        const SizedBox(height: 18),
                        LabeledField(
                          label: 'Nickname',
                          fieldKey: const ValueKey('register-nickname'),
                          controller: _nickname,
                          hint: 'Shown to people you haven’t added',
                          maxLength: 24,
                          validator: Validators.nickname,
                          textInputAction: TextInputAction.next,
                        ),
                        const SizedBox(height: 18),
                        LabeledField(
                          label: 'Email',
                          fieldKey: const ValueKey('register-email'),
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
                          fieldKey: const ValueKey('register-password'),
                          controller: _password,
                          obscureText: !_showPassword,
                          helper: 'At least 8 characters, with letters and numbers.',
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.newPassword],
                          validator: Validators.newPassword,
                          suffix: PasswordToggle(
                            visible: _showPassword,
                            onPressed: () =>
                                setState(() => _showPassword = !_showPassword),
                          ),
                        ),
                        const SizedBox(height: 18),
                        LabeledField(
                          label: 'Confirm password',
                          fieldKey: const ValueKey('register-confirm'),
                          controller: _confirm,
                          obscureText: !_showPassword,
                          textInputAction: TextInputAction.done,
                          validator: Validators.confirmPassword(
                            () => _password.text,
                          ),
                        ),
                        const SizedBox(height: 18),
                        LabeledField(
                          label: 'Date of birth',
                          fieldKey: const ValueKey('register-birth'),
                          controller: _birth,
                          hint: 'Choose a date',
                          readOnly: true,
                          onTap: _pickBirthDate,
                          suffix: const Icon(Icons.calendar_today_outlined),
                          validator: (_) =>
                              Validators.dateOfBirth(_dateOfBirth),
                        ),
                        const SizedBox(height: 14),
                        _Agreement(
                          agreed: _agreed,
                          showError: _showAgreementError && !_agreed,
                          onChanged: (v) => setState(() => _agreed = v),
                        ),
                        const SizedBox(height: 18),
                        if (state.failure != null) ...[
                          ErrorBanner(
                            state.failure!.message,
                            action:
                                state.failure!.kind ==
                                    AuthFailureKind.emailTaken
                                ? TextButton(
                                    onPressed: () =>
                                        context.pushReplacement(Routes.login),
                                    child: const Text('Go to log in'),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 16),
                        ],
                        PrimaryButton(
                          label: 'Create account',
                          loading: state.submitting,
                          onPressed: _submit,
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: () =>
                              context.pushReplacement(Routes.login),
                          child: Text(
                            'Already have an account? Log in',
                            style: TextStyle(color: scheme.tertiary),
                          ),
                        ),
                      ],
                    ),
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

class _Agreement extends StatelessWidget {
  const _Agreement({
    required this.agreed,
    required this.showError,
    required this.onChanged,
  });

  final bool agreed;
  final bool showError;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              key: const ValueKey('register-agree'),
              value: agreed,
              onChanged: (v) => onChanged(v ?? false),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: GestureDetector(
                  onTap: () => onChanged(!agreed),
                  child: const Text(
                    'I am 18 or older and I agree to the community guidelines.',
                  ),
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 40),
          child: TextButton(
            onPressed: () => showGuidelines(context),
            child: const Text('Read the guidelines'),
          ),
        ),
        if (showError)
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              'Tick the box to continue.',
              style: TextStyle(color: scheme.error, fontSize: 12),
            ),
          ),
      ],
    );
  }
}
