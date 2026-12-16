import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light, dark or system appearance, chosen in Settings and kept on the device.
class ThemeCubit extends Cubit<ThemeMode> {
  ThemeCubit([super.initial = ThemeMode.dark]);

  static const key = 'lingualink.themeMode';
  // Written by the earlier prototype's dark-mode switch.
  static const legacyKey = 'lingualink.darkMode';

  static Future<ThemeCubit> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(key);
      final mode = ThemeMode.values.where((m) => m.name == stored).firstOrNull;
      if (mode != null) return ThemeCubit(mode);
      final legacy = prefs.getBool(legacyKey);
      if (legacy != null) {
        return ThemeCubit(legacy ? ThemeMode.dark : ThemeMode.light);
      }
    } catch (_) {
      // Fall back to the default if storage is unavailable.
    }
    return ThemeCubit();
  }

  Future<void> select(ThemeMode mode) async {
    emit(mode);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, mode.name);
    } catch (_) {
      // The choice still applies for this session.
    }
  }
}
