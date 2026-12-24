import 'package:material_ui/material_ui.dart';

/// LinguaLink colours, taken from the Figma design.
abstract final class Palette {
  static const lime = Color(0xffa3e635);
  static const limeHover = Color(0xffbef264);
  static const ink = Color(0xff09090b);

  // Dark
  static const darkBackground = Color(0xff09090b);
  static const darkSurface = Color(0xff121216);
  static const darkCard = Color(0xff18181f);
  static const darkEdge = Color(0xff272732);
  static const darkText = Color(0xfff4f4f5);
  static const darkMuted = Color(0xffa1a1aa);
  static const darkViolet = Color(0xffa855f7);
  static const darkError = Color(0xffffb3c4);

  // Light
  static const lightBackground = Color(0xfff5f7fa);
  static const lightCard = Color(0xffffffff);
  static const lightEdge = Color(0xffdfe5ed);
  static const lightText = Color(0xff18202c);
  static const lightMuted = Color(0xff505d70);
  static const lightAccentText = Color(0xff416c00);
  static const lightViolet = Color(0xff6b21a8);
  static const lightError = Color(0xffa21944);
}

/// The bundled Japanese font has only a few characters, also used in Chinese.
/// For [chinese] pages the phone's own font draws all of them, so that every
/// character looks the same.
ThemeData buildLinguaTheme(Brightness brightness, {bool chinese = false}) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: Palette.lime,
    onPrimary: Palette.ink,
    secondary: dark ? Palette.darkViolet : Palette.lightViolet,
    onSecondary: Colors.white,
    // Tertiary is the readable accent colour for text and icons.
    tertiary: dark ? Palette.lime : Palette.lightAccentText,
    onTertiary: dark ? Palette.ink : Colors.white,
    error: dark ? Palette.darkError : Palette.lightError,
    onError: dark ? Palette.ink : Colors.white,
    surface: dark ? Palette.darkBackground : Palette.lightBackground,
    onSurface: dark ? Palette.darkText : Palette.lightText,
    onSurfaceVariant: dark ? Palette.darkMuted : Palette.lightMuted,
    surfaceContainerLowest: dark ? Palette.darkBackground : Palette.lightCard,
    surfaceContainerLow: dark ? Palette.darkSurface : Palette.lightCard,
    surfaceContainer: dark ? Palette.darkCard : Palette.lightCard,
    surfaceContainerHigh: dark ? Palette.darkCard : Palette.lightCard,
    surfaceContainerHighest: dark ? Palette.darkEdge : Palette.lightEdge,
    outline: dark ? Palette.darkEdge : Palette.lightEdge,
    outlineVariant: dark ? Palette.darkEdge : Palette.lightEdge,
    inverseSurface: dark ? Palette.darkText : Palette.lightText,
    onInverseSurface: dark ? Palette.ink : Colors.white,
    // The action on a snack bar, which is dark in the light theme.
    inversePrimary: dark ? Palette.lightAccentText : Palette.lime,
  );

  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  // Figma buttons are 20-radius pills.
  const buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(20)),
  );
  const buttonText = TextStyle(
    fontFamily: 'Inter',
    fontSize: 16,
    fontWeight: FontWeight.w700,
  );

  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: 'Inter',
    fontFamilyFallback: chinese ? const [] : const ['NotoJP', 'NotoKR'],
    textTheme: TextTheme(
      // Page titles, e.g. "Welcome back".
      headlineMedium: TextStyle(
        fontSize: 26,
        height: 1.2,
        letterSpacing: -1,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
      // Section titles, e.g. "Connections".
      titleMedium: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
    ),
    scaffoldBackgroundColor: scheme.surface,
    dividerColor: scheme.outline,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(64, 52)),
        shape: const WidgetStatePropertyAll(buttonShape),
        textStyle: const WidgetStatePropertyAll(buttonText),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return scheme.outline;
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.pressed)) {
            return Palette.limeHover;
          }
          return Palette.lime;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? scheme.onSurfaceVariant
              : Palette.ink,
        ),
      ),
    ),
    // The design's dark secondary button: card fill with a thin border.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: buttonShape,
        textStyle: buttonText,
        backgroundColor: dark ? Palette.darkCard : Palette.lightCard,
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: scheme.outline),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.tertiary,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? Palette.darkCard : Palette.lightCard,
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: border(scheme.outline),
      enabledBorder: border(scheme.outline),
      focusedBorder: border(scheme.secondary, 1.6),
      errorBorder: border(scheme.error),
      focusedErrorBorder: border(scheme.error, 1.6),
      errorMaxLines: 3,
    ),
    cardTheme: CardThemeData(
      color: dark ? Palette.darkCard : Palette.lightCard,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outline),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Palette.lime : null,
      ),
      checkColor: const WidgetStatePropertyAll(Palette.ink),
      side: BorderSide(color: scheme.onSurfaceVariant, width: 1.5),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Palette.lime : null,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? Palette.ink : scheme.onSurface,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outline)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? Palette.darkCard : Palette.lightCard,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Palette.lime.withValues(alpha: dark ? .18 : .35),
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: dark ? Palette.darkCard : Palette.lightCard,
      indicatorColor: Palette.lime.withValues(alpha: dark ? .18 : .35),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: Palette.lime,
      linearTrackColor: scheme.outline,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? Palette.darkSurface : Palette.lightCard,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dark ? Palette.darkSurface : Palette.lightCard,
      surfaceTintColor: Colors.transparent,
    ),
  );
}
