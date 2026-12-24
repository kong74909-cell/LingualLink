import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/learn/catalog.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:lingual_link/features/onboarding/bloc/onboarding_draft.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'match_test.dart' show TestMatch;

void main() {
  test('missions come from the API, with meanings in the learner\'s own language when it lists the word', () {
    final food = Lesson.fromJson(testCatalog()['missions'][0] as LibraryData);
    expect(food.level, 'Beginner');
    expect(food.goals.length, 3);
    expect(food.deck, false);
    expect(wordsFor(food, 'ja', 'en'), [
      (term: '注文', reading: 'chūmon', meaning: 'order'),
    ]);
    expect(wordsFor(food, 'ja', 'ms').single.meaning, 'pesanan');
    expect(wordsFor(food, 'en', 'ms').single.meaning, 'pesanan');
    // No list in the learner's language: the English meaning.
    expect(wordsFor(food, 'ja', 'sw').single.meaning, 'order');
    expect(wordsFor(food, 'ko', 'en'), isEmpty);
    final deck = Lesson.fromJson(testCatalog()['decks'][0] as LibraryData);
    expect(deck.deck, true);
    expect(deck.goals, isEmpty);
  });
  test('a language is never explained in itself', () async {
    final draft = OnboardingDraft.fromProfile(completedProfile());
    Future<(String, String)> explained(Set<int> speaks) async {
      final profiles = FakeProfileRepository(profile: completedProfile());
      final book = LearnCubit(
        FakeLearnRepository(),
        await profiles.saveOnboarding(
          draft.copyWith(
            speaks: {for (final id in speaks) id: 'native'},
            learning: {2: 'advanced'},
          ),
        ),
      );
      final shown = (book.meanings, book.nativeFor('ms'));
      await book.close();
      return shown;
    }

    // Someone who speaks Malay and learns it: another language they speak, or
    // English.
    expect(await explained({2}), ('en', 'en'));
    expect(await explained({2, 5}), ('ja', 'ja'));
  });
  test(
    'failed writes can be retried and loaded by a fresh controller',
    () async {
      final repo = FakeLearnRepository()..fail = true;
      final book = LearnCubit(repo, completedProfile());
      await book.sync();
      expect(
        await book.save('ja', (
          term: '注文',
          reading: 'chūmon',
          meaning: 'order',
        ), 'Food'),
        false,
      );
      expect(book.error, 'Offline');
      repo.fail = false;
      expect(await book.retry(), true);
      await book.close();
      final fresh = LearnCubit(repo, completedProfile());
      await fresh.sync();
      expect(fresh.saved('ja', '注文'), true);
      await fresh.close();
    },
  );
  testWidgets(
    'Learn connects objectives, notes, saved cards and partner practice',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final repo = FakeLearnRepository();
      final match = TestMatch();
      await t.pumpWidget(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<LearnRepository>.value(value: repo),
            RepositoryProvider<MatchRepository>.value(value: match),
          ],
          child: LinguaLinkApp(
            auth: FakeAuthRepository(signedInAs: 'user-1'),
            profiles: FakeProfileRepository(profile: completedProfile()),
            theme: ThemeCubit(),
            language: LanguageCubit(),
          ),
        ),
      );
      await settle(t);
      await tapAndSettle(t, find.byKey(const ValueKey('tab-Learn')));
      expect(find.text('Speak with a partner'), findsOneWidget);
      // Only the missions of the chosen level are beside its lessons.
      expect(find.text('Planning a Trip'), findsNothing);
      await tapAndSettle(t, find.text('Ordering Food at a Restaurant'));
      await tapAndSettle(t, find.text('Ask for a recommendation'));
      expect(repo.data['done'], ['ja:food:0']);
      await tapAndSettle(t, find.textContaining('chūmon'));
      await tapAndSettle(t, find.text('Add a note'));
      await t.enterText(find.byType(TextFormField), 'Try again');
      await tapAndSettle(t, find.text('Save'));
      expect(repo.data['notes']['ja:food'], 'Try again');
      await tapAndSettle(t, find.text('Practise with a partner'));
      expect(match.sent?['lesson'], 'food');
      expect(match.sent?['languageId'], 5);
      await tapAndSettle(t, find.text('Cancel'));
      await t.pageBack();
      await settle(t);
      await tapAndSettle(t, find.text('Vocabulary'));
      expect(find.text('Restaurant essentials'), findsOneWidget);
      await tapAndSettle(t, find.text('My words (1)'));
      await tapAndSettle(t, find.text('Reveal'));
      expect(find.text('order'), findsOneWidget);
      await tapAndSettle(t, find.text('Hide'));
      expect(find.text('order'), findsNothing);
    },
  );
}
