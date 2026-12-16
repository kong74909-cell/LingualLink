import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lingual_link/demo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/Inter.ttf'))).load();
  });
  Future<Store> launch(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const LinguaLink());
    await t.pump();
    return t.element(find.byType(MobileApp)).data;
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
    await t.pump();
  }

  for (final width in [390.0, 412.0, 430.0, 1280.0]) {
    testWidgets('All 20 screens at $width', (t) async {
      final s = await launch(t, Size(width, 840));
      if (width > 600) {
        expect(t.getSize(find.byType(Scaffold)), const Size(412, 892));
        await tap(t, find.text('Admin Mobile App'));
        expect(s.page, PageId.adminLogin);
        await tap(t, find.text('Learner App'));
        expect(s.page, PageId.welcome);
      }
      for (final id in PageId.values) {
        s.go(id);
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        expect(t.takeException(), isNull, reason: id.name);
        if (id == PageId.learn) {
          await tap(t, find.text('My vocabulary'));
          await tap(t, find.text('Reveal').first);
          expect(find.text('osusume · recommendation'), findsOneWidget);
        }
      }
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('Pip, onboarding, quick match, call, mission and summary', (
    t,
  ) async {
    final s = await launch(t, const Size(390, 844));
    Future<void> click(String v) => tap(t, find.text(v).first);
    await click('Annyeong! (안녕)');
    await click('Annyeonghaseyo! (안녕하세요)');
    expect(find.text('Hwaiting! (화이팅)'), findsOneWidget);
    await click('Create account');
    await click('Music');
    await click('Finish setup');
    await click('Match');
    await click('Preference Match');
    await click('Anime');
    await click('Start matching');
    await click('Cancel');
    expect(s.page, PageId.preferences);
    await click('Start matching');
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    await click('Accept');
    await tap(t, find.byTooltip('Mute'));
    expect(s.mutedMic, isTrue);
    await tap(t, find.byTooltip('Camera'));
    expect(s.camera, isFalse);
    await click('Now: Japanese');
    await click('Open');
    await click('Ask for the bill');
    await click('Return to call');
    expect(s.saved.contains(food.first), isFalse);
    await click('注文 chūmon · order');
    expect(s.saved.contains(food.first), isTrue);
    await tap(t, find.byTooltip('Safety'));
    await click('Report');
    await click('Submit report');
    expect(s.reports.first.priority, 'High');
    await tap(t, find.byTooltip('End call'));
    await tap(t, find.byTooltip('5 stars'));
    expect(s.rating, 5);
    await click('Done');
    expect(s.page, PageId.home);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Mobile admin workflow', (t) async {
    final s = await launch(t, const Size(390, 844));
    Future<void> click(String v) => tap(t, find.text(v).first);
    await click('Admin Mode');
    await click('Fill demo credentials');
    await click('Sign In');
    await click('Users');
    await click('Add User');
    await t.enterText(find.byType(TextFormField).first, 'Sol');
    await t.enterText(find.byType(TextFormField).at(1), 'sol@example.org');
    await click('Save user');
    await click('Suspend');
    expect(s.members.first.suspended, isTrue);
    await click('Activate');
    await click('Missions');
    await click('Create New Mission');
    await t.enterText(find.byType(TextFormField).first, 'At school');
    await click('Create draft');
    await tap(t, find.byType(Switch).first);
    expect(s.live.first.title, 'At school');
    await click('Reports');
    await click('Unwanted messages');
    await click('Resolve');
    expect(s.reports.length, 2);
    await tap(t, find.byTooltip('Settings'));
    await click('Auto-Matching');
    await click('Save');
    expect(s.settings['Auto-Matching'], isFalse);
  });
  testWidgets('Login, invitations, profile settings and the admin switch', (
    t,
  ) async {
    final s = await launch(t, const Size(412, 892));
    Future<void> click(String name) => tap(t, find.text(name).first);
    await click('I already have an account');
    await click('Log in');
    await click('Profile');
    await click('Invite');
    expect(s.invites, contains('Haruto'));
    await click('Language preferences');
    await click('Korean');
    await click('Intermediate');
    await click('Finish setup');
    expect(s.language, 'Korean');
    await click('Privacy & safety');
    await click('Show my profile to other learners');
    expect(s.discoverable, isFalse);
    await tap(t, find.byTooltip('Close'));
    await click('Account settings');
    await t.enterText(find.byType(TextFormField), 'Lin');
    await click('Save');
    expect(s.name, 'Lin');
    await click('Switch to Admin App');
    expect(s.page, PageId.adminLogin);
    await click('Switch to Learner App');
    expect(s.page, PageId.login);
  });
  testWidgets('Touch tracking, declined and expired partner offers', (t) async {
    final s = await launch(t, const Size(430, 892));
    final finger = await t.startGesture(const Offset(50, 100));
    await t.pump();
    expect(s.pointer.value, const Offset(50, 100));
    await finger.moveTo(const Offset(220, 100));
    await t.pump();
    expect(s.pointer.value, const Offset(220, 100));
    await finger.up();
    s.go(PageId.home);
    await t.pump();
    Future<void> click(String v) => tap(t, find.text(v).first);
    await click('Quick Match');
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    await click('Decline');
    expect(s.page, PageId.home);
    await click('Quick Match');
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    await t.pump(const Duration(seconds: 24));
    await t.pump();
    expect(s.page, PageId.home);
    await t.pumpWidget(const SizedBox());
  });
  for (final size in [
    const Size(390, 844),
    const Size(412, 892),
    const Size(430, 892),
  ]) {
    testWidgets('Welcome fits and centers the badge at $size', (t) async {
      t.view.padding = FakeViewPadding(top: 47, bottom: 34);
      addTearDown(t.view.resetPadding);
      await launch(t, size);
      expect(t.getCenter(find.text('Hello')).dx, closeTo(size.width / 2, 0.5));
      final bubble = t.getRect(
        find
            .ancestor(
              of: find.text('Annyeong! (안녕)'),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(bubble.right, lessThanOrEqualTo(size.width - 16));
      expect(
        t
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .maxScrollExtent,
        0,
      );
      expect(
        t.getBottomLeft(find.text('I already have an account')).dy,
        lessThan(size.height - 34),
      );
      await t.pumpWidget(const SizedBox());
    });
  }
  for (final size in [const Size(390, 844), const Size(1440, 1100)]) {
    testWidgets('Nine gaze zones and release at $size', (t) async {
      final s = await launch(t, size);
      final r = t.getRect(find.byType(MobileApp));
      for (int i = 0; i < 9; i++) {
        final x = i % 3, y = i ~/ 3;
        final finger = await t.startGesture(
          r.topLeft + Offset((x + .5) * r.width / 3, (y + .5) * r.height / 3),
        );
        await t.pump();
        expect(s.gazeDirection, Offset(x - 1.0, y - 1.0));
        await finger.up();
        expect(s.gazeDirection, Offset.zero);
      }
    });
  }
}

