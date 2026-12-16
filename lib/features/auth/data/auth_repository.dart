import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/api_client.dart';
import '../../../core/validation/validators.dart';

enum AuthFailureKind {
  invalidCredentials,
  emailNotConfirmed,
  emailTaken,
  weakPassword,
  rateLimited,
  invalidEmail,
  unavailable,
  network,
  unknown,
}

class AuthFailure implements Exception {
  const AuthFailure(this.kind, this.message);
  final AuthFailureKind kind;
  final String message;

  @override
  String toString() => 'AuthFailure($kind): $message';
}

enum SignUpOutcome {
  /// The account exists and the user is signed in.
  signedIn,

  /// Supabase sent a confirmation email; the user signs in after opening it.
  confirmEmail,
}

/// Sign-up, sign-in and the session that the API client uses.
abstract interface class AuthRepository implements AccessTokenSource {
  /// Emits the signed-in user's id, or null after signing out.
  Stream<String?> get userChanges;
  String? get currentUserId;

  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String displayName,
    required DateTime dateOfBirth,
  });

  Future<void> signIn({required String email, required String password});
  Future<void> resendConfirmation(String email);
  Future<void> signOut();
}

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._auth);
  final GoTrueClient _auth;

  @override
  Stream<String?> get userChanges =>
      _auth.onAuthStateChange.map((state) => state.session?.user.id).distinct();

  @override
  String? get currentUserId => _auth.currentUser?.id;

  @override
  String? get accessToken => _auth.currentSession?.accessToken;

  @override
  Future<String?> refreshAccessToken() async {
    try {
      return (await _auth.refreshSession()).session?.accessToken;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String displayName,
    required DateTime dateOfBirth,
  }) => _guard(() async {
    final response = await _auth.signUp(
      email: email.trim(),
      password: password,
      data: {
        'display_name': displayName.trim(),
        'date_of_birth': isoDate(dateOfBirth),
      },
    );
    return response.session != null
        ? SignUpOutcome.signedIn
        : SignUpOutcome.confirmEmail;
  });

  @override
  Future<void> signIn({required String email, required String password}) =>
      _guard(
        () => _auth.signInWithPassword(email: email.trim(), password: password),
      );

  @override
  Future<void> resendConfirmation(String email) =>
      _guard(() => _auth.resend(type: OtpType.signup, email: email.trim()));

  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (_) {
      // Signing out locally still works when the server cannot be reached.
      await _auth.signOut(scope: SignOutScope.local);
    }
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AuthRetryableFetchException {
      // The auth client reports lost connections and 5xx errors this way.
      throw _network;
    } on AuthException catch (e) {
      throw describeAuthException(e);
    } on TimeoutException {
      throw _network;
    }
  }

  static const _network = AuthFailure(
    AuthFailureKind.network,
    "Can't reach LinguaLink. Check your internet connection.",
  );
}

AuthFailure describeAuthException(AuthException e) {
  final code = e.code ?? '';
  final message = e.message.toLowerCase();
  if (code == 'invalid_credentials' || message.contains('invalid login')) {
    return const AuthFailure(
      AuthFailureKind.invalidCredentials,
      'Email or password is incorrect.',
    );
  }
  if (code == 'email_not_confirmed' || message.contains('not confirmed')) {
    return const AuthFailure(
      AuthFailureKind.emailNotConfirmed,
      'Confirm your email first. Open the link we sent you, then log in.',
    );
  }
  if (code == 'user_already_exists' ||
      code == 'email_exists' ||
      message.contains('already registered')) {
    return const AuthFailure(
      AuthFailureKind.emailTaken,
      'An account with this email already exists. Log in instead.',
    );
  }
  if (code == 'weak_password' || e is AuthWeakPasswordException) {
    return const AuthFailure(
      AuthFailureKind.weakPassword,
      'Choose a stronger password: at least 8 characters with letters and numbers.',
    );
  }
  if (code.startsWith('over_') || e.statusCode == '429') {
    return const AuthFailure(
      AuthFailureKind.rateLimited,
      'Too many attempts. Wait a minute, then try again.',
    );
  }
  if (code == 'signup_disabled' ||
      code == 'email_provider_disabled' ||
      message.contains('signups are disabled')) {
    return const AuthFailure(
      AuthFailureKind.unavailable,
      'New sign-ups are paused right now. Try again later.',
    );
  }
  if (code == 'email_address_invalid' ||
      code == 'email_address_not_authorized') {
    return const AuthFailure(
      AuthFailureKind.invalidEmail,
      "This email address can't be used. Try a different one.",
    );
  }
  return AuthFailure(AuthFailureKind.unknown, e.message);
}
