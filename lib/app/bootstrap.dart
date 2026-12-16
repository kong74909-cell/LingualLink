import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/app_config.dart';
import '../core/network/api_client.dart';
import '../core/storage/secure_session_storage.dart';
import '../core/theme/lingua_theme.dart';
import '../core/theme/theme_cubit.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/profile/data/profile_repository.dart';
import 'app.dart';

Future<void> runLinguaLink() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = AppConfig.fromEnvironment();
  final theme = await ThemeCubit.load();

  if (!config.isComplete) {
    runApp(SetupNeededApp(missing: config.missing));
    return;
  }

  await Supabase.initialize(
    url: config.supabaseUrl,
    publishableKey: config.supabaseKey,
    authOptions: const FlutterAuthClientOptions(
      localStorage: SecureSessionStorage(),
    ),
  );
  final auth = SupabaseAuthRepository(Supabase.instance.client.auth);
  final api = ApiClient(baseUrl: config.apiBaseUrl, tokens: auth);

  runApp(
    LinguaLinkApp(
      auth: auth,
      profiles: ApiProfileRepository(api),
      theme: theme,
    ),
  );
}

/// Shown instead of the app when it was built without its settings, so a
/// missing setting is obvious rather than a crash or a silent failure.
class SetupNeededApp extends StatelessWidget {
  const SetupNeededApp({super.key, required this.missing});
  final List<String> missing;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildLinguaTheme(Brightness.dark),
    home: Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'LinguaLink needs its settings',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Text('Missing: ${missing.join(', ')}'),
              const SizedBox(height: 12),
              const SelectableText(
                'Copy config/dev.example.json to config/dev.json, fill it in, '
                'then run:\n\n'
                'flutter run --dart-define-from-file=config/dev.json',
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
