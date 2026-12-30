import 'package:flutter/foundation.dart';

import 'dart:async';

import 'package:dio/dio.dart' show BaseOptions, Dio, DioException, Options;
import 'package:flutter/services.dart' show PlatformException;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/language/language.dart';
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
  google,
  network,
  unknown,
}

class AuthFailure implements Exception {
  const AuthFailure(this.kind, this._message);
  final AuthFailureKind kind;
  final String _message;

  /// What to tell the member, in the app's language.
  String get message => tr(_message);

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
    required String nickname,
    required DateTime dateOfBirth,
  });

  Future<void> signIn({required String email, required String password});

  /// Opens Google in the browser. [userChanges] tells when the member is back
  /// and logged in; a new account is made on the first login.
  Future<void> signInWithGoogle();

  /// The name on the Google account, to begin the profile with.
  String? get googleName;

  /// The email of a member who has only ever logged in with Google, and so may
  /// have no password. Null for everybody else.
  String? get googleOnlyEmail;
  Future<void> resendConfirmation(String email);
  Future<void> signOut();
  ValueNotifier<bool> get recovering;

  /// Why the last reset link could not be used, until the app has shown it.
  ValueNotifier<AuthFailure?> get linkFailure;
  Future<void> sendReset(String email);
  Future<void> verifyReset(String email, String proof);
  Future<void> changePassword(String password, {String? current});

  /// Logs the signed-in member in once more. The API only deletes an account
  /// right after this.
  Future<void> confirmPassword(String password);
}

class SupabaseAuthRepository implements AuthRepository {
  /// [recovering] is true when the app closed before the new password was
  /// saved: the reset link has signed the member in by then.
  SupabaseAuthRepository(
    this._auth, {
    required this.projectUrl,
    this.googleReady,
    bool recovering = false,
  }) : recovering = ValueNotifier(recovering && _auth.currentSession != null);
  final String projectUrl;
  final GoTrueClient _auth;

  /// Whether Google login is switched on in Supabase. Without this check the
  /// browser would show the member a technical error instead of Google.
  final Future<bool> Function()? googleReady;

  /// Where Google and the confirmation email send the phone back to.
  static const _callback = 'lingualink://auth/callback';

