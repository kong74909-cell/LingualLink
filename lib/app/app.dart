import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/language/language.dart';
import '../core/storage/offline_store.dart';
import '../core/theme/lingua_theme.dart';
import '../core/theme/theme_cubit.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/session/session_cubit.dart';
import '../features/chat/friend_chat.dart';
import '../features/match/match_controller.dart';
import '../features/notifications/notices.dart';
import '../features/notifications/push_notifications.dart';
import '../features/profile/data/profile_repository.dart';
import '../features/safety/safety_repository.dart';
import '../features/safety/warnings.dart';
import 'router.dart';

class LinguaLinkApp extends StatefulWidget {
  const LinguaLinkApp({
    super.key,
    required this.auth,
    required this.profiles,
    required this.theme,
    required this.language,
    this.push,
  });

  final AuthRepository auth;
  final ProfileRepository profiles;
  final ThemeCubit theme;
  final LanguageCubit language;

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
    store: context.read<OfflineStore?>(),
  )..start();
  late final GoRouter router = buildRouter(session);
  late final inbox = ChatInbox(context.read<FriendChatRepository?>());
  late final notices = Notices(
    context.read<NoticeRepository?>(),
    store: context.read<OfflineStore?>(),
  );
  late final warnings = Warnings(context.read<SafetyRepository?>());
  late final matchPause = MatchPause(context.read<MatchRepository?>());
  late final AppLifecycleListener _lifecycle;
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _subscriptions = <StreamSubscription<Object?>>[];
  String? _registeredUser;

  @override
  void initState() {
    super.initState();
    widget.auth.linkFailure.addListener(_onLinkFailure);
    _onLinkFailure();
    _languageOfMember();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        inbox.refresh();
        notices.refresh();
        warnings.refresh();
      },
    );
    _subscriptions
      ..add(session.stream.listen((_) => _languageOfMember()))
      ..add(session.stream.listen((s) => inbox.memberChanged(s.profile?.id)))
      ..add(session.stream.listen((s) => notices.memberChanged(s.profile)))
      // A message was read, or a request arrived or was answered.
      ..add(inbox.stream.listen((_) => notices.refresh()))
      ..add(
        session.stream.listen(
          // A suspended member has a page of their own.
          (s) => warnings.memberChanged(
            s.status == SessionStatus.ready ? s.profile?.id : null,
          ),
        ),
      )
      ..add(widget.language.stream.listen((_) => _rebuildTexts()));
    final push = widget.push;
    if (push == null) return;
    session.recovering.addListener(_recoveryChanged);
    _subscriptions
      ..add(session.stream.listen(_onSession))
      ..add(push.received.listen(_onReceived))
      ..add(push.opened.listen(_onOpened));
  }

  /// Every member has their own language, and signed-out pages are in English.
  void _languageOfMember() =>
      widget.language.memberChanged(widget.auth.currentUserId);

  /// Texts are looked up while widgets build, so a new language builds every
  /// widget again. Their state stays: open pages, typed text, a running search.
  void _rebuildTexts() {
    if (!mounted) return;
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    context.visitChildElements(rebuild);
  }

  /// Says why a link from an email, or Google, did not log the member in.
  void _onLinkFailure() {
    final failure = widget.auth.linkFailure.value;
    if (failure == null) return;
    widget.auth.linkFailure.value = null;
    // The same link opened twice: the reset page is already there.
    if (session.recovering.value) return;
    // The link may have started the app, before there is a page to show it on.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pages = router.routerDelegate.currentConfiguration;
      // These pages have their own button for a new link.
      final asking =
          pages.isNotEmpty &&
          const {
            Routes.forgot,
            Routes.verifyEmail,
          }.contains(pages.last.matchedLocation);
      final emailLink = failure.kind == AuthFailureKind.unknown;
      _messenger.currentState?.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 10),
          persist: false,
          content: Text(failure.message),
          action: asking || !emailLink || widget.auth.currentUserId != null
              ? null
              : SnackBarAction(
                  label: 'New link',
                  onPressed: () => router.push(Routes.forgot),
                ),
        ),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _recoveryChanged() {
    if (!session.recovering.value && widget.auth.currentUserId != null) {
      _onSession(session.state);
    }
  }

  /// Registers the phone once per signed-in member.
  void _onSession(SessionState state) {
    final push = widget.push!;
    if (state.status == SessionStatus.signedOut) {
      _registeredUser = null;
      push.signedOut();
      return;
    }
    // Recovery temporarily signs in. Keep the notification prompt off the reset form.
    if (session.recovering.value) return;
    final id = state.profile?.id;
    if (id != null && id != _registeredUser) {
      _registeredUser = id;
      push.signedIn();
    }
  }

  // Partner, mission, chat and announcement banners are shown by the tabs
  // (HomeShell).
  void _onReceived(PushMessage message) {
    switch (message.type) {
      case PushType.friendMessage ||
          PushType.friendRequest ||
          PushType.friendAccepted:
        inbox.refresh();
        return;
      case PushType.announcement || PushType.mission:
        notices.refresh();
        return;
      case PushType.warning:
        // The tabs show it, once no call or other page is over them.
        warnings.refresh();
        notices.refresh();
        return;
      case PushType.matchFound:
        return;
      case PushType.report:
        notices.refresh();
      case PushType.account:
        // A suspension or its end: the router shows the right page after it.
        session.refresh();
        notices.refresh();
    }
    _messenger.currentState?.showSnackBar(pushSnackBar(message));
  }

  void _onOpened(PushMessage message) {
    if (message.type == PushType.account) session.refresh();
    notices.refresh();
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    widget.auth.linkFailure.removeListener(_onLinkFailure);
    session.recovering.removeListener(_recoveryChanged);
    router.dispose();
    _lifecycle.dispose();
    inbox.close();
    notices.close();
    warnings.close();
    matchPause.close();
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
        BlocProvider.value(value: inbox),
        BlocProvider.value(value: notices),
        BlocProvider.value(value: warnings),
        BlocProvider.value(value: matchPause),
        BlocProvider.value(value: widget.theme),
        BlocProvider.value(value: widget.language),
        if (widget.push case final push?) BlocProvider.value(value: push),
      ],
      child: Builder(
        builder: (context) {
          final language = context.watch<LanguageCubit>().state;
          final chinese = language == AppLanguage.zh;
          return MaterialApp.router(
            title: 'LinguaLink',
            debugShowCheckedModeBanner: false,
            scaffoldMessengerKey: _messenger,
            theme: buildLinguaTheme(Brightness.light, chinese: chinese),
            darkTheme: buildLinguaTheme(Brightness.dark, chinese: chinese),
            themeMode: context.watch<ThemeCubit>().state,
            // Flutter's own texts, such as the date picker.
            locale: language.locale,
            supportedLocales: [for (final l in AppLanguage.values) l.locale],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            routerConfig: router,
          );
        },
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
              tr(message.title!),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          // An announcement can be long, and its page has the rest.
          if (message.body != null)
            Text(
              tr(message.body!),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
