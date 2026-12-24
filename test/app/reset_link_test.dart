import 'dart:convert';
import 'dart:io';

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

  test('confirming the password logs the same member in again', () async {
    final asked = <Object?>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final body = jsonDecode(await utf8.decodeStream(request)) as Map;
      asked.add((request.uri.path, body['email'], body['password']));
      final right = body['password'] == 'lingua2026';
      final user = {
        'id': 'user-1',
        'aud': 'authenticated',
        'email': 'aina@example.com',
        'app_metadata': <String, Object?>{},
        'user_metadata': <String, Object?>{},
        'created_at': '2026-12-24T00:00:00Z',
      };
      request.response
        ..statusCode = right ? 200 : 400
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode(
            right
                ? {
                    'access_token': 'token-${asked.length}',
                    'token_type': 'bearer',
                    'expires_in': 3600,
                    'refresh_token': 'refresh',
                    'user': user,
                  }
                : {
                    'code': 400,
                    'error_code': 'invalid_credentials',
                    'msg': 'Invalid login credentials',
                  },
          ),
        );
      await request.response.close();
    });
    final auth = GoTrueClient(
      url: 'http://127.0.0.1:${server.port}/auth/v1',
      autoRefreshToken: false,
      flowType: AuthFlowType.implicit,
    );
    final repo = repository(auth);
    final users = <String?>[];
    final listening = repo.userChanges.listen(users.add);
    await expectLater(repo.confirmPassword('x'), throwsA(isA<AuthFailure>()));
    expect(asked, isEmpty, reason: 'nobody is logged in');

    await repo.signIn(email: 'aina@example.com', password: 'lingua2026');
    await expectLater(
      repo.confirmPassword('wrong'),
      throwsA(
        isA<AuthFailure>().having(
          (e) => e.kind,
          'kind',
          AuthFailureKind.invalidCredentials,
        ),
      ),
    );
    expect(repo.accessToken, 'token-1');
    await repo.confirmPassword('lingua2026');
    // The API needs the new token: it says when the password was entered.
    expect(repo.accessToken, 'token-3');
    expect(asked.last, ('/auth/v1/token', 'aina@example.com', 'lingua2026'));
    await pumpEventQueue();
    expect(users.whereType<String>(), ['user-1']);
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
