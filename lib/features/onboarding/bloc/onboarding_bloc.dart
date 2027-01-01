import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/language/language.dart';
import '../../../core/network/api_client.dart';
import '../../profile/data/models.dart';
import '../../profile/data/profile_repository.dart';
import 'onboarding_draft.dart';

sealed class OnboardingEvent {
  const OnboardingEvent();
}

/// Loads the language, interest and goal lists.
class OnboardingStarted extends OnboardingEvent {
  const OnboardingStarted();
}

class OnboardingDraftChanged extends OnboardingEvent {
  const OnboardingDraftChanged(this.draft);
  final OnboardingDraft draft;
}

/// A new photo (PNG bytes), or null to remove the photo.
class OnboardingPhotoChanged extends OnboardingEvent {
  const OnboardingPhotoChanged(this.photo);
  final Uint8List? photo;
}

class OnboardingNextPressed extends OnboardingEvent {
  const OnboardingNextPressed();
}

/// Goes on without interests. The profile and Preference Match ask again.
class OnboardingInterestsSkipped extends OnboardingEvent {
  const OnboardingInterestsSkipped();
}

class OnboardingBackPressed extends OnboardingEvent {
  const OnboardingBackPressed();
}

enum OnboardingStatus {
  loading,
  loadFailed,
  editing,
  submitting,
  submitFailed,
  done,
}

class OnboardingState extends Equatable {
  const OnboardingState({
    required this.draft,
    this.status = OnboardingStatus.loading,
    this.step = OnboardingStep.aboutYou,
    this.reference,
    this.photo,
    this.avatarUrl,
    this.message,
    this.showProblem = false,
    this.saved,
    this.warning,
  });

  final OnboardingStatus status;
  final OnboardingStep step;
  final ReferenceData? reference;
  final OnboardingDraft draft;

  /// A newly chosen photo, not uploaded yet.
  final Uint8List? photo;

  /// The photo already on the profile; null once the user removes it.
  final String? avatarUrl;

  /// Why loading or saving failed.
  final String? message;

  /// True after the user pressed Continue on an unfinished step.
  final bool showProblem;
  final Profile? saved;

  /// Saved, but something optional (the photo) did not go through.
  final String? warning;

  bool get isLastStep => step == OnboardingStep.values.last;
  String? get problem => draft.problemFor(step);

  OnboardingState copyWith({
    OnboardingStatus? status,
    OnboardingStep? step,
    ReferenceData? reference,
    OnboardingDraft? draft,
    Uint8List? Function()? photo,
    String? Function()? avatarUrl,
    String? Function()? message,
    bool? showProblem,
    Profile? saved,
    String? warning,
  }) => OnboardingState(
    status: status ?? this.status,
    step: step ?? this.step,
    reference: reference ?? this.reference,
    draft: draft ?? this.draft,
    photo: photo == null ? this.photo : photo(),
    avatarUrl: avatarUrl == null ? this.avatarUrl : avatarUrl(),
    message: message == null ? this.message : message(),
    showProblem: showProblem ?? this.showProblem,
    saved: saved ?? this.saved,
    warning: warning ?? this.warning,
  );

  @override
  List<Object?> get props => [
    status,
    step,
    reference,
    draft,
    photo,
    avatarUrl,
    message,
    showProblem,
    saved,
    warning,
  ];
}

/// Runs the onboarding steps (and Edit profile, which reuses them):
/// keeps the draft, checks each step, then saves through the API.
class OnboardingBloc extends Bloc<OnboardingEvent, OnboardingState> {
  /// [googleName] is used when the profile has no name yet.
  OnboardingBloc({
    required this._profiles,
    Profile? profile,
    String? googleName,
  }) : _hadPhoto = profile?.avatarUrl != null,
       super(
         OnboardingState(
           draft: profile == null
               ? const OnboardingDraft()
               : OnboardingDraft.fromProfile(profile).copyWith(
                   displayName: profile.displayName.isEmpty ? googleName : null,
                 ),
           avatarUrl: profile?.avatarUrl,
         ),
       ) {
    on<OnboardingStarted>(_onStarted);
    on<OnboardingDraftChanged>(
      (e, emit) => emit(state.copyWith(draft: e.draft, showProblem: false)),
    );
    on<OnboardingPhotoChanged>(
      (e, emit) => emit(
        state.copyWith(
          photo: () => e.photo,
          avatarUrl: e.photo == null ? () => null : null,
        ),
      ),
    );
    on<OnboardingNextPressed>(_onNext);
    on<OnboardingInterestsSkipped>(_onInterestsSkipped);
    on<OnboardingBackPressed>(_onBack);
  }