  @override
  final ValueNotifier<bool> recovering;
  @override
  final linkFailure = ValueNotifier<AuthFailure?>(null);
  @override
  Future<void> sendReset(String email) => _guard(
    () => _auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: 'lingualink://auth/reset',
    ),
  );
  @override
  Future<void> verifyReset(String email, String proof) => _guard(() async {
    final value = proof.trim();
    if (RegExp(r'^\d{6,10}$').hasMatch(value)) {
      await _auth.verifyOTP(
        email: email.trim(),
        token: value,
        type: OtpType.recovery,
      );
    } else {
      final uri = Uri.tryParse(value);
      final token = uri?.queryParameters['token'];
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host != Uri.parse(projectUrl).host ||
          uri.path != '/auth/v1/verify' ||
          uri.queryParameters['type'] != 'recovery' ||
          token == null ||
          token.isEmpty) {
        throw const AuthFailure(
          AuthFailureKind.unknown,
          'Enter the code or copy the original reset link from your email.',
        );
      }
      await _auth.verifyOTP(tokenHash: token, type: OtpType.recovery);
    }
  });
  @override
  Future<void> changePassword(String password, {String? current}) =>
      _guard(() async {
        if (current != null) {
          await _confirm(current);
        } else if (!recovering.value) {
          throw const AuthFailure(
            AuthFailureKind.unknown,
            'Request a new reset link.',
          );
        }
        await _auth.updateUser(
          UserAttributes(password: password, currentPassword: current),
        );
        recovering.value = false;
      });
  @override
  Future<void> confirmPassword(String password) =>
      _guard(() => _confirm(password));

  Future<void> _confirm(String password) async {
    final email = _auth.currentUser?.email;
    if (email == null) {
      throw const AuthFailure(AuthFailureKind.unknown, 'Log in again.');
    }
    await _auth.signInWithPassword(email: email, password: password);
  }

  @override
  Stream<String?> get userChanges => _auth.onAuthStateChange
      // Links that fail arrive here as errors, and so do lost connections,
      // which the auth client retries by itself.
      .handleError((Object e) {
        final failure = e is AuthException ? describeLinkError(e) : null;
        if (failure != null) linkFailure.value = failure;
      })
      .map((state) {
        if (state.event == AuthChangeEvent.passwordRecovery) {
          recovering.value = true;
        }
        if (state.session == null) recovering.value = false;
        return state.session?.user.id;
      })
      .distinct();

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
    required String nickname,
    required DateTime dateOfBirth,
  }) => _guard(() async {
    final response = await _auth.signUp(
      email: email.trim(),
      password: password,
      emailRedirectTo: _callback,
      data: {
        'display_name': displayName.trim(),
        'nickname': nickname.trim(),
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
  Future<void> resendConfirmation(String email) => _guard(
    () => _auth.resend(
      type: OtpType.signup,
      email: email.trim(),
      emailRedirectTo: _callback,
    ),
  );

  @override
  Future<void> signInWithGoogle() => _guard(() async {
    try {
      if (await googleReady?.call() == false) {
        throw const AuthFailure(
          AuthFailureKind.google,
          'Google login is not available yet. Use your email and password.',
        );
      }
      final opened = await _auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: _callback,
        // Otherwise Google picks the last account without asking.
        queryParams: {'prompt': 'select_account'},
      );
      if (!opened) throw _noBrowser;
    } on DioException {
      throw _network;
    } on PlatformException {
      throw _noBrowser;
    }
  });

  static const _noBrowser = AuthFailure(
    AuthFailureKind.google,
    'Your browser could not be opened.',
  );

  @override
  String? get googleName {
    final about = _auth.currentUser?.userMetadata;
    final name = (about?['full_name'] ?? about?['name'])?.toString().trim();
    if (name == null || name.isEmpty) return null;
    return name.length > 40 ? name.substring(0, 40).trim() : name;
  }

  @override
  String? get googleOnlyEmail {
    final user = _auth.currentUser;
    final ways = user?.appMetadata['providers'];
    return ways is List && ways.contains('google') && !ways.contains('email')
        ? user?.email
        : null;
  }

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

/// Asks Supabase whether Google login is switched on for this project.
Future<bool> googleLoginReady(String projectUrl, String publishableKey) async {
  const wait = Duration(seconds: 10);
  final dio = Dio(BaseOptions(connectTimeout: wait, receiveTimeout: wait));
  try {
    final answer = await dio.get<Map<String, dynamic>>(
      '$projectUrl/auth/v1/settings',
      options: Options(headers: {'apikey': publishableKey}),
    );
    final external = answer.data?['external'];
    return external is Map && external['google'] == true;
  } finally {
    dio.close();
  }
}

/// What to tell someone who came back from an email link or from Google
/// without being logged in, or null when [e] is not about that.
AuthFailure? describeLinkError(AuthException e) {
  // Errors carried by the link itself have their code in statusCode.
  final codes = {e.code, e.statusCode};
  if (e.message.contains('Code verifier') ||
      codes.contains('bad_code_verifier')) {
    return const AuthFailure(
      AuthFailureKind.unknown,
      'Open the link on the phone where you asked for it, or ask for a new one here.',
    );
  }
  const expired = {'otp_expired', 'flow_state_expired', 'flow_state_not_found'};
  if (codes.any(expired.contains)) {
    return const AuthFailure(
      AuthFailureKind.unknown,
      'This link has expired or was already used. Open the newest email, or ask for a new one.',
    );
  }
  if (codes.contains('signup_disabled')) return _signUpsPaused;
  // An email link always says otp_expired, so this comes from Google.
  if (codes.contains('access_denied')) {
    return const AuthFailure(
      AuthFailureKind.google,
      'You did not finish logging in with Google.',
    );
  }
  if (codes.contains('server_error')) {
    return const AuthFailure(
      AuthFailureKind.google,
      'Google login did not work. Try again, or use your email and password.',
    );
  }
  return null;
}

const _signUpsPaused = AuthFailure(
  AuthFailureKind.unavailable,
  'New sign-ups are paused right now. Try again later.',
);

AuthFailure describeAuthException(AuthException e) {
  final code = e.code ?? '';
  final message = e.message.toLowerCase();
  if (code == 'otp_expired' || code == 'otp_disabled') {
    return const AuthFailure(
      AuthFailureKind.unknown,
      'The reset code has expired or is invalid. Request another email.',
    );
  }
  if (code == 'same_password') {
    return const AuthFailure(
      AuthFailureKind.weakPassword,
      'Choose a different password.',
    );
  }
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
    return _signUpsPaused;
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
