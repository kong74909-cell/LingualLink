import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ms.dart';
import 'zh.dart';

/// The languages the app can be shown in, by their own names. This is not
/// about the languages a member speaks or learns.
enum AppLanguage {
  en('English', Locale('en')),
  zh('中文', Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans')),
  ms('Bahasa Melayu', Locale('ms'));

  const AppLanguage(this.label, this.locale);
  final String label;
  final Locale locale;
}

AppLanguage _current = AppLanguage.en;

/// [english] in the app's language. Values go where their name stands:
/// `tr('Report {name}', {'name': name})`.
///
/// Anything without a translation stays as it is, such as missions, nicknames
/// and messages. Names from the database (languages, levels, interests) are
/// kept in English and only translated where they are shown, because the app
/// and the API compare them.
String tr(String english, [Map<String, Object> values = const {}]) {
  final text = switch (_current) {
    AppLanguage.en => english,
    AppLanguage.zh => zh[english] ?? english,
    AppLanguage.ms => ms[english] ?? english,
  };
  return values.isEmpty
      ? text
      : text.replaceAllMapped(
          RegExp(r'\{(\w+)\}'),
          (m) => '${values[m[1]] ?? m[0]}',
        );
}

/// [style] for text in [code]. The bundled font has only a few of the Chinese
/// and Japanese characters, and both languages draw some of them differently,
/// so they use the phone's own font with the right letter shapes.
TextStyle inLanguage(String code, TextStyle style) => switch (code) {
  'zh' => style.copyWith(
    fontFamilyFallback: const [],
    locale: AppLanguage.zh.locale,
  ),
  'ja' => style.copyWith(
    fontFamilyFallback: const [],
    locale: const Locale('ja'),
  ),
  _ => style,
};

/// The app's language: English, until a signed-in member chooses another one
/// in Settings. The choice is kept on this phone for each member, so the pages
/// before login are always in English.
class LanguageCubit extends Cubit<AppLanguage> {
  LanguageCubit([this._prefs]) : super(AppLanguage.en) {
    _current = state;
  }

  final SharedPreferences? _prefs;
  String? _member;

  static String key(String member) => 'lingualink.language.$member';

  /// Someone signed in, or signed out when [member] is null.
  void memberChanged(String? member) {
    if (member == _member) return;
    _member = member;
    final saved = member == null ? null : _prefs?.getString(key(member));
    _show(
      AppLanguage.values.where((l) => l.name == saved).firstOrNull ??
          AppLanguage.en,
    );
  }

  Future<void> select(AppLanguage language) async {
    final member = _member;
    if (member == null) return;
    _show(language);
    try {
      await _prefs?.setString(key(member), language.name);
    } catch (_) {
      // The choice still applies until the app closes.
    }
  }

  void _show(AppLanguage language) {
    _current = language;
    emit(language);
  }
}
