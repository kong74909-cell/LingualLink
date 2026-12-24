import 'dart:convert';
import 'dart:typed_data';

import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/router.dart';
import 'package:lingual_link/core/config/app_config.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/core/validation/validators.dart';
import 'package:lingual_link/features/auth/data/auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'package:lingual_link/features/auth/session/session_cubit.dart';
import 'package:lingual_link/features/onboarding/bloc/onboarding_bloc.dart';
import 'package:lingual_link/features/onboarding/bloc/onboarding_draft.dart';
import 'package:lingual_link/features/profile/data/models.dart';

import 'fakes.dart';

void main() {
  test('a release needs an API address that a phone can reach', () {
    List<String> missing(String api, {required bool release}) => AppConfig(
      supabaseUrl: 'https://example.supabase.co',
      supabaseKey: 'key',
      apiBaseUrl: api,
      release: release,
    ).missing;
    const local = 'http://10.0.2.2:8080/api/v1';
    expect(missing(local, release: false), isEmpty);
    expect(missing(local, release: true), hasLength(1));
    expect(missing('', release: true), ['API_BASE_URL']);
    expect(missing('https://api.example.com/api/v1', release: true), isEmpty);
  });

  group('Validators', () {
    test('email', () {
      expect(Validators.email(''), isNotNull);
      expect(Validators.email('aina@'), isNotNull);
      expect(Validators.email('aina@example'), isNotNull);
      expect(Validators.email(' aina@example.com '), isNull);
    });

    test('new password needs 8+ characters with letters and numbers', () {
      expect(Validators.newPassword('short1'), isNotNull);
      expect(Validators.newPassword('onlyletters'), isNotNull);
      expect(Validators.newPassword('12345678'), isNotNull);
      expect(Validators.newPassword('lingua2026'), isNull);
    });

    test('date of birth must be 18 or older', () {
      final today = DateTime(2026, 12, 16);
      expect(Validators.dateOfBirth(null, today: today), isNotNull);
      expect(
        Validators.dateOfBirth(DateTime(2008, 12, 17), today: today),
        isNotNull,
      );
      expect(
        Validators.dateOfBirth(DateTime(2008, 12, 16), today: today),
        isNull,
      );
      expect(
        Validators.dateOfBirth(DateTime(1890, 1, 1), today: today),
        isNotNull,
      );
    });

    test('dates are sent as YYYY-MM-DD and shown in words', () {
      expect(isoDate(DateTime(2000, 5, 7)), '2000-05-07');
      expect(displayDate(DateTime(2000, 5, 7)), '7 May 2000');
      expect(parseIsoDate('2000-05-07'), DateTime(2000, 5, 7));
    });
  });

  group('describeAuthException', () {
    test('turns Supabase codes into plain messages', () {
      AuthFailure of(String code, String msg) =>
          describeAuthException(AuthException(msg, code: code));
      expect(
        of('invalid_credentials', 'x').kind,
        AuthFailureKind.invalidCredentials,
      );
      expect(of('email_exists', 'x').kind, AuthFailureKind.emailTaken);
      final closed = of(
        'email_provider_disabled',
        'Email signups are disabled',
      );
      expect(closed.kind, AuthFailureKind.unavailable);
      expect(closed.message, isNot(contains('disabled')));
      expect(
        of('email_address_invalid', 'x').kind,
        AuthFailureKind.invalidEmail,
      );
    });
  });

  group('sessionRedirect', () {
    test('signed-out users only see the sign-in pages', () {
      expect(
        sessionRedirect(SessionStatus.signedOut, Routes.home),
        Routes.welcome,
      );
      expect(sessionRedirect(SessionStatus.signedOut, Routes.register), isNull);
      expect(
        sessionRedirect(SessionStatus.signedOut, Routes.verifyEmail),
        isNull,
      );
    });

    test('new users must finish onboarding first', () {
      expect(
        sessionRedirect(SessionStatus.needsOnboarding, Routes.home),
        Routes.onboarding,
      );
      expect(
        sessionRedirect(SessionStatus.needsOnboarding, Routes.onboarding),
        isNull,
      );
    });

    test('ready users land on Home and can open Settings', () {
      expect(sessionRedirect(SessionStatus.ready, Routes.login), Routes.home);
      expect(
        sessionRedirect(SessionStatus.ready, Routes.onboarding),
        Routes.home,
      );
      expect(sessionRedirect(SessionStatus.ready, Routes.editProfile), isNull);
    });

    test('loading, offline and suspended each have one page', () {
      expect(
        sessionRedirect(SessionStatus.loadingProfile, Routes.home),
        Routes.splash,
      );
      expect(
        sessionRedirect(SessionStatus.serverUnavailable, Routes.home),
        Routes.offline,
      );
      expect(
        sessionRedirect(SessionStatus.suspended, Routes.home),
        Routes.suspended,
      );
    });
  });

  group('SessionCubit', () {
    blocTest<SessionCubit, SessionState>(
      'starts signed out when there is no saved session',
      build: () => SessionCubit(FakeAuthRepository(), FakeProfileRepository()),
      act: (c) => c.start(),
      expect: () => [const SessionState(SessionStatus.signedOut)],
    );

    blocTest<SessionCubit, SessionState>(
      'a saved session without a profile goes to onboarding',
      build: () => SessionCubit(
        FakeAuthRepository(signedInAs: 'user-1'),
        FakeProfileRepository(),
      ),
      act: (c) => c.start(),
      expect: () => [
        const SessionState(SessionStatus.loadingProfile),
        isA<SessionState>().having(
          (s) => s.status,
          'status',
          SessionStatus.needsOnboarding,
        ),
      ],
    );

    blocTest<SessionCubit, SessionState>(
      'a suspended account is held on the suspended page',
      build: () => SessionCubit(
        FakeAuthRepository(signedInAs: 'user-1'),
        FakeProfileRepository(profile: completedProfile(status: 'suspended')),
      ),
      act: (c) => c.start(),
      skip: 1,
      expect: () => [
        isA<SessionState>().having(
          (s) => s.status,
          'status',
          SessionStatus.suspended,
        ),
      ],
    );

    blocTest<SessionCubit, SessionState>(
      'an unreachable API is reported, not treated as signed out',
      build: () => SessionCubit(
        FakeAuthRepository(signedInAs: 'user-1'),
        FakeProfileRepository(
          fetchError: const ApiException(
            ApiErrorKind.network,
            'No connection.',
          ),
        ),
      ),
      act: (c) => c.start(),
      skip: 1,
      expect: () => [
        const SessionState(
          SessionStatus.serverUnavailable,
          message: 'No connection.',
        ),
      ],
    );

    late FakeAuthRepository rejected;
    blocTest<SessionCubit, SessionState>(
      'a token the API rejects signs the user out',
      build: () {
        rejected = FakeAuthRepository(signedInAs: 'user-1');
        return SessionCubit(
          rejected,
          FakeProfileRepository(
            fetchError: const ApiException(
              ApiErrorKind.unauthorized,
              'Expired.',
            ),
          ),
        );
      },
      act: (c) => c.start(),
      verify: (c) {
        expect(rejected.signOuts, 1);
        expect(c.state.status, SessionStatus.signedOut);
      },
    );
  });

  group('OnboardingBloc', () {
    OnboardingState filled(OnboardingState s) => s;

    test('loads the lists and pre-fills what sign-up collected', () async {
      final bloc = OnboardingBloc(
        profiles: FakeProfileRepository(),
        profile: Profile(
          id: 'u',
          email: 'a@b.co',
          nickname: 'Mochi',
          displayName: 'Aina',
          dateOfBirth: DateTime(2000, 5, 17),
          onboardingCompleted: false,
        ),
      )..add(const OnboardingStarted());
      await expectLater(
        bloc.stream,
        emitsThrough(
          isA<OnboardingState>().having(
            (s) => s.reference,
            'reference',
            reference,
          ),
        ),
      );
      expect(bloc.state.draft.displayName, 'Aina');
      expect(bloc.state.draft.dateOfBirth, DateTime(2000, 5, 17));
      await bloc.close();
    });

    blocTest<OnboardingBloc, OnboardingState>(
      'Continue on an unfinished step explains what is missing',
      build: () => OnboardingBloc(profiles: FakeProfileRepository()),
      act: (b) => b.add(const OnboardingNextPressed()),
      expect: () => [
        isA<OnboardingState>()
            .having((s) => s.showProblem, 'showProblem', true)
            .having((s) => s.step, 'step', OnboardingStep.aboutYou)
            .having((s) => s.problem, 'problem', contains('name')),
      ],
    );

    test('a language can be spoken and learned at the same time', () {
      var d = const OnboardingDraft()
          .toggleLearning(1, 'advanced')
          .toggleSpoken(1, 'native');
      expect((d.speaks, d.learning).toString(), '({1: native}, {1: advanced})');
      d = d.toggleSpoken(1, 'native');
      expect((d.speaks, d.learning).toString(), '({}, {1: advanced})');
    });

    test('interests stop at 10', () {
      var d = const OnboardingDraft();
      for (var i = 1; i <= 11; i++) {
        d = d.toggleInterest(i);
      }
      expect(d.interestIds.length, OnboardingDraft.maxInterests);
    });

    final complete = OnboardingDraft(
      nickname: 'Mochi',
      displayName: ' Aina ',
      dateOfBirth: DateTime(2000, 5, 17),
      country: 'Malaysia',
      speaks: const {1: 'native'},
      learning: const {5: 'beginner'},
      goals: const {'travel'},
      interestIds: const {1, 2, 3},
    );

    Future<OnboardingBloc> atLastStep(
      FakeProfileRepository repo, {
      Profile? profile,
    }) async {
      final bloc = OnboardingBloc(profiles: repo, profile: profile)
        ..add(const OnboardingStarted())
        ..add(OnboardingDraftChanged(complete));
      for (var i = 0; i < OnboardingStep.values.length - 1; i++) {
        bloc.add(const OnboardingNextPressed());
      }
      await expectLater(
        bloc.stream,
        emitsThrough(
          isA<OnboardingState>().having(
            (s) => s.step,
            'step',
            OnboardingStep.photo,
          ),
        ),
      );
      return bloc;
    }

    test('finishing saves the profile and uploads the photo', () async {
      final repo = FakeProfileRepository();
      final bloc = await atLastStep(repo);
      final photo = Uint8List.fromList([1, 2, 3]);
      bloc
        ..add(OnboardingPhotoChanged(photo))
        ..add(const OnboardingNextPressed());
      await expectLater(
        bloc.stream,
        emitsThrough(
          isA<OnboardingState>().having(
            (s) => s.status,
            'status',
            OnboardingStatus.done,
          ),
        ),
      );
      expect(repo.savedJson, {
        'nickname': 'Mochi',
        'displayName': 'Aina',
        'dateOfBirth': '2000-05-17',
        'country': 'Malaysia',
        'bio': '',
        'speaks': [
          {'languageId': 1, 'level': 'native'},
        ],
        'learning': [
          {'languageId': 5, 'level': 'beginner'},
        ],
        'goals': ['travel'],
        'weeklyGoalMinutes': 60,
        'exchangeType': 'mutual',
        'interestIds': [1, 2, 3],
      });
      expect(repo.uploaded, photo);
      expect(bloc.state.saved!.avatarUrl, 'https://cdn.test/avatar.png');
      expect(bloc.state.warning, isNull);
      await bloc.close();
    });

    test('a failed photo upload still keeps the saved profile', () async {
      final repo = FakeProfileRepository()
        ..uploadError = const ApiException(ApiErrorKind.network, 'offline');
      final bloc = await atLastStep(repo);
      bloc
        ..add(OnboardingPhotoChanged(Uint8List(4)))
        ..add(const OnboardingNextPressed());
      await expectLater(
        bloc.stream,
        emitsThrough(
          isA<OnboardingState>().having(
            (s) => s.status,
            'status',
            OnboardingStatus.done,
          ),
        ),
      );
      expect(repo.savedJson, isNotNull);
      expect(bloc.state.warning, contains('photo did not upload'));
      await bloc.close();
    });

    test('removing an existing photo deletes it on save', () async {
      final repo = FakeProfileRepository();
      final bloc = await atLastStep(
        repo,
        profile: completedProfile().withAvatar('https://cdn.test/old.png'),
      );
      bloc
        ..add(const OnboardingPhotoChanged(null))
        ..add(const OnboardingNextPressed());
      await expectLater(
        bloc.stream,
        emitsThrough(
          isA<OnboardingState>().having(
            (s) => s.status,
            'status',
            OnboardingStatus.done,
          ),
        ),
      );
      expect(repo.removed, 1);
      expect(bloc.state.saved!.avatarUrl, isNull);
      await bloc.close();
    });

    test('a field the API rejects sends the user back to its step', () async {
      final repo = FakeProfileRepository(
        saveError: const ApiException(
          ApiErrorKind.invalidInput,
          'You must be 18 or older to use LinguaLink.',
          fieldErrors: {
            'dateOfBirth': 'You must be 18 or older to use LinguaLink.',
          },
        ),
      );
      final bloc = await atLastStep(repo);
      bloc.add(const OnboardingNextPressed());
      await expectLater(
        bloc.stream,
        emitsThrough(
          isA<OnboardingState>()
              .having((s) => s.status, 'status', OnboardingStatus.submitFailed)
              .having((s) => s.step, 'step', OnboardingStep.aboutYou)
              .having((s) => s.message, 'message', contains('18')),
        ),
      );
      filled(bloc.state);
      await bloc.close();
    });
  });

  group('ApiClient', () {
    test('adds the token, and renews it once after a 401', () async {
      final adapter = _ScriptedAdapter([
        (
          401,
          {
            'error': {'code': 'invalid_token', 'message': 'Expired.'},
          },
        ),
        (200, {'id': 'user-1'}),
      ]);
      final tokens = _Tokens();
      final api = ApiClient(
        baseUrl: 'https://api.test/api/v1',
        tokens: tokens,
        dio: Dio()..httpClientAdapter = adapter,
      );
      expect(await api.get('users/me'), {'id': 'user-1'});
      expect(adapter.tokens, ['Bearer old', 'Bearer new']);
      expect(
        adapter.requests.first.uri.toString(),
        'https://api.test/api/v1/users/me',
      );
      expect(tokens.refreshes, 1);
    });

    test('turns validation errors into field messages', () async {
      final api = ApiClient(
        baseUrl: 'https://api.test/api/v1',
        tokens: _Tokens(),
        dio: Dio()
          ..httpClientAdapter = _ScriptedAdapter([
            (
              422,
              {
                'error': {
                  'code': 'invalid_input',
                  'message': 'Choose at least 3 interests.',
                  'details': [
                    {
                      'field': 'interestIds',
                      'message': 'Choose at least 3 interests.',
                    },
                  ],
                },
              },
            ),
          ]),
      );
      await expectLater(
        api.put('users/me/onboarding', {}),
        throwsA(
          isA<ApiException>()
              .having((e) => e.kind, 'kind', ApiErrorKind.invalidInput)
              .having((e) => e.fieldErrors['interestIds'], 'field', isNotNull),
        ),
      );
    });

    test('hides server error details behind a friendly message', () async {
      final api = ApiClient(
        baseUrl: 'https://api.test/api/v1',
        tokens: _Tokens(),
        dio: Dio()
          ..httpClientAdapter = _ScriptedAdapter([
            (
              500,
              {
                'error': {'code': 'server_error', 'message': 'stack trace…'},
              },
            ),
          ]),
      );
      await expectLater(
        api.get('users/me'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.kind, 'kind', ApiErrorKind.server)
              .having((e) => e.message, 'message', isNot(contains('stack'))),
        ),
      );
    });
  });
}

class _Tokens implements AccessTokenSource {
  String token = 'old';
  int refreshes = 0;

  @override
  String? get accessToken => token;

  @override
  Future<String?> refreshAccessToken() async {
    refreshes++;
    return token = 'new';
  }
}

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.responses);
  final List<(int, Object)> responses;
  final requests = <RequestOptions>[];

  /// Authorization header of each request, copied when it was sent.
  final tokens = <Object?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    tokens.add(options.headers['Authorization']);
    final (status, body) = responses.removeAt(0);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
