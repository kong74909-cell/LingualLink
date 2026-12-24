import '../features/announcements/announcements_page.dart';
import '../features/auth/view/password_page.dart';
import '../features/chat/friend_chat_page.dart';
import '../features/learn/learn_cubit.dart';
import '../features/profile/view/friends_page.dart';

import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/session/session_cubit.dart';
import '../features/auth/view/login_page.dart';
import '../features/auth/view/register_page.dart';
import '../features/auth/view/status_pages.dart';
import '../features/auth/view/welcome_page.dart';
import '../features/places/places_page.dart';
import '../features/profile/view/profile_editor.dart';
import '../features/home/home_shell.dart';
import '../features/onboarding/view/onboarding_page.dart';
import '../features/safety/privacy_page.dart';
import '../features/safety/suspended_page.dart';
import '../features/settings/delete_account_page.dart';
import '../features/settings/settings_page.dart';

abstract final class Routes {
  static const splash = '/splash';
  static const welcome = '/welcome';
  static const forgot = '/forgot-password';
  static const reset = '/reset-password';
  static const password = '/home/password';
  static const login = '/login';
  static const register = '/register';
  static const verifyEmail = '/verify-email';
  static const offline = '/offline';
  static const suspended = '/suspended';
  static const onboarding = '/onboarding';
  static const home = '/home';
  static const settings = '/home/settings';
  static const deleteAccount = '/home/delete-account';
  static const photo = '/home/profile-photo';
  static const languages = '/home/language-preferences';
  static const interests = '/home/interests';
  static const editProfile = '/home/edit-profile';
  static const friends = '/home/friends';

  /// The chat of a friendship. Pass the [LearnCubit] as `extra`, so words can
  /// be saved from it.
  static String chat(String id) => '$friends/$id';
  static const privacy = '/home/privacy';
  static const places = '/home/places';
  static const announcements = '/home/announcements';

  static const signedOutPages = {welcome, login, register, verifyEmail, forgot};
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
  refreshListenable: Listenable.merge([
    _StreamListenable(session.stream),
    session.recovering,
  ]),
  redirect: (context, state) => session.recovering.value
      ? (state.matchedLocation == Routes.reset ? null : Routes.reset)
      : sessionRedirect(session.state.status, state.matchedLocation),
  routes: [
    GoRoute(path: Routes.splash, builder: (_, _) => const SplashPage()),
    GoRoute(path: Routes.welcome, builder: (_, _) => const WelcomePage()),
    GoRoute(
      path: Routes.forgot,
      builder: (_, state) => PasswordPage(
        PasswordMode.forgot,
        email: state.extra as String? ?? '',
      ),
    ),
    GoRoute(
      path: Routes.reset,
      builder: (_, _) => const PasswordPage(PasswordMode.reset),
    ),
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
        GoRoute(
          path: 'friends',
          builder: (_, state) => FriendsPage(learn: _learn(state)),
          routes: [
            GoRoute(
              path: ':id',
              builder: (_, state) {
                final id = state.pathParameters['id']!;
                return FriendChatPage(
                  key: ValueKey(id),
                  id: id,
                  learn: _learn(state),
                );
              },
            ),
          ],
        ),
        GoRoute(
          path: 'password',
          builder: (_, _) => const PasswordPage(PasswordMode.change),
        ),
        GoRoute(path: 'settings', builder: (_, _) => const SettingsPage()),
        GoRoute(
          path: 'delete-account',
          builder: (_, _) => const DeleteAccountPage(),
        ),
        GoRoute(path: 'privacy', builder: (_, _) => const PrivacySafetyPage()),
        GoRoute(path: 'places', builder: (_, _) => const PlacesPage()),
        GoRoute(
          path: 'announcements',
          builder: (_, _) => const AnnouncementsPage(),
        ),
        GoRoute(
          path: 'edit-profile',
          builder: (_, _) => const ProfileEditor(ProfileSection.details),
        ),
        GoRoute(
          path: 'profile-photo',
          builder: (_, _) => const ProfileEditor(ProfileSection.photo),
        ),
        GoRoute(
          path: 'language-preferences',
          builder: (_, _) => const ProfileEditor(ProfileSection.languages),
        ),
        GoRoute(
          path: 'interests',
          builder: (_, _) => const ProfileEditor(ProfileSection.interests),
        ),
      ],
    ),
  ],
);

LearnCubit? _learn(GoRouterState state) => switch (state.extra) {
  final LearnCubit learn => learn,
  _ => null,
};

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
