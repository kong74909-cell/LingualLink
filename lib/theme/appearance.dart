import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const themePreferenceKey = 'lingualink.darkMode';

class Appearance extends ValueNotifier<bool> {
  Appearance({bool dark = true}) : super(dark);
  static Future<Appearance> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return Appearance(dark: prefs.getBool(themePreferenceKey) ?? true);
    } catch (_) {
      return Appearance();
    }
  }

  Future<void> select(bool dark) async {
    value = dark;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(themePreferenceKey, value);
    } catch (e) {
      debugPrint('Could not save appearance: $e');
    }
  }
}

class AppearanceScope extends InheritedNotifier<Appearance> {
  const AppearanceScope({
    required Appearance controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);
  static Appearance of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearanceScope>()!.notifier!;
}

class ThemeControl extends StatelessWidget {
  const ThemeControl({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final controller = AppearanceScope.of(context);
    final dark = controller.value;
    final icon = Icon(
      dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
      key: ValueKey(dark),
      size: 20,
    );
    if (compact) {
      return Material(
        color: dark ? const Color(0xff22222b) : const Color(0xffe5ebf2),
        shape: const CircleBorder(),
        child: IconButton(
          key: const ValueKey('theme-toggle'),
          tooltip: dark ? 'Switch to light mode' : 'Switch to dark mode',
          onPressed: () => controller.select(!dark),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          color: dark ? const Color(0xffa3e635) : const Color(0xff365e00),
          icon: AnimatedSwitcher(
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 180,
            ),
            child: icon,
          ),
        ),
      );
    }
    return SwitchListTile(
      key: const ValueKey('dark-mode-switch'),
      title: const Text('Dark mode'),
      secondary: Icon(
        dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
      ),
      value: dark,
      onChanged: controller.select,
    );
  }
}

ThemeData appColors(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return ThemeData(
    brightness: brightness,
    fontFamily: 'Inter',
    fontFamilyFallback: const ['NotoJP', 'NotoKR'],
    scaffoldBackgroundColor: dark
        ? const Color(0xff09090b)
        : const Color(0xfff5f7fa),
    colorSchemeSeed: const Color(0xffa3e635),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? const Color(0xff18181f) : Colors.white,
    ),
  );
}

bool isLight(BuildContext context) =>
    Theme.of(context).brightness == Brightness.light;
Color accentText(BuildContext context) =>
    isLight(context) ? const Color(0xff416c00) : const Color(0xffa3e635);

const _fills = <int, int>{
  0xff7e22ce: 0xffe3d1fa,
  0xffa855f7: 0xffdab8ff,
  0xff09090b: 0xfff5f7fa,
  0xff121216: 0xfff0f3f7,
  0xff18181f: 0xffffffff,
  0xff272732: 0xffe4e9f0,
  0xff49242e: 0xffffe2e9,
  0xff20321b: 0xffe2f6c9,
  0xff34234b: 0xffede2ff,
  0xff525260: 0xff8793a4,
  0xff353540: 0xffdfe5ed,
  0xff141b10: 0xffecf8db,
  0xff29381c: 0xffd9f3b4,
  0xff30213f: 0xffeee7fc,
  0xff242139: 0xffe9e6ff,
};
const _letters = <int, int>{
  0xfff4f4f5: 0xff18202c,
  0xffa1a1aa: 0xff505d70,
  0xffffb3c4: 0xffa21944,
  0xffbef264: 0xff386300,
  0xffa3e635: 0xff416c00,
  0xffdebbff: 0xff6b21a8,
  0xffce9fff: 0xff6b21a8,
};
Color lightPaint(int argb, {bool text = false}) {
  final palette = text ? _letters : _fills;
  return Color(palette[argb] ?? argb);
}
