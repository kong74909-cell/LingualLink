import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/lingua_theme.dart';
import '../core/theme/theme_cubit.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/session/session_cubit.dart';
import '../features/profile/data/profile_repository.dart';
import 'router.dart';

class LinguaLinkApp extends StatefulWidget {
  const LinguaLinkApp({
    super.key,
    required this.auth,
    required this.profiles,
    required this.theme,
  });

  final AuthRepository auth;
  final ProfileRepository profiles;
  final ThemeCubit theme;

  @override
  State<LinguaLinkApp> createState() => _LinguaLinkAppState();
}

class _LinguaLinkAppState extends State<LinguaLinkApp> {
  late final SessionCubit session = SessionCubit(widget.auth, widget.profiles)
    ..start();
  late final GoRouter router = buildRouter(session);

  @override
  void dispose() {
    router.dispose();
    session.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiRepositoryProvider(
    providers: [
      RepositoryProvider<AuthRepository>.value(value: widget.auth),
      RepositoryProvider<ProfileRepository>.value(value: widget.profiles),
    ],
    child: MultiBlocProvider(
      providers: [
        BlocProvider.value(value: session),
        BlocProvider.value(value: widget.theme),
      ],
      child: BlocBuilder<ThemeCubit, ThemeMode>(
        builder: (context, mode) => MaterialApp.router(
          title: 'LinguaLink',
          debugShowCheckedModeBanner: false,
          theme: buildLinguaTheme(Brightness.light),
          darkTheme: buildLinguaTheme(Brightness.dark),
          themeMode: mode,
          routerConfig: router,
        ),
      ),
    ),
  );
}
