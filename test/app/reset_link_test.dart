import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/features/auth/data/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What the Supabase client reports when a link from an email does not work.
void main() {
  GoTrueClient client() => GoTrueClient(
    url: 'https://project.supabase.co/auth/v1',
    autoRefreshToken: false,
    flowType: AuthFlowType.implicit,
  );
  SupabaseAuthRepository repository(
    GoTrueClient auth, {
    bool recovering = false,
  }) => SupabaseAuthRepository(
    auth,
    projectUrl: 'https://project.supabase.co',
    recovering: recovering,
  );

  test('an expired link becomes a message and the session goes on', () async {
    final auth = client();
    final repo = repository(auth);
    final users = <String?>[];
    final errors = <Object>[];
    final listening = repo.userChanges.listen(users.add, onError: errors.add);

    // The address Supabase sends the phone to, as received on Android.
    try {
      await auth.getSessionFromUrl(
        Uri.parse(
          'lingualink://auth/reset?error=access_denied&error_code=otp_expired'
          '&error_description=Email+link+is+invalid+or+has+expired',
        ),
      );
      fail('The link should not work.');
    } on AuthException catch (e, stack) {
      // ignore: invalid_use_of_internal_member
      auth.notifyException(e, stack);
    }
    await pumpEventQueue();
    expect(errors, isEmpty);
    expect(repo.linkFailure.value?.message, contains('has expired'));

    await auth.signOut(scope: SignOutScope.local);
    await pumpEventQueue();
    expect(users, [null]);
    await listening.cancel();
    auth.dispose();
  });

  test('a lost connection is not blamed on a link', () async {
    final auth = client();
    final repo = repository(auth);
    final errors = <Object>[];
    final listening = repo.userChanges.listen((_) {}, onError: errors.add);
    // ignore: invalid_use_of_internal_member
    auth.notifyException(AuthRetryableFetchException());
    await pumpEventQueue();
    expect(repo.linkFailure.value, isNull);
    expect(errors, isEmpty);
    await listening.cancel();
    auth.dispose();
  });

  test('a link opened on another phone says where to open it', () {
    expect(
      describeLinkError(
        const AuthException(
          'Code verifier could not be found in local storage.',
        ),
      )?.message,
      contains('on the phone where you asked for it'),
    );
  });

  test('an unfinished reset only continues while signed in', () {
    final auth = client();
    expect(repository(auth, recovering: true).recovering.value, isFalse);
    auth.dispose();
  });
}
