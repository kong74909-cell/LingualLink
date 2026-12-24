import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/core/widgets/brand.dart';
import 'package:lingual_link/features/auth/data/auth_repository.dart';
import 'package:lingual_link/features/location/locator.dart';
import 'package:lingual_link/features/onboarding/bloc/onboarding_draft.dart';
import 'package:lingual_link/features/profile/data/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'location_fakes.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpApp(
    WidgetTester t, {
    FakeAuthRepository? auth,
    FakeProfileRepository? profiles,
    ThemeCubit? theme,
    FakeLocator? phone,
  }) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepositoryProvider<Locator>.value(
        value: phone ?? FakeLocator(),
        child: LinguaLinkApp(
          auth: auth ?? FakeAuthRepository(),
          profiles: profiles ?? FakeProfileRepository(),
          theme: theme ?? ThemeCubit(),
          language: LanguageCubit(),
        ),
      ),
    );
    await settle(t);
  }

  testWidgets('sign up, complete every onboarding step and reach Home', (
    t,
  ) async {
    final auth = FakeAuthRepository();
    final profiles = FakeProfileRepository(
      // What the sign-up trigger stores from the registration form.
      profile: Profile(
        id: 'user-1',
        email: 'aina@example.com',
        nickname: 'Mochi',
        displayName: 'Aina',
        dateOfBirth: DateTime(2000, 5, 17),
        onboardingCompleted: false,
      ),
    );
    final theme = ThemeCubit();
    final phone = FakeLocator();
    await pumpApp(
      t,
      auth: auth,
      profiles: profiles,
      theme: theme,
      phone: phone,
    );

    expect(find.text('Speak a new language with real people.'), findsOneWidget);
    await tapAndSettle(t, find.text('Create account'));
    expect(find.text('Step 1 of 7'), findsOneWidget);

    // Sending the empty form explains every problem.
    await tapAndSettle(t, find.widgetWithText(FilledButton, 'Create account'));
    expect(find.text('Enter your email.'), findsOneWidget);
    expect(find.text('Enter your date of birth.'), findsOneWidget);
    expect(find.text('Tick the box to continue.'), findsOneWidget);

    await t.enterText(field('register-name'), 'Aina');
    await t.enterText(field('register-nickname'), 'Mochi');
    await t.enterText(field('register-email'), 'aina@example.com');
    await t.enterText(field('register-password'), 'lingua2026');
    await t.enterText(field('register-confirm'), 'lingua2027');
    await tapAndSettle(t, find.widgetWithText(FilledButton, 'Create account'));
    expect(find.text('The passwords do not match.'), findsOneWidget);
    await t.enterText(field('register-confirm'), 'lingua2026');

    await tapAndSettle(t, field('register-birth'));
    await tapAndSettle(t, find.text('OK')); // the picker opens at 20 years ago
    await tapAndSettle(t, find.byKey(const ValueKey('register-agree')));
    await tapAndSettle(t, find.widgetWithText(FilledButton, 'Create account'));
    expect(auth.lastSignUp, {
      'email': 'aina@example.com',
      'nickname': 'Mochi',
      'displayName': 'Aina',
    });

    // Step 2: About you, with name and birth date carried over.
    expect(find.text('Step 2 of 7'), findsOneWidget);
    expect(find.text('About you'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));
    expect(find.text('Add your country.'), findsOneWidget);
    // Nobody is asked for their location before they tap.
    expect(phone.asked, 0);
    await tapAndSettle(t, field('about-country'));
    expect(phone.asked, 1);
    expect(find.text('Malaysia'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));

    // Step 3: languages spoken.
    expect(find.text('Languages you speak'), findsOneWidget);
    expect(find.byKey(const ValueKey('language-ko')), findsOneWidget);
    await tapAndSettle(t, find.byKey(const ValueKey('language-en')));
    expect(find.text('Native'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));

    // Step 4: languages to learn; English is offered although it is spoken,
    // and Korean has no practice in Learn.
    expect(find.text('Languages you want to learn'), findsOneWidget);
    expect(find.byKey(const ValueKey('language-en')), findsOneWidget);
    expect(find.byKey(const ValueKey('language-ko')), findsNothing);
    expect(find.byKey(const ValueKey('language-ms')), findsOneWidget);
    await tapAndSettle(t, find.byKey(const ValueKey('language-ja')));
    await tapAndSettle(t, find.text('Intermediate'));
    await tapAndSettle(t, find.text('Continue'));

    // Step 5: goals.
    expect(find.text('Your goals'), findsOneWidget);
    await tapAndSettle(t, find.text('Travel'));
    await tapAndSettle(t, find.text('Fellow learner'));
    await tapAndSettle(t, find.text('Continue'));

    // Step 6: interests, at least 3.
    expect(find.text('Your interests'), findsOneWidget);
    await tapAndSettle(t, find.byKey(const ValueKey('interest-travel')));
    await tapAndSettle(t, find.text('Continue'));
    expect(find.text('Pick at least 3 interests.'), findsOneWidget);
    await tapAndSettle(t, find.byKey(const ValueKey('interest-food')));
    await tapAndSettle(t, find.byKey(const ValueKey('interest-music')));
    await tapAndSettle(t, find.text('Continue'));

    // Step 7: photo (optional) and a summary.
    expect(find.text('Step 7 of 7'), findsOneWidget);
    expect(find.text('Japanese (Intermediate)'), findsOneWidget);
    await tapAndSettle(t, find.text('Finish setup'));

    expect(profiles.savedJson!['country'], 'Malaysia');
    expect(profiles.savedJson!['exchangeType'], 'fellow');
    expect(profiles.savedJson!['learning'], [
      {'languageId': 5, 'level': 'intermediate'},
    ]);

    // Home greets in the language being learned, with the design's tabs and
    // no theme button in a top bar.
    expect(find.text('こんにちは, Aina'), findsOneWidget);
    expect(find.text('Learning Japanese · Intermediate'), findsOneWidget);
    expect(find.byType(LinguaTabBar), findsOneWidget);
    for (final tab in ['Home', 'Match', 'Learn', 'Progress', 'Profile']) {
      expect(find.byKey(ValueKey('tab-$tab')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('theme-toggle')), findsNothing);
    expect(find.byIcon(Icons.dark_mode_outlined), findsNothing);
    expect(find.byIcon(Icons.light_mode_outlined), findsNothing);

    await tapAndSettle(t, find.byKey(const ValueKey('tab-Match')));
    expect(find.text('Find a partner'), findsOneWidget);
    await tapAndSettle(t, find.text('Preference Match'));
    expect(find.text('Start matching'), findsOneWidget);
    await t.pageBack();
    await settle(t);

    // Profile shows what was saved.
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Profile')));
    expect(find.bySemanticsLabel('English\nNative'), findsOneWidget);
    expect(find.bySemanticsLabel('Japanese\nIntermediate'), findsOneWidget);
    expect(find.text('🇲🇾 Malaysia · Joined Dec 2026'), findsOneWidget);

    // Account settings holds the appearance choice.
    await tapAndSettle(t, find.text('Account settings'));
    expect(find.text('Appearance'), findsOneWidget);
    await tapAndSettle(t, find.text('Light'));
    expect(theme.state, ThemeMode.light);
    expect(
      (await SharedPreferences.getInstance()).getString(ThemeCubit.key),
      'light',
    );
  });

  testWidgets('log in: wrong password is explained, right one opens Home', (
    t,
  ) async {
    final auth = FakeAuthRepository()
      ..accounts['aina@example.com'] = 'lingua2026';
    await pumpApp(
      t,
      auth: auth,
      profiles: FakeProfileRepository(profile: completedProfile()),
    );

    await tapAndSettle(t, find.text('I already have an account'));
    await t.enterText(field('login-email'), 'aina@example.com');
    await t.enterText(field('login-password'), 'wrong-password1');
    await tapAndSettle(t, find.widgetWithText(FilledButton, 'Log in'));
    expect(find.text('Email or password is incorrect.'), findsOneWidget);

    await t.enterText(field('login-password'), 'lingua2026');
    await tapAndSettle(t, find.widgetWithText(FilledButton, 'Log in'));
    expect(find.text('こんにちは, Aina'), findsOneWidget);
    expect(find.text('Japanese'), findsOneWidget);
  });

  testWidgets('when email confirmation is on, sign-up asks to check email', (
    t,
  ) async {
    await pumpApp(t, auth: FakeAuthRepository(confirmEmail: true));
    await tapAndSettle(t, find.text('Create account'));
    await t.enterText(field('register-name'), 'Aina');
    await t.enterText(field('register-nickname'), 'Mochi');
    await t.enterText(field('register-email'), 'aina@example.com');
    await t.enterText(field('register-password'), 'lingua2026');
    await t.enterText(field('register-confirm'), 'lingua2026');
    await tapAndSettle(t, field('register-birth'));
    await tapAndSettle(t, find.text('OK'));
    await tapAndSettle(t, find.byKey(const ValueKey('register-agree')));
    await tapAndSettle(t, find.widgetWithText(FilledButton, 'Create account'));

    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining('aina@example.com'), findsOneWidget);
  });

  testWidgets(
    'a saved session with a finished profile opens straight to Home',
    (t) async {
      await pumpApp(
        t,
        auth: FakeAuthRepository(signedInAs: 'user-1'),
        profiles: FakeProfileRepository(profile: completedProfile()),
      );
      expect(find.text('こんにちは, Aina'), findsOneWidget);
    },
  );

  testWidgets('recover a password from login and validate confirmation', (
    t,
  ) async {
    final auth = FakeAuthRepository();
    await pumpApp(t, auth: auth);
    await tapAndSettle(t, find.text('I already have an account'));
    await t.enterText(field('login-email'), 'aina@example.com');
    await tapAndSettle(t, find.text('Forgot password?'));
    await tapAndSettle(t, find.text('Send reset email'));
    expect(auth.resetEmail, 'aina@example.com');
    await t.enterText(find.byType(EditableText).last, '123456');
    await tapAndSettle(t, find.text('Verify'));
    expect(find.text('Reset password'), findsOneWidget);
    await t.enterText(find.byType(EditableText).first, 'Lingua123');
    await tapAndSettle(t, find.text('Save password'));
    expect(auth.updatedPassword, isNull);
    await t.enterText(find.byType(EditableText).last, 'Lingua123');
    await tapAndSettle(t, find.text('Save password'));
    expect(auth.updatedPassword, 'Lingua123');
  });
  testWidgets('a reset link that no longer works says so', (t) async {
    const failure = AuthFailure(AuthFailureKind.unknown, 'Link expired.');
    final auth = FakeAuthRepository();
    await pumpApp(t, auth: auth);
    auth.linkFailure.value = failure;
    await settle(t);
    expect(find.text('Link expired.'), findsOneWidget);
    await tapAndSettle(t, find.text('New link'));
    expect(find.text('Send reset email'), findsOneWidget);

    // Already on that page, so there is nowhere to send them.
    auth.linkFailure.value = failure;
    await settle(t);
    expect(find.text('Link expired.'), findsOneWidget);
    expect(find.text('New link'), findsNothing);
    await t.pump(const Duration(seconds: 11));
    await settle(t);
    expect(find.text('Link expired.'), findsNothing);

    // The link was opened twice and the reset page is already there.
    auth.recovering.value = true;
    await settle(t);
    auth.linkFailure.value = failure;
    await settle(t);
    expect(find.text('Save password'), findsOneWidget);
    expect(find.text('Link expired.'), findsNothing);
  });
  testWidgets('a reset link that fails as the app starts is shown too', (
    t,
  ) async {
    final auth = FakeAuthRepository();
    // Arrives while the first page is being built.
    scheduleMicrotask(
      () => auth.linkFailure.value = const AuthFailure(
        AuthFailureKind.unknown,
        'Link expired.',
      ),
    );
    await pumpApp(t, auth: auth);
    expect(find.text('Link expired.'), findsOneWidget);
  });
  testWidgets('change password from account settings', (t) async {
    final auth = FakeAuthRepository(signedInAs: 'user-1');
    await pumpApp(
      t,
      auth: auth,
      profiles: FakeProfileRepository(profile: completedProfile()),
    );
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Profile')));
    await tapAndSettle(t, find.text('Account settings'));
    await tapAndSettle(t, find.text('Change password'));
    for (var i = 0; i < 3; i++) {
      await t.enterText(
        find.byType(EditableText).at(i),
        i == 0 ? 'OldPass123' : 'Lingua123',
      );
    }
    await tapAndSettle(t, find.text('Save password'));
    expect(auth.updatedPassword, 'Lingua123');
  });
  testWidgets('delete the account from account settings', (t) async {
    final auth = FakeAuthRepository(signedInAs: 'user-1')
      ..accounts['aina@example.com'] = 'lingua2026';
    final profiles = FakeProfileRepository(profile: completedProfile());
    await pumpApp(t, auth: auth, profiles: profiles);
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Profile')));
    await tapAndSettle(t, find.text('Account settings'));
    await tapAndSettle(t, find.text('Delete account'));
    final button = field('delete-account-button');
    final sure = field('delete-account-confirm');
    Future<void> type(String password) => t.enterText(
      find.descendant(
        of: field('delete-account-password'),
        matching: find.byType(EditableText),
      ),
      password,
    );

    // Not without a password, not by accident and not with a wrong password.
    await tapAndSettle(t, button);
    expect(find.text('Enter your password.'), findsOneWidget);
    await type('lingua2026');
    await tapAndSettle(t, button);
    await tapAndSettle(t, find.text('Cancel'));
    await type('wrong');
    await tapAndSettle(t, button);
    await tapAndSettle(t, sure);
    expect(find.text('Email or password is incorrect.'), findsOneWidget);
    expect((profiles.deletions, auth.signOuts), (0, 0));

    // What the API answers is shown, and the member stays logged in.
    profiles.deleteError = const ApiException(
      ApiErrorKind.unknown,
      'This is an admin account.',
    );
    await type('lingua2026');
    await tapAndSettle(t, button);
    await tapAndSettle(t, sure);
    expect(find.text('This is an admin account.'), findsOneWidget);
    expect(auth.signOuts, 0);

    profiles.deleteError = null;
    await tapAndSettle(t, button);
    await tapAndSettle(t, sure);
    expect((profiles.deletions, auth.signOuts), (1, 1));
    expect(find.text('Your account was deleted.'), findsOneWidget);
    expect(find.text('Speak a new language with real people.'), findsOneWidget);
  });
  group('languages to learn', () {
    Future<FakeProfileRepository> openLanguages(
      WidgetTester t, {
      required List<int> speaks,
      required List<int> learning,
    }) async {
      final profiles = FakeProfileRepository(profile: completedProfile());
      await profiles.saveOnboarding(
        OnboardingDraft.fromProfile(profiles.profile!).copyWith(
          speaks: {for (final id in speaks) id: 'native'},
          learning: {for (final id in learning) id: 'beginner'},
        ),
      );
      await pumpApp(
        t,
        auth: FakeAuthRepository(signedInAs: 'user-1'),
        profiles: profiles,
      );
      await tapAndSettle(t, find.byKey(const ValueKey('tab-Profile')));
      await tapAndSettle(t, field('edit-languages'));
      return profiles;
    }

    // The same languages are listed twice: to speak, then to learn.
    Finder chips(String code) => find.byKey(ValueKey('language-$code'));

    testWidgets('one without practice stays until it is removed', (t) async {
      final profiles = await openLanguages(t, speaks: [1], learning: [6, 5]);
      expect(chips('ko'), findsNWidgets(2));
      expect(chips('en'), findsNWidgets(2));
      final note = find.textContaining('Korean has no practice in Learn.');
      expect(note, findsOneWidget);

      await tapAndSettle(t, chips('ko').last);
      expect(chips('ko'), findsOneWidget);
      expect(note, findsNothing);
      await tapAndSettle(t, find.text('Save changes'));
      expect(profiles.savedJson!['learning'], [
        {'languageId': 5, 'level': 'beginner'},
      ]);
    });

    testWidgets('a language they speak can be learned too', (t) async {
      final profiles = await openLanguages(t, speaks: [1, 2], learning: [5]);
      Map<String, Object> skill(int id, String level) => {
        'languageId': id,
        'level': level,
      };

      // It starts at the highest level, which opens every lesson below it. A
      // new language starts at the lowest.
      await tapAndSettle(t, chips('ms').last);
      expect(find.text('My Malay level'), findsOneWidget);
      expect(find.text('Malay level to practise'), findsOneWidget);
      await tapAndSettle(t, find.text('Save changes'));
      expect(profiles.savedJson!['speaks'], [
        skill(1, 'native'),
        skill(2, 'native'),
      ]);
      expect(profiles.savedJson!['learning'], [
        skill(5, 'beginner'),
        skill(2, 'advanced'),
      ]);

      // Both lists are shown again, and one changes without the other.
      await tapAndSettle(t, field('edit-languages'));
      await tapAndSettle(t, field('level-ms-beginner'));
      await tapAndSettle(t, chips('ms').first);
      await tapAndSettle(t, find.text('Save changes'));
      expect(profiles.savedJson!['speaks'], [skill(1, 'native')]);
      expect(profiles.savedJson!['learning'], [
        skill(5, 'beginner'),
        skill(2, 'beginner'),
      ]);
    });
  });

  testWidgets('Profile opens language preferences and account settings', (
    t,
  ) async {
    await pumpApp(
      t,
      auth: FakeAuthRepository(signedInAs: 'user-1'),
      profiles: FakeProfileRepository(profile: completedProfile()),
    );
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Profile')));

    await tapAndSettle(t, find.bySemanticsLabel('Edit profile photo'));
    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('About you'), findsNothing);
    await tapAndSettle(t, find.byTooltip('Close'));
    await tapAndSettle(t, find.text('Edit profile'));
    await t.enterText(field('about-nickname'), '  ');
    await tapAndSettle(t, find.text('Save changes'));
    expect(find.text('Enter a nickname.'), findsWidgets);
    await t.enterText(field('about-nickname'), '小月');
    await tapAndSettle(t, find.text('Save changes'));
    expect(find.text('Nickname · 小月'), findsOneWidget);
    // The facts end where the levels above them end.
    expect(
      t.getRect(find.text('Mutual exchange')).right,
      t.getRect(find.text('1 hr')).right,
    );
    await tapAndSettle(t, field('edit-languages'));
    expect(find.text('Language preferences'), findsOneWidget);
    expect(find.text('Languages you speak'), findsOneWidget);
    expect(find.text('Your goals'), findsOneWidget);
    // Interests are a part of their own.
    expect(find.text('Your interests'), findsNothing);
    expect(find.text('About you'), findsNothing);
    await tapAndSettle(t, find.text('Save changes'));
    expect(find.text('Languages & goals'), findsOneWidget);

    await tapAndSettle(t, field('edit-interests'));
    expect(find.text('Languages you speak'), findsNothing);
    await tapAndSettle(t, field('interest-anime'));
    await tapAndSettle(t, find.text('Save changes'));
    expect(find.text('Anime'), findsOneWidget);

    await tapAndSettle(t, find.text('Account settings'));
    expect(find.text('Appearance'), findsOneWidget);
    await tapAndSettle(t, find.byTooltip('Back'));
    expect(find.text('Connections'), findsOneWidget);
  });
}

Finder field(String key) => find.byKey(ValueKey(key));

/// The welcome mascot animates forever, so pump a fixed time instead of
/// waiting for the screen to settle.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapAndSettle(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder.first);
  await t.pump();
  await t.tap(finder.first);
  await settle(t);
}
