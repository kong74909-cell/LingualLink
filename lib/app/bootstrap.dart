import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/app_config.dart';
import '../core/language/language.dart';
import '../core/network/api_client.dart';
import '../core/storage/offline_store.dart';
import '../core/storage/secure_session_storage.dart';
import '../core/theme/lingua_theme.dart';
import '../core/theme/theme_cubit.dart';
import '../features/announcements/announcements.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/chat/friend_chat.dart';
import '../features/guide/app_guide.dart';
import '../features/learn/learn_cubit.dart';
import '../features/learn/speech.dart';
import '../features/match/match_controller.dart';
import '../features/notifications/push_notifications.dart';
import '../features/places/places.dart';
import '../features/location/locator.dart';
import '../features/safety/safety_repository.dart';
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
  const resetOpen = 'password_reset_open';
  final prefs = await SharedPreferences.getInstance();
  final auth = SupabaseAuthRepository(
    Supabase.instance.client.auth,
    projectUrl: config.supabaseUrl,
    googleReady: () => googleLoginReady(config.supabaseUrl, config.supabaseKey),
    recovering: prefs.getBool(resetOpen) ?? false,
  );
  // Android may close the app while a new password is being chosen.
  auth.recovering.addListener(
    () => prefs.setBool(resetOpen, auth.recovering.value),
  );
  final api = ApiClient(baseUrl: config.apiBaseUrl, tokens: auth);
  final offline = await SqliteOfflineStore.start();
  final channel = await FirebasePushChannel.start();
  final push = channel == null
      ? null
      : await PushNotifications.load(channel, ApiPushRepository(api));

  runApp(
    MultiRepositoryProvider(
      providers: [
        if (offline != null)
          RepositoryProvider<OfflineStore>.value(value: offline),
        BlocProvider(create: (_) => AppGuide(prefs)),
        RepositoryProvider(create: (_) => LearnRepository(api)),
        RepositoryProvider(create: (_) => MatchRepository(api)),
        RepositoryProvider(create: (_) => SafetyRepository(api)),
        RepositoryProvider(create: (_) => FriendChatRepository(api)),
        RepositoryProvider(create: (_) => AnnouncementRepository(api)),
        RepositoryProvider(create: (_) => PlacesRepository()),
        RepositoryProvider<Locator>(create: (_) => const PhoneLocator()),
        RepositoryProvider<Speech>(create: (_) => PhoneSpeech()),
      ],
      child: LinguaLinkApp(
        auth: auth,
        profiles: ApiProfileRepository(api),
        theme: theme,
        language: LanguageCubit(prefs),
        push: push,
      ),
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
