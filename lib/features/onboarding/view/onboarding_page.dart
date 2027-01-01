import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/language/language.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/session/session_cubit.dart';
import '../../profile/data/profile_repository.dart';
import '../bloc/onboarding_bloc.dart';
import '../bloc/onboarding_draft.dart';
import 'onboarding_steps.dart';
import 'step_header.dart';

/// The language-profile steps after sign-up. With [editing], the same steps
/// become "Edit profile" in Settings.
class OnboardingPage extends StatelessWidget {
  const OnboardingPage({super.key, this.editing = false});
  final bool editing;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => OnboardingBloc(
      profiles: context.read<ProfileRepository>(),
      profile: context.read<SessionCubit>().state.profile,
      googleName: context.read<AuthRepository>().googleName,
    )..add(const OnboardingStarted()),
    child: _OnboardingView(editing: editing),
  );
}

class _OnboardingView extends StatelessWidget {
  const _OnboardingView({required this.editing});
  final bool editing;

  void _onDone(BuildContext context, OnboardingState state) {
    final messenger = ScaffoldMessenger.of(context);
    if (state.warning != null) {
      messenger.showSnackBar(SnackBar(content: Text(state.warning!)));
    } else if (editing) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Profile updated.'))));
    }
    if (editing) context.pop();
    // For a new user this moves the session to "ready" and the router to Home.
    context.read<SessionCubit>().profileUpdated(state.saved!);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<OnboardingBloc, OnboardingState>(
      listenWhen: (a, b) =>
          a.status != b.status && b.status == OnboardingStatus.done,
      listener: _onDone,
      builder: (context, state) {
        final bloc = context.read<OnboardingBloc>();
        final first = state.step.index == 0;
        return PopScope(
          // Android back goes to the previous step instead of leaving.
          canPop: first,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) bloc.add(const OnboardingBackPressed());
          },
          child: Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  PageBody(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
                    child: _topBar(context, state),
                  ),
                  Expanded(child: _body(context, state)),
                ],
              ),
            ),
            bottomNavigationBar: state.reference == null
                ? null
                : _Footer(state: state, editing: editing),
          ),
        );
      },
    );
  }

  Widget _topBar(BuildContext context, OnboardingState state) {
    final bloc = context.read<OnboardingBloc>();
    final total = OnboardingStep.values.length;
    final index = state.step.index;
    final first = index == 0;
    return FlowTopBar(
      // Account creation was step 1 of the whole sign-up.
      progress: editing ? (index + 1) / total : (index + 2) / (total + 1),
      close: first,
      onBack: !first
          ? () => bloc.add(const OnboardingBackPressed())
          : editing
          ? () => context.pop()
          : null,
      trailing: editing
          ? null
          : TextButton(
              onPressed: context.read<SessionCubit>().signOut,
              child: Text(tr('Log out')),
            ),
    );
  }

  Widget _body(BuildContext context, OnboardingState state) {
    final reference = state.reference;
    if (reference == null) {
      return state.status == OnboardingStatus.loadFailed
          ? LoadFailure(
              message: state.message ?? tr('Could not load the language list.'),
              onRetry: () =>
                  context.read<OnboardingBloc>().add(const OnboardingStarted()),
            )
          : const Center(child: CircularProgressIndicator());
    }
    final total = OnboardingStep.values.length;
    final index = state.step.index;
    return SingleChildScrollView(
      key: PageStorageKey(state.step),
      child: PageBody(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepHeader(
              // Account creation was step 1 of the whole sign-up.
              step: editing ? index + 1 : index + 2,
              of: editing ? total : total + 1,
              section: editing,
              title: state.step.title,
              subtitle: state.step.subtitle,
            ),
            const SizedBox(height: 24),
            OnboardingStepView(
              step: state.step,
              state: state,
              editing: editing,
            ),
          ],
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.state, required this.editing});
  final OnboardingState state;
  final bool editing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final problem = state.showProblem ? state.problem : null;
    final error = state.status == OnboardingStatus.submitFailed
        ? state.message
        : null;
    return Material(
      color: scheme.surface,
      child: SafeArea(
        top: false,
        child: PageBody(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (problem != null || error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      problem ?? error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.error),
                    ),
                  ),
                ),
              PrimaryButton(
                label: state.isLastStep
                    ? (editing ? tr('Save changes') : tr('Finish setup'))
                    : tr('Continue'),
                loading: state.status == OnboardingStatus.submitting,
                onPressed: () => context.read<OnboardingBloc>().add(
                  const OnboardingNextPressed(),
                ),
              ),
              if (state.step == OnboardingStep.interests && !editing)
                TextButton(
                  key: const ValueKey('skip-interests'),
                  onPressed: () => context.read<OnboardingBloc>().add(
                    const OnboardingInterestsSkipped(),
                  ),
                  child: Text(tr('Skip for now')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
