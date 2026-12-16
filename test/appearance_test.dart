import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lingual_link/main.dart';
import 'package:lingual_link/theme/appearance.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Book book;
  setUpAll(() async {
    book = await Book.load();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final id in ['21:388', '74:2384']) {
    testWidgets('Switch appearance and restore saved preference on $id', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = id == '21:388'
          ? const Size(390, 844)
          : const Size(1440, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final prefs = await Appearance.load();
      expect(prefs.value, true);
      await t.pumpWidget(LinkApp(book, initial: id, appearance: prefs));
      final state = t.state<StudioState>(find.byType(Studio));
      final toggle = find.byKey(const ValueKey('theme-toggle'));
      if (id == '21:388') {
        await t.tap(find.text('Music'));
        await t.pump();
      }
      final rows = state.rows;
      await t.tap(toggle);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(Theme.of(state.context).brightness, Brightness.light);
      expect(state.rows, same(rows));
      expect(state.id, id);
      expect((await Appearance.load()).value, false);
      await t.tap(
        id == '74:2384'
            ? find.byKey(const ValueKey('dark-mode-switch'))
            : toggle,
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(Theme.of(state.context).brightness, Brightness.dark);
      expect((await Appearance.load()).value, true);
    });
  }
  testWidgets('Account switch updates the open sheet and the page', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(LinkApp(book, initial: '25:1019'));
    await t.tapAt(const Offset(136, 633));
    await t.pumpAndSettle();
    await t.tap(find.text('Dark mode'));
    await t.pumpAndSettle();
    expect(
      Theme.of(t.element(find.text('Dark mode'))).brightness,
      Brightness.light,
    );
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Switch to dark mode'), findsOneWidget);
  });
}
