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
  });

  factory AppConfig.fromEnvironment() => const AppConfig(
    supabaseUrl: String.fromEnvironment('SUPABASE_URL'),
    supabaseKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    apiBaseUrl: String.fromEnvironment('API_BASE_URL'),
  );

  final String supabaseUrl;
  final String supabaseKey;
  final String apiBaseUrl;

  List<String> get missing => [
    if (supabaseUrl.isEmpty) 'SUPABASE_URL',
    if (supabaseKey.isEmpty) 'SUPABASE_PUBLISHABLE_KEY',
    if (apiBaseUrl.isEmpty) 'API_BASE_URL',
  ];

  bool get isComplete => missing.isEmpty;
}
