import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lingual_link/main.dart';
import 'package:lingual_link/theme/appearance.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Book book;
  setUpAll(() async {
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/Inter.ttf'))).load();
    book = await Book.load();
  });
  testWidgets('Render all Figma frames and validate destinations', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1440, 900);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    expect(book.screens.length, 129);
    await t.pumpWidget(LinkApp(book));
    final s = t.state<StudioState>(find.byType(Studio));
    for (final id in book.screens.keys) {
      s.preview(id);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      for (final layer in s.rows) {
        if (layer.action != null) {
          final dest = layer.action!.first;
          expect(
            book.screens.containsKey(dest) ||
                book.variants.containsKey(dest) ||
                ['BACK', 'CLOSE'].contains(dest),
            true,
            reason: '$id -> $dest',
          );
        }
      }
      expect(t.takeException(), isNull, reason: id);
    }
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Phone screens skip the iPhone status bar mock-up', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(LinkApp(book));
    final s = t.state<StudioState>(find.byType(Studio));
    final phones = [
      for (final e in book.screens.entries)
        if (e.value[1] == 390 &&
            e.value[2] == 844 &&
            (e.value[4] as List).any((r) => r[7] == 'Sensor'))
          e.key,
    ];
    expect(phones.length, 14);
    for (final id in phones) {
      s.preview(id);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(s.rows.any((r) => r.name == 'Sensor'), true, reason: id);
      expect(find.text('9:41'), findsNothing, reason: id);
      expect(find.byType(ThemeControl), findsOneWidget, reason: id);
    }
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Admin sign in, filters, edit and dismiss', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1440, 900);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(LinkApp(book));
    final s = t.state<StudioState>(find.byType(Studio));
    Future<void> click(String name) async {
      final row = s.rows.firstWhere((r) => r.name == name && r.action != null);
      await t.tapAt(row.rect.center);
      await t.pump();
    }

    await click('Fill demo credentials');
    expect(s.rows.any((r) => r.name == 'nadia@lingualink.app'), true);
    await click('Sign In');
    expect(s.id, '73:895');
    await click('Manage Users');
    expect(s.id, '74:1714');
    await click('Tutors');
    await click('All');
    await click('Edit');
    expect(s.id, '76:3197');
    await click('Cancel');
    expect(s.id, '74:1714');
  });
  testWidgets('Learner onboarding and call', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(LinkApp(book));
    final s = t.state<StudioState>(find.byType(Studio));
    Future<void> click(String name) async {
      final row = s.rows.firstWhere((r) => r.name == name && r.action != null);
      await t.tapAt(row.rect.center);
      await t.pump();
    }

    await click('Create account');
    await click('Finish setup');
    await click('Quick Match');
    await t.pump(const Duration(seconds: 3));
    expect(s.id, '23:657');
    await click('✓  Accept');
    expect(s.id, '23:691');
    await click('Stack');
    expect(s.id, '25:729');
    await click('Done');
    expect(s.id, '21:454');
  });
}
