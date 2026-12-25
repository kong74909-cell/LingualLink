import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/learn/speech.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:lingual_link/widgets/figma_pip.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'course_test.dart' show key;
import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'match_test.dart' show TestMatch;

/// The battery and small buttons.
void main() {
  bool moving() => SchedulerBinding.instance.transientCallbackCount > 0;

  /// One wave is 1.7 seconds. Longer than [times] of them.
  Future<void> waves(WidgetTester t, int times) async {
    for (var i = 0; i < times * 18 + 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openApp(WidgetTester t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<LearnRepository>.value(
            value: FakeLearnRepository(),
          ),
          RepositoryProvider<MatchRepository>.value(value: TestMatch()),
          RepositoryProvider<Speech>.value(value: FakeSpeech()),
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
  }

  group('Pip', () {
    Widget pip({
      Offset gaze = Offset.zero,
      bool still = false,
      bool seen = true,
    }) => MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: TickerMode(
          enabled: seen,
          child: Center(
            child: SizedBox.square(dimension: 150, child: FigmaPip(gaze)),
          ),
        ),
      ),
    );

    testWidgets('waves, then rests until it looks somewhere else', (t) async {
      await t.pumpWidget(pip());
      await waves(t, 1);
      expect(moving(), true);
      await waves(t, 2);
      expect(moving(), false);

      await t.pumpWidget(pip(gaze: const Offset(1, 0)));
      await t.pump();
      expect(moving(), true);
      await waves(t, 1);
      expect(moving(), false);
    });

    testWidgets('stops while it is not seen, and greets again', (t) async {
      await t.pumpWidget(pip());
      await waves(t, 1);
      await t.pumpWidget(pip(seen: false));
      await t.pump();
      expect(moving(), false);
      await t.pumpWidget(pip());
      await t.pump();
      expect(moving(), true);
      await waves(t, 3);
      expect(moving(), false);
    });

    testWidgets('never moves with animations off', (t) async {
      await t.pumpWidget(pip(still: true));
      await t.pump();
      expect(moving(), false);
      await t.pumpWidget(pip(still: true, gaze: const Offset(1, 0)));
      await t.pump();
      expect(moving(), false);
      // Turned off in the middle of a wave.
      await t.pumpWidget(pip());
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpWidget(pip(still: true));
      await t.pump();
      expect(moving(), false);
    });
  });

  testWidgets('no tab draws without end', (t) async {
    await openApp(t);
    for (final tab in ['Match', 'Learn', 'Progress', 'Profile', 'Home']) {
      await tapAndSettle(t, key('tab-$tab'));
      if (tab == 'Home') await waves(t, 3);
      expect(moving(), false, reason: tab);
    }
  });

  testWidgets('every button in the tabs is big enough to tap', (t) async {
    final semantics = t.ensureSemantics();
    await openApp(t);
    final small = <String>{};
    void look(String page) {
      final view = Offset.zero & const Size(390, 844);
      void visit(SemanticsNode node, Matrix4 to) {
        final here = to.multiplied(node.transform ?? Matrix4.identity());
        final data = node.getSemanticsData();
        final rect = MatrixUtils.transformRect(here, node.rect);
        // What is cut off by the edge of a list can be scrolled into view.
        final whole =
            rect.top > 0 && rect.bottom < 760 && view.contains(rect.center);
        if (data.hasAction(SemanticsAction.tap) &&
            whole &&
            !data.flagsCollection.isHidden) {
          // Seven days share the width of the phone.
          final day = data.label.contains(' · ') && page == 'Progress';
          if (rect.height < 47.9 || (rect.width < 47.9 && !day)) {
            small.add(
              '$page: ${data.label.replaceAll('\n', ' ')} ${rect.width.round()}x${rect.height.round()}',
            );
          }
        }
        node.visitChildren((child) {
          visit(child, here);
          return true;
        });
      }

      visit(
        t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
        Matrix4.identity(),
      );
    }

    for (final tab in ['Home', 'Match', 'Learn', 'Progress', 'Profile']) {
      await tapAndSettle(t, key('tab-$tab'));
      look(tab);
      for (var i = 0; i < 3; i++) {
        await t.dragFrom(const Offset(8, 600), const Offset(0, -400));
        await settle(t);
        look(tab);
      }
    }
    await tapAndSettle(t, key('tab-Learn'));
    await t.dragFrom(const Offset(8, 200), const Offset(0, 3000));
    await settle(t);
    await tapAndSettle(t, find.text('Vocabulary'));
    look('Vocabulary');
    expect(small, isEmpty);
    semantics.dispose();
  });
}
