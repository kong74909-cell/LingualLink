import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/language/language.dart';
import '../../../core/network/api_client.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/session/session_cubit.dart';
import '../../onboarding/bloc/onboarding_bloc.dart';
import '../../onboarding/bloc/onboarding_draft.dart';
import '../../onboarding/view/onboarding_steps.dart';
import '../data/models.dart';
import '../data/profile_repository.dart';

enum ProfileSection {
  details('Edit profile', [OnboardingStep.aboutYou]),
  languages('Language preferences', [
    OnboardingStep.speak,
    OnboardingStep.learn,
    OnboardingStep.goals,
  ]),
  interests('Your interests', [OnboardingStep.interests]),
  photo('Edit profile photo', [OnboardingStep.photo]);

  const ProfileSection(this._title, this.steps);
  final String _title;
  String get title => tr(_title);
  final List<OnboardingStep> steps;

  /// Languages and interests are chosen from lists that the API sends.
  bool get choosesFromLists => this == languages || this == interests;
}

class ProfileEditor extends StatefulWidget {
  const ProfileEditor(this.section, {super.key});
  final ProfileSection section;
  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  bool saving = false;
  String? error;
  ProfileSection get section => widget.section;
  Future<void> save(OnboardingState state) async {
    if (saving) return;
    for (final step in section.steps) {
      final problem = state.draft.problemFor(step);
      if (problem != null) {
        setState(() => error = problem);
        return;
      }
    }
    final repo = context.read<ProfileRepository>();
    final session = context.read<SessionCubit>();
    final original = session.state.profile!;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      Profile updated = original;
      if (section == ProfileSection.photo) {
        if (state.photo != null) {
          updated = original.withAvatar(await repo.uploadAvatar(state.photo!));
        } else if (state.avatarUrl == null && original.avatarUrl != null) {
          await repo.removeAvatar();
          updated = original.withAvatar(null);
        }
      } else {
        updated = await repo.saveOnboarding(state.draft);
      }
      if (!mounted) return;
      session.profileUpdated(updated);
      context.pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e is ApiException
              ? e.message
              : tr('Could not save changes. Please try again.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (c) {
      final bloc = OnboardingBloc(
        profiles: c.read<ProfileRepository>(),
        profile: c.read<SessionCubit>().state.profile,
      );
      if (section.choosesFromLists) {
        bloc.add(const OnboardingStarted());
      }
      return bloc;
    },
    child: BlocBuilder<OnboardingBloc, OnboardingState>(
      builder: (c, state) {
        final ready = !section.choosesFromLists || state.reference != null;
        return PopScope(
          canPop: !saving,
          child: Scaffold(
            appBar: AppBar(
              title: Text(section.title),
              leading: CloseButton(
                onPressed: () {
                  if (!saving) c.pop();
                },
              ),
            ),
            body: SafeArea(
              child: !ready
                  ? Center(
                      child: state.status == OnboardingStatus.loadFailed
                          ? TextButton(
                              onPressed: () => c.read<OnboardingBloc>().add(
                                const OnboardingStarted(),
                              ),
                              child: Text(
                                tr('Could not load languages. Retry'),
                              ),
                            )
                          : const CircularProgressIndicator(),
                    )
                  : PageBody(
                      child: Column(
                        children: [
                          Expanded(
                            child: AbsorbPointer(
                              absorbing: saving,
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (final step in section.steps) ...[
                                      const SizedBox(height: 18),
                                      if (section ==
                                          ProfileSection.languages) ...[
                                        Text(
                                          step.title,
                                          style: Theme.of(c)
                                              .textTheme
                                              .titleLarge,
                                        ),
                                        Text(step.subtitle),
                                        const SizedBox(height: 12),
                                      ],
                                      OnboardingStepView(
                                        key: ValueKey(step),
                                        step: step,
                                        state: state,
                                        editing: true,
                                      ),
                                      const SizedBox(height: 14),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (error != null)
                            Text(
                              error!,
                              style: TextStyle(
                                color: Theme.of(c).colorScheme.error,
                              ),
                            ),
                          PrimaryButton(
                            label: tr('Save changes'),
                            loading: saving,
                            onPressed: () => save(state),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
            ),
          ),
        );
      },
    ),
  );
}
