import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/session/session_cubit.dart';
import '../features/auth/view/login_page.dart';
import '../features/auth/view/register_page.dart';
import '../features/auth/view/status_pages.dart';
import '../features/auth/view/welcome_page.dart';
import '../features/home/home_shell.dart';
import '../features/onboarding/view/onboarding_page.dart';
import '../features/safety/privacy_page.dart';
import '../features/settings/settings_page.dart';

abstract final class Routes {
  static const splash = '/splash';
  static const welcome = '/welcome';
  static const login = '/login';
  static const register = '/register';
  static const verifyEmail = '/verify-email';
  static const offline = '/offline';
  static const suspended = '/suspended';
  static const onboarding = '/onboarding';
  static const home = '/home';
  static const settings = '/home/settings';
  static const editProfile = '/home/edit-profile';
  static const privacy = '/home/privacy';

  static const signedOutPages = {welcome, login, register, verifyEmail};
}

/// Where the user may be for each session status. Null means "stay".
/// Back from log in or sign up: to the page the user came from, else Welcome.
void leaveAuthPage(BuildContext context) =>
    context.canPop() ? context.pop() : context.go(Routes.welcome);

String? sessionRedirect(SessionStatus status, String location) {
  String? only(String path) => location == path ? null : path;
  return switch (status) {
    SessionStatus.initializing ||
    SessionStatus.loadingProfile => only(Routes.splash),
    SessionStatus.signedOut =>
      Routes.signedOutPages.contains(location) ? null : Routes.welcome,
    SessionStatus.serverUnavailable => only(Routes.offline),
    SessionStatus.suspended => only(Routes.suspended),
    SessionStatus.needsOnboarding => only(Routes.onboarding),
    SessionStatus.ready =>
      location.startsWith(Routes.home) ? null : Routes.home,
  };
}

GoRouter buildRouter(SessionCubit session) => GoRouter(
  initialLocation: Routes.splash,
  refreshListenable: _StreamListenable(session.stream),
  redirect: (context, state) =>
      sessionRedirect(session.state.status, state.matchedLocation),
  routes: [
    GoRoute(path: Routes.splash, builder: (_, _) => const SplashPage()),
    GoRoute(path: Routes.welcome, builder: (_, _) => const WelcomePage()),
    GoRoute(path: Routes.login, builder: (_, _) => const LoginPage()),
    GoRoute(path: Routes.register, builder: (_, _) => const RegisterPage()),
    GoRoute(
      path: Routes.verifyEmail,
      builder: (_, state) =>
          VerifyEmailPage(email: state.uri.queryParameters['email'] ?? ''),
    ),
    GoRoute(path: Routes.offline, builder: (_, _) => const OfflinePage()),
    GoRoute(path: Routes.suspended, builder: (_, _) => const SuspendedPage()),
    GoRoute(path: Routes.onboarding, builder: (_, _) => const OnboardingPage()),
    GoRoute(
      path: Routes.home,
      builder: (_, _) => const HomeShell(),
      routes: [
        GoRoute(path: 'settings', builder: (_, _) => const SettingsPage()),
        GoRoute(path: 'privacy', builder: (_, _) => const PrivacySafetyPage()),
        GoRoute(
          path: 'edit-profile',
          builder: (_, _) => const OnboardingPage(editing: true),
        ),
      ],
    ),
  ],
);

class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<Object?> stream) {
    _subscription = stream.listen((_) => notifyListeners());
  }
  late final StreamSubscription<Object?> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
