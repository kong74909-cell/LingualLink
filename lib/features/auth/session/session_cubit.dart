import 'package:flutter/foundation.dart';

import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/offline_store.dart';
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
  SessionCubit(this._auth, this._profiles, {this.beforeSignOut, this.store})
    : super(const SessionState(SessionStatus.initializing));

  final AuthRepository _auth;
  ValueListenable<bool> get recovering => _auth.recovering;
  final ProfileRepository _profiles;

  /// Runs while the session can still reach the API, such as removing this
  /// phone from push notifications.
  final Future<void> Function()? beforeSignOut;

  /// Null when nothing can be kept on this phone.
  final OfflineStore? store;
  StreamSubscription<String?>? _subscription;
  String? _userId;

  /// The profile on screen is the one this phone saved earlier.
  bool _fromPhone = false;

  void start() {
    _subscription = _auth.userChanges.listen(_onUser);
    _onUser(_auth.currentUserId);
  }

  void _onUser(String? userId) {
    if (userId == _userId && state.status != SessionStatus.initializing) return;
    final before = _userId;
    _userId = userId;
    _fromPhone = false;
    // The session may have ended by itself: what was not sent yet stays for
    // the next time this member logs in.
    if (before != null && before != userId) {
      unawaited(store?.clear(before, keepPending: true));
    }
    if (userId != null) store?.open(userId);
    if (userId == null) {
      emit(const SessionState(SessionStatus.signedOut));
    } else {
      loadProfile();
    }
  }

  /// Opens the app with the profile this phone saved, and asks the API for the
  /// present one meanwhile: a free server can take a minute to wake up. Without
  /// a saved profile the member has to wait for the API.
  Future<void> loadProfile() async {
    final userId = _userId;
    emit(const SessionState(SessionStatus.loadingProfile));
    final saved = await _savedProfile(userId);
    if (userId != _userId || isClosed) return;
    if (saved != null) {
      _fromPhone = true;
      emit(SessionState(SessionStatus.ready, profile: saved));
      return refresh();
    }
    try {
      final profile = await _profiles.fetchMe();
      if (userId == _userId && !isClosed) profileUpdated(profile);
    } on ApiException catch (e) {
      if (userId != _userId || isClosed) return;
      if (e.kind == ApiErrorKind.unauthorized) {
        await _end();
      } else {
        emit(SessionState(SessionStatus.serverUnavailable, message: e.message));
      }
    }
  }

  /// Only one that opens the tabs: a suspended member has to ask the API.
  Future<Profile?> _savedProfile(String? userId) async {
    final store = this.store;
    if (store == null || userId == null) return null;
    final saved = await store.read(userId, OfflineStore.profile);
    if (saved == null) return null;
    try {
      final profile = Profile.fromJson(saved.data as Map<String, dynamic>);
      return profile.onboardingCompleted && !profile.isSuspended
          ? profile
          : null;
    } catch (_) {
      return null; // Saved by a version that wrote it differently.
    }
  }

  /// Replaces a profile that came from the phone, once the API can be reached.
  Future<void> refreshSaved() async {
    if (_fromPhone) await refresh();
  }

  /// Asks the API for the profile. The page stays as it is until the answer is
  /// there, and also when the API cannot be reached.
  Future<void> refresh() async {
    final userId = _userId;
    if (userId == null) return;
    final before = state.profile;
    try {
      final profile = await _profiles.fetchMe();
      if (userId != _userId || isClosed) return;
      // The member saved a change meanwhile, which this answer may not have.
      if (state.profile != before) return;
      profileUpdated(profile);
    } on ApiException catch (e) {
      if (userId == _userId && e.kind == ApiErrorKind.unauthorized) {
        await _end();
      }
    }
  }

  void profileUpdated(Profile profile) {
    _fromPhone = false;
    unawaited(store?.write(profile.id, OfflineStore.profile, profile.toJson()));
    final status = profile.isSuspended
        ? SessionStatus.suspended
        : profile.onboardingCompleted
        ? SessionStatus.ready
        : SessionStatus.needsOnboarding;
    emit(SessionState(status, profile: profile));
  }

  /// The member chose to log out: nothing of theirs stays on the phone.
  Future<void> signOut() async {
    final userId = _userId;
    await _end();
    if (userId != null) await store?.clear(userId);
  }

  /// Deletes the account for good, and everything of it on this phone. Throws
  /// an [AuthFailure] or [ApiException] when the account is still there.
  Future<void> deleteAccount(String password) async {
    try {
      await _auth.confirmPassword(password);
      await _profiles.deleteAccount();
    } catch (_) {
      // It may have worked, now or a moment ago, and only the answer got lost.
      if (!await _deleted()) rethrow;
    }
    await signOut();
  }

  Future<bool> _deleted() async {
    try {
      await _profiles.fetchMe();
      return false;
    } on ApiException catch (e) {
      return e.code == 'account_deleted';
    }
  }

  Future<void> _end() async {
    await beforeSignOut?.call();
    await _auth.signOut();
  }

  @override
  Future<void> close() {
    _subscription?.cancel();
    return super.close();
  }
}
