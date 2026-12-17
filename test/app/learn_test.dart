import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/learn/catalog.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'match_test.dart' show TestMatch;

class _Library extends Fake implements LearnRepository {
  bool fail = false;
  final data = <String, dynamic>{
    'words': <LibraryData>[],
    'done': <String>[],
    'notes': <String, String>{},
  };
  @override
  Future<LibraryData> load() async => data;
  @override
  Future<LibraryData> update(LibraryData event) async {
    if (fail) throw const ApiException(ApiErrorKind.network, 'Offline');
    switch (event['type']) {
      case 'save':
        data['words'].add(event);
      case 'note':
        data['notes'][event['mission']] = event['text'];
      case 'objective':
        data['done'].add("${event['mission']}:${event['index']}");
    }
    return data;
  }
}

void main() {
  test('every learning language supplies a full deck for every mission', () {
    for (final code in 'en ms zh ta ja ko es fr de id th vi ar hi it pt'.split(
      ' ',
    )) {
      for (final lesson in lessons) {
        final words = wordsFor(lesson, code, code == 'en' ? 'ms' : 'en');
        expect(words.length, 4);
        expect(
          words.every((w) => w.term.isNotEmpty && w.meaning.isNotEmpty),
          true,
        );
      }
    }
  });
  test(
    'failed writes can be retried and loaded by a fresh controller',
    () async {
      final repo = _Library()..fail = true;
      final book = LearnCubit(repo, completedProfile());
      await book.sync();
      expect(
        await book.save(
          'ja',
          wordsFor(lessons.first, 'ja', 'en').first,
          'Food',
        ),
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
      final repo = _Library();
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
          ),
        ),
      );
      await settle(t);
      await tapAndSettle(t, find.byKey(const ValueKey('tab-Learn')));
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
      await tapAndSettle(t, find.text('My vocabulary'));
      await tapAndSettle(t, find.text('Reveal'));
      expect(find.text('order'), findsOneWidget);
      await tapAndSettle(t, find.text('Hide'));
      expect(find.text('order'), findsNothing);
    },
  );
}
