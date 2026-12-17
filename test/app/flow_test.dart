import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/core/widgets/brand.dart';
import 'package:lingual_link/features/profile/data/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpApp(
    WidgetTester t, {
    FakeAuthRepository? auth,
    FakeProfileRepository? profiles,
    ThemeCubit? theme,
  }) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      LinguaLinkApp(
        auth: auth ?? FakeAuthRepository(),
        profiles: profiles ?? FakeProfileRepository(),
        theme: theme ?? ThemeCubit(),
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
        displayName: 'Aina',
        dateOfBirth: DateTime(2000, 5, 17),
        onboardingCompleted: false,
      ),
    );
    final theme = ThemeCubit();
    await pumpApp(t, auth: auth, profiles: profiles, theme: theme);

    expect(find.text('Speak a new language with real people.'), findsOneWidget);
    await tapAndSettle(t, find.text('Create account'));
    expect(find.text('Step 1 of 7'), findsOneWidget);

    // Sending the empty form explains every problem.
    await tapAndSettle(t, find.widgetWithText(FilledButton, 'Create account'));
    expect(find.text('Enter your email.'), findsOneWidget);
    expect(find.text('Enter your date of birth.'), findsOneWidget);
    expect(find.text('Tick the box to continue.'), findsOneWidget);

    await t.enterText(field('register-name'), 'Aina');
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
      'displayName': 'Aina',
    });

    // Step 2: About you, with name and birth date carried over.
    expect(find.text('Step 2 of 7'), findsOneWidget);
    expect(find.text('About you'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));
    expect(find.text('Choose your country.'), findsOneWidget);
    await tapAndSettle(t, field('about-country'));
    await t.enterText(find.byType(TextField).last, 'Malay');
    await settle(t);
    await tapAndSettle(t, find.text('Malaysia').last);
    await tapAndSettle(t, find.text('Continue'));

    // Step 3: languages spoken.
    expect(find.text('Languages you speak'), findsOneWidget);
    await tapAndSettle(t, find.byKey(const ValueKey('language-en')));
    expect(find.text('Native'), findsOneWidget);
    await tapAndSettle(t, find.text('Continue'));

    // Step 4: languages to learn; English is no longer offered.
    expect(find.text('Languages you want to learn'), findsOneWidget);
    expect(find.byKey(const ValueKey('language-en')), findsNothing);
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
    expect(find.text('Speaks: English (Native)'), findsOneWidget);
    expect(find.text('Learning: Japanese (Intermediate)'), findsOneWidget);
    expect(find.text('Malaysia · Joined Dec 2026'), findsOneWidget);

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

  testWidgets('Profile opens language preferences and account settings', (
    t,
  ) async {
    await pumpApp(
      t,
      auth: FakeAuthRepository(signedInAs: 'user-1'),
      profiles: FakeProfileRepository(profile: completedProfile()),
    );
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Profile')));

    await tapAndSettle(t, find.text('Language preferences'));
    expect(find.text('Section 1 of 6'), findsOneWidget);
    await tapAndSettle(t, find.byTooltip('Close'));
    expect(find.text('Language preferences'), findsOneWidget);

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
