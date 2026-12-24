import 'package:flutter/foundation.dart';

/// Settings passed at build time, for example:
///
///   flutter run --dart-define-from-file=config/dev.json
///
/// None of these are secrets: the Supabase publishable (anon) key is meant to
/// ship inside apps, and Row Level Security protects the data behind it.
class AppConfig {
  const AppConfig({
    required this.supabaseUrl,
    required this.supabaseKey,
    required this.apiBaseUrl,
    this.release = kReleaseMode,
  });

  factory AppConfig.fromEnvironment() => const AppConfig(
    supabaseUrl: String.fromEnvironment('SUPABASE_URL'),
    supabaseKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    apiBaseUrl: String.fromEnvironment('API_BASE_URL'),
  );

  final String supabaseUrl;
  final String supabaseKey;
  final String apiBaseUrl;
  final bool release;

  List<String> get missing => [
    if (supabaseUrl.isEmpty) 'SUPABASE_URL',
    if (supabaseKey.isEmpty) 'SUPABASE_PUBLISHABLE_KEY',
    if (apiBaseUrl.isEmpty)
      'API_BASE_URL'
    // Android refuses plain http in a release, and 10.0.2.2 is only this
    // computer: such an APK could never reach the API.
    else if (release && !apiBaseUrl.startsWith('https://'))
      'API_BASE_URL that starts with https://',
  ];

  bool get isComplete => missing.isEmpty;
}
