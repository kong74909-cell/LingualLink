import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lingual_link/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Book book;
  setUpAll(() async {
    book = await Book.load();
  });
  Future<void> launch(WidgetTester t, String id) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(LinkApp(book, initial: id));
    await t.pump();
  }

  testWidgets('Match lifts only during selection and reverses on tab change', (
    t,
  ) async {
    await launch(t, '21:454');
    final bolt = find.byKey(const ValueKey('tab-icon-Match'));
    double size() => t.getSize(bolt).width;
    final center = t.getCenter(bolt);
    expect(size(), 22);
    await t.tapAt(const Offset(117, 795));
    await t.pump();
    await t.pump(const Duration(milliseconds: 70));
    expect(size(), inExclusiveRange(22, 54));
    expect(t.getCenter(bolt).dy, lessThan(center.dy));
    await t.pump(const Duration(milliseconds: 240));
    expect(size(), 54);
    await t.tapAt(const Offset(195, 795));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(size(), inExclusiveRange(22, 54));
    await t.tapAt(const Offset(117, 795));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    await t.tapAt(const Offset(350, 795));
    await t.pump();
    await t.pump(const Duration(milliseconds: 290));
    expect(size(), 22);
    expect(t.getCenter(bolt), center);
    expect(t.state<StudioState>(find.byType(Studio)).id, '25:1019');
  });
  testWidgets(
    'Press shrinks visual content and cancelling restores it without navigation',
    (t) async {
      await launch(t, '21:273');
      final text = find.text('Create account');
      double width() => t.getRect(text).width;
      final original = width();
      final gesture = await t.startGesture(t.getCenter(text));
      await t.pump();
      await t.pump(const Duration(milliseconds: 95));
      expect(width(), lessThan(original));
      await gesture.cancel();
      await t.pump();
      await t.pump(const Duration(milliseconds: 190));
      expect(width(), closeTo(original, .01));
      expect(t.state<StudioState>(find.byType(Studio)).id, '21:273');
    },
  );

  testWidgets('Every selected tab gets the same raised icon', (t) async {
    await launch(t, '21:454');
    const names = ['Home', 'Match', 'Learn', 'Progress', 'Profile'];
    for (final i in [1, 2, 3, 4, 0]) {
      await t.tapAt(Offset(39 + 78.0 * i, 797));
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      final icon = find.byKey(ValueKey('tab-icon-${names[i]}'));
      expect(t.getSize(icon).width, inExclusiveRange(22, 54));
      await t.pump(const Duration(milliseconds: 230));
      for (final (j, name) in names.indexed) {
        final f = find.byKey(ValueKey('tab-icon-$name'));
        expect(t.getSize(f).width, j == i ? 54 : 22);
        expect(t.getCenter(f).dy, j == i ? 775 : 791);
      }
    }
  });
  testWidgets(
    'Interests animate independently and toggle back to the original style',
    (t) async {
      await launch(t, '21:388');
      Color? fill(String name) =>
          t.widget<Material>(find.byKey(ValueKey('interest-$name'))).color;
      const off = Color(0xff272732);
      expect(fill('Travel'), lime);
      expect(fill('Music'), off);
      for (final name in ['Travel', 'Music', 'Travel', 'Music']) {
        final before = fill(name);
        await t.tap(find.text(name));
        await t.pump();
        await t.pump(const Duration(milliseconds: 60));
        expect(fill(name), isNot(anyOf(lime, off)));
        await t.pump(const Duration(milliseconds: 250));
        expect(fill(name), before == lime ? off : lime);
        expect(fill('Food'), lime);
      }
    },
  );
}
