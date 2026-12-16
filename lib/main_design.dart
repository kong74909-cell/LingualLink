import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'theme/appearance.dart';

/// The earlier clickable Figma prototype, kept as a design reference while
/// the screens are rebuilt. Run it with:
///
///   flutter run -t lib/main_design.dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final book = await Book.load();
  runApp(
    LinkApp(
      book,
      appearance: await Appearance.load(),
      initial: Uri.base.queryParameters['screen'],
    ),
  );
}
