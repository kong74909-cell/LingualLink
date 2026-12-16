import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lingual_link/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Book book;
  setUpAll(() async {
    book = await Book.load();
  });
  Future<StudioState> launch(
    WidgetTester t,
    String id, {
    bool desktop = false,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = desktop
        ? const Size(1440, 900)
        : const Size(390, 844);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(LinkApp(book, initial: id));
    return t.state<StudioState>(find.byType(Studio));
  }

  Future<void> tap(WidgetTester t, double x, double y) async {
    await t.tapAt(Offset(x, y));
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
  }

  Future<void> close(WidgetTester t) async {
    await t.tap(find.byTooltip('Close').last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
  }

  testWidgets(
    'Home recommendations open matching details and return to library',
    (t) async {
      final s = await launch(t, '21:454');
      await tap(t, 340, 570);
      expect(s.id, '25:828');
      await tap(t, 120, 296);
      expect(s.id, '23:766');
      expect(find.text('Where is the station?'), findsOneWidget);
      await tap(t, 38, 72);
      expect(s.id, '25:828');
      await tap(t, 125, 380);
      expect(find.text('Weekend Plans'), findsOneWidget);
      await tap(t, 38, 72);
      await tap(t, 125, 505);
      expect(find.text('Restaurant essentials'), findsOneWidget);
    },
  );
  testWidgets(
    'Scroll to recent partners and invite without losing the tab bar',
    (t) async {
      final s = await launch(t, '21:454');
      await t.dragFrom(const Offset(180, 646), const Offset(0, -273));
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      await t.tapAt(t.getCenter(find.text('Invite').last));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Invite Kenji'), findsOneWidget);
      await close(t);
      await tap(t, 350, 800);
      expect(s.id, '25:1019');
    },
  );
  testWidgets('Profile panels and language settings return to profile', (
    t,
  ) async {
    final s = await launch(t, '25:1019');
    for (final pair in [
      (512.0, 'Allow invitations'),
      (552.0, 'No blocked users.'),
      (633.0, 'Display name'),
      (320.0, 'Send invitation'),
    ]) {
      await tap(t, 310, pair.$1);
      expect(find.text(pair.$2), findsOneWidget);
      await close(t);
    }
    await tap(t, 120, 593);
    expect(s.id, '21:388');
    await tap(t, 185, 790);
    expect(s.id, '25:1019');
  });
  testWidgets('Call report, mission, rating and block confirmation', (t) async {
    final s = await launch(t, '23:691');
    await tap(t, 340, 788);
    expect(find.text('Report Haruto'), findsOneWidget);
    await close(t);
    await tap(t, 64, 391);
    expect(s.id, '23:766');
    await tap(t, 140, 798);
    expect(s.id, '23:691');
    await tap(t, 195, 782);
    expect(s.id, '25:729');
    await tap(t, 180, 470);
    expect(find.text('Your rating · 4/5'), findsOneWidget);
    await tap(t, 165, 516);
    expect(find.text('Block Haruto?'), findsOneWidget);
    await close(t);
  });
  testWidgets('Admin notifications, sorting and editing the sorted user', (
    t,
  ) async {
    final s = await launch(t, '74:1714', desktop: true);
    await tap(t, 1398, 32);
    expect(find.text('Notifications'), findsOneWidget);
    await close(t);
    await tap(t, 337, 180);
    await tap(t, 337, 180);
    await tap(t, 1220, 251);
    expect(s.id, '76:3968');
    await tap(t, 528, 610);
    expect(s.id, '74:1714');
  });

  testWidgets('Call bookmarks appear in summary and Learn', (t) async {
    final s = await launch(t, '23:691');
    await tap(t, 53, 660);
    await tap(t, 195, 782);
    expect(s.id, '25:729');
    await tap(t, 300, 210);
    expect(find.text('注文 chūmon · order'), findsOneWidget);
    await close(t);
    await tap(t, 252, 610);
    await tap(t, 190, 800);
    expect(s.id, '25:828');
    await tap(t, 289, 77);
    expect(find.text('注文 chūmon · order'), findsOneWidget);
  });
  testWidgets('Repeated choice and mission sheet toggles stay interactive', (
    t,
  ) async {
    final s = await launch(t, '23:569');
    await tap(t, 170, 165);
    await tap(t, 48, 325);
    expect(s.rows.where((l) => l.name == 'Checked=Yes').length, 1);
    s.preview('23:691');
    await t.pump();
    await tap(t, 351, 488);
    expect(find.text('Open'), findsOneWidget);
    await tap(t, 351, 715);
    expect(find.text('Close'), findsOneWidget);
  });
}
