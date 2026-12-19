import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'safety_fakes.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<FakeSafetyRepository> openPrivacy(
    WidgetTester t,
    List<BlockedPerson> blocked,
  ) async {
    final safety = FakeSafetyRepository(blocked: blocked);
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepositoryProvider<SafetyRepository>.value(
        value: safety,
        child: LinguaLinkApp(
          auth: FakeAuthRepository(signedInAs: 'user-1'),
          profiles: FakeProfileRepository(profile: completedProfile()),
          theme: ThemeCubit(),
          language: LanguageCubit(),
        ),
      ),
    );
    await settle(t);
    await tapAndSettle(t, find.byKey(const ValueKey('tab-Profile')));
    await tapAndSettle(t, find.text('Privacy & safety'));
    return safety;
  }

  testWidgets('Privacy & safety lists blocked people and unblocks them', (
    t,
  ) async {
    final safety = await openPrivacy(t, [
      BlockedPerson(
        id: 'block-1',
        displayName: 'Kenji',
        blockedAt: DateTime(2026, 12, 17),
      ),
    ]);
    expect(find.text('Blocked people'), findsOneWidget);
    expect(find.text('Kenji'), findsOneWidget);
    expect(find.text('Blocked 17 Dec 2026'), findsOneWidget);
    expect(find.textContaining('video are never stored'), findsOneWidget);
    expect(find.textContaining('deleted once delivered'), findsOneWidget);

    await tapAndSettle(t, find.text('Unblock'));
    expect(find.text('Unblock Kenji?'), findsOneWidget);
    await tapAndSettle(t, find.text('Cancel'));
    expect(safety.unblocked, isEmpty);

    await tapAndSettle(t, find.text('Unblock'));
    await tapAndSettle(t, find.widgetWithText(TextButton, 'Unblock').last);
    expect(safety.unblocked, ['block-1']);
    expect(find.text("You haven't blocked anyone."), findsOneWidget);
    expect(find.text('Kenji is unblocked.'), findsOneWidget);

    await tapAndSettle(t, find.byTooltip('Back'));
    expect(find.text('Connections'), findsOneWidget);
  });

  testWidgets('Privacy & safety shows the guidelines', (t) async {
    await openPrivacy(t, const []);
    expect(find.text("You haven't blocked anyone."), findsOneWidget);
    await tapAndSettle(t, find.text('Community guidelines'));
    expect(find.textContaining('respect', findRichText: true), findsWidgets);
  });
}