  final ProfileRepository _profiles;
  final bool _hadPhoto;

  Future<void> _onStarted(
    OnboardingStarted event,
    Emitter<OnboardingState> emit,
  ) async {
    emit(state.copyWith(status: OnboardingStatus.loading, message: () => null));
    try {
      final reference = await _profiles.loadReference();
      emit(
        state.copyWith(status: OnboardingStatus.editing, reference: reference),
      );
    } on ApiException catch (e) {
      emit(
        state.copyWith(
          status: OnboardingStatus.loadFailed,
          message: () => e.message,
        ),
      );
    }
  }

  void _onBack(OnboardingBackPressed event, Emitter<OnboardingState> emit) {
    final index = state.step.index;
    if (index == 0) return;
    emit(
      state.copyWith(
        step: OnboardingStep.values[index - 1],
        showProblem: false,
      ),
    );
  }

  void _onInterestsSkipped(
    OnboardingInterestsSkipped event,
    Emitter<OnboardingState> emit,
  ) {
    if (state.step != OnboardingStep.interests) return;
    emit(
      state.copyWith(
        draft: state.draft.copyWith(interestIds: const {}),
        step: OnboardingStep.photo,
        showProblem: false,
        message: () => null,
      ),
    );
  }

  Future<void> _onNext(
    OnboardingNextPressed event,
    Emitter<OnboardingState> emit,
  ) async {
    if (state.status == OnboardingStatus.submitting) return;
    if (state.problem != null) {
      emit(state.copyWith(showProblem: true));
      return;
    }
    if (!state.isLastStep) {
      emit(
        state.copyWith(
          step: OnboardingStep.values[state.step.index + 1],
          showProblem: false,
          message: () => null,
        ),
      );
      return;
    }
    await _submit(emit);
  }

  Future<void> _submit(Emitter<OnboardingState> emit) async {
    emit(
      state.copyWith(status: OnboardingStatus.submitting, message: () => null),
    );
    Profile profile;
    try {
      profile = await _profiles.saveOnboarding(state.draft);
    } on ApiException catch (e) {
      // Send the user back to the step that holds the rejected field.
      final step = e.fieldErrors.keys.map(_stepForField).nonNulls.firstOrNull;
      emit(
        state.copyWith(
          status: OnboardingStatus.submitFailed,
          step: step,
          message: () => e.message,
        ),
      );
      return;
    }

    String? warning;
    try {
      if (state.photo != null) {
        profile = profile.withAvatar(
          await _profiles.uploadAvatar(state.photo!),
        );
      } else if (_hadPhoto && state.avatarUrl == null) {
        await _profiles.removeAvatar();
        profile = profile.withAvatar(null);
      }
    } on ApiException {
      warning = tr(
        'Your profile is saved, but the photo did not upload. '
        'You can add it again from Settings.',
      );
    }
    emit(
      state.copyWith(
        status: OnboardingStatus.done,
        saved: profile,
        warning: warning,
      ),
    );
  }

  static OnboardingStep? _stepForField(String field) {
    final name = field.split('.').first;
    return switch (name) {
      'nickname' ||
      'displayName' ||
      'dateOfBirth' ||
      'country' ||
      'bio' => OnboardingStep.aboutYou,
      'speaks' => OnboardingStep.speak,
      'learning' => OnboardingStep.learn,
      'goals' || 'weeklyGoalMinutes' || 'exchangeType' => OnboardingStep.goals,
      'interestIds' => OnboardingStep.interests,
      _ => null,
    };
  }
}
