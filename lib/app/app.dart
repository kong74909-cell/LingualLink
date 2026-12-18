import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/lingua_theme.dart';
import '../core/theme/theme_cubit.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/session/session_cubit.dart';
import '../features/notifications/push_notifications.dart';
import '../features/profile/data/profile_repository.dart';
import 'router.dart';

class LinguaLinkApp extends StatefulWidget {
  const LinguaLinkApp({
    super.key,
    required this.auth,
    required this.profiles,
    required this.theme,
    this.push,
  });

  final AuthRepository auth;
  final ProfileRepository profiles;
  final ThemeCubit theme;

  /// Null when this build has no Firebase settings.
  final PushNotifications? push;

  @override
  State<LinguaLinkApp> createState() => _LinguaLinkAppState();
}

class _LinguaLinkAppState extends State<LinguaLinkApp> {
  late final SessionCubit session = SessionCubit(
    widget.auth,
    widget.profiles,
    beforeSignOut: widget.push?.unregister,
  )..start();
  late final GoRouter router = buildRouter(session);
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _subscriptions = <StreamSubscription<Object?>>[];
  String? _registeredUser;

  @override
  void initState() {
    super.initState();
    final push = widget.push;
    if (push == null) return;
    _subscriptions
      ..add(session.stream.listen(_onSession))
      ..add(push.received.listen(_onReceived))
      ..add(push.opened.listen(_onOpened));
  }

  /// Registers the phone once per signed-in member.
  void _onSession(SessionState state) {
    final push = widget.push!;
    if (state.status == SessionStatus.signedOut) {
      _registeredUser = null;
      push.signedOut();
      return;
    }
    final id = state.profile?.id;
    if (id != null && id != _registeredUser) {
      _registeredUser = id;
      push.signedIn();
    }
  }

  // Partner and mission notifications are handled by the tabs (HomeShell).
  void _onReceived(PushMessage message) {
    switch (message.type) {
      case PushType.matchFound || PushType.mission:
        return;
      case PushType.account:
        // A suspension or its end: reload, and the router shows the right page.
        session.loadProfile();
    }
    _messenger.currentState?.showSnackBar(pushSnackBar(message));
  }

  void _onOpened(PushMessage message) {
    if (message.type == PushType.account) session.loadProfile();
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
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
        if (widget.push case final push?) BlocProvider.value(value: push),
      ],
      child: BlocBuilder<ThemeCubit, ThemeMode>(
        builder: (context, mode) => MaterialApp.router(
          title: 'LinguaLink',
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: _messenger,
          theme: buildLinguaTheme(Brightness.light),
          darkTheme: buildLinguaTheme(Brightness.dark),
          themeMode: mode,
          routerConfig: router,
        ),
      ),
    ),
  );
}

/// A notification shown inside the app while it is open.
SnackBar pushSnackBar(PushMessage message, {SnackBarAction? action}) =>
    SnackBar(
      behavior: SnackBarBehavior.floating,
      // Clear of the raised button of the selected tab.
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      duration: const Duration(seconds: 6),
      // With a button it would otherwise stay until someone closes it.
      persist: false,
      action: action,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (message.title != null)
            Text(
              message.title!,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          if (message.body != null) Text(message.body!),
        ],
      ),
    );
