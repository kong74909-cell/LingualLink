import 'package:flutter/foundation.dart';

import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/network/api_client.dart';
import '../../profile/data/models.dart';
import '../../profile/data/profile_repository.dart';
import '../data/auth_repository.dart';

enum SessionStatus {
  /// Restoring a saved session at start-up.
  initializing,
  signedOut,
  loadingProfile,
  needsOnboarding,
  ready,
  suspended,

  /// Signed in, but the API could not be reached to load the profile.
  serverUnavailable,
}

class SessionState extends Equatable {
  const SessionState(this.status, {this.profile, this.message});

  final SessionStatus status;
  final Profile? profile;
  final String? message;

  @override
  List<Object?> get props => [status, profile, message];
}

/// Who is signed in and how far they are: drives the app's routing.
class SessionCubit extends Cubit<SessionState> {
  SessionCubit(this._auth, this._profiles, {this.beforeSignOut})
    : super(const SessionState(SessionStatus.initializing));

  final AuthRepository _auth;
  ValueListenable<bool> get recovering => _auth.recovering;
  final ProfileRepository _profiles;

  /// Runs while the session can still reach the API, such as removing this
  /// phone from push notifications.
  final Future<void> Function()? beforeSignOut;
  StreamSubscription<String?>? _subscription;
  String? _userId;

  void start() {
    _subscription = _auth.userChanges.listen(_onUser);
    _onUser(_auth.currentUserId);
  }

  void _onUser(String? userId) {
    if (userId == _userId && state.status != SessionStatus.initializing) return;
    _userId = userId;
    if (userId == null) {
      emit(const SessionState(SessionStatus.signedOut));
    } else {
      loadProfile();
    }
  }

  Future<void> loadProfile() async {
    final userId = _userId;
    emit(const SessionState(SessionStatus.loadingProfile));
    try {
      final profile = await _profiles.fetchMe();
      if (userId == _userId) profileUpdated(profile);
    } on ApiException catch (e) {
      if (userId != _userId) return;
      if (e.kind == ApiErrorKind.unauthorized) {
        await signOut();
      } else {
        emit(SessionState(SessionStatus.serverUnavailable, message: e.message));
      }
    }
  }

  void profileUpdated(Profile profile) {
    final status = profile.isSuspended
        ? SessionStatus.suspended
        : profile.onboardingCompleted
        ? SessionStatus.ready
        : SessionStatus.needsOnboarding;
    emit(SessionState(status, profile: profile));
  }

  Future<void> signOut() async {
    await beforeSignOut?.call();
    await _auth.signOut();
  }

  @override
  Future<void> close() {
    _subscription?.cancel();
    return super.close();
  }
}
