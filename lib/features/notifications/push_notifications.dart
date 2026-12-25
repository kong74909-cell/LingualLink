import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/api_client.dart';

/// The kinds of notification the API sends (backend/src/notifications.js).
abstract final class PushType {
  static const matchFound = 'match_found';
  static const account = 'account';
  static const report = 'report';
  static const mission = 'mission';
  static const friendMessage = 'friend_message';
  static const friendRequest = 'friend_request';
  static const friendAccepted = 'friend_accepted';
  static const announcement = 'announcement';
  static const warning = 'warning';
}

/// A notification, reduced to what the app acts on.
class PushMessage extends Equatable {
  const PushMessage(this.type, {this.title, this.body, this.chat});

  final String type;
  final String? title;
  final String? body;

  /// The chat with a new message.
  final String? chat;

  @override
  List<Object?> get props => [type, title, body, chat];
}

/// The phone's side of Firebase Cloud Messaging. Tests use a fake.
abstract interface class PushChannel {
  /// Asks for permission where Android needs it (13 and later) and says
  /// whether LinguaLink may show notifications.
  Future<bool> requestPermission();
  Future<String?> getToken();
  Stream<String> get tokenRefreshes;

  /// Forgets this phone's token, and with it the topics it joined.
  Future<void> deleteToken();
  Future<void> subscribe(String topic);

  /// Notifications that arrive while the app is open.
  Stream<PushMessage> get received;

  /// Notifications tapped while the app was in the background.
  Stream<PushMessage> get opened;

  /// The notification whose tap started the app, if one did.
  Future<PushMessage?> launchMessage();
}

/// Uses FCM registration tokens, which the API sends to (`message.token`).
/// firebase_messaging 17.2 marks the token calls deprecated in favour of an
/// opt-in registration by installation ID, which is off by default on Android
/// and, once on, disables tokens; the token calls are still the supported
/// default, so this class keeps them.
// ignore_for_file: deprecated_member_use
class FirebasePushChannel implements PushChannel {
  FirebasePushChannel._(this._messaging);
  final FirebaseMessaging _messaging;

  /// Starts Firebase, or returns null when this build has no Firebase
  /// settings (android/app/google-services.json): the app then runs without
  /// notifications.
  static Future<FirebasePushChannel?> start() async {
    try {
      await Firebase.initializeApp();
      return FirebasePushChannel._(FirebaseMessaging.instance);
    } catch (error) {
      debugPrint('Push notifications are off: $error');
      return null;
    }
  }

  static PushMessage _read(RemoteMessage m) => PushMessage(
    m.data['type'] as String? ?? '',
    title: m.notification?.title,
    body: m.notification?.body,
    chat: m.data['chatId'] as String?,
  );

  @override
  Future<bool> requestPermission() async {
    final settings = await _messaging.requestPermission();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  Future<String?> getToken() => _messaging.getToken();

  @override
  Stream<String> get tokenRefreshes => _messaging.onTokenRefresh;

  @override
  Future<void> deleteToken() => _messaging.deleteToken();

  @override
  Future<void> subscribe(String topic) => _messaging.subscribeToTopic(topic);

  @override
  Stream<PushMessage> get received => FirebaseMessaging.onMessage.map(_read);

  @override
  Stream<PushMessage> get opened =>
      FirebaseMessaging.onMessageOpenedApp.map(_read);

  @override
  Future<PushMessage?> launchMessage() async {
    final message = await _messaging.getInitialMessage();
    return message == null ? null : _read(message);
  }
}

/// Tells the API which phone a member is signed in on.
abstract interface class PushRepository {
  Future<void> register(String token);
  Future<void> unregister(String token);
}

class ApiPushRepository implements PushRepository {
  ApiPushRepository(this._api);
  final ApiClient _api;

  static String get _platform =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  @override
  Future<void> register(String token) =>
      _api.put('users/me/push-token', {'token': token, 'platform': _platform});

  @override
  Future<void> unregister(String token) =>
      _api.delete('users/me/push-token', {'token': token});
}

class PushState extends Equatable {
  const PushState({
    this.enabled = true,
    this.blocked = false,
    this.busy = false,
  });

  /// The member's choice in Settings, kept on this phone.
  final bool enabled;

  /// Android does not let LinguaLink show notifications.
  final bool blocked;
  final bool busy;

  bool get on => enabled && !blocked;

  PushState copyWith({bool? enabled, bool? blocked, bool? busy}) => PushState(
    enabled: enabled ?? this.enabled,
    blocked: blocked ?? this.blocked,
    busy: busy ?? this.busy,
  );

  @override
  List<Object?> get props => [enabled, blocked, busy];
}

/// Registers this phone for notifications while someone is signed in, and
/// passes on the notifications the app reacts to.
class PushNotifications extends Cubit<PushState> {
  PushNotifications(this._channel, this._repository, {PushState? initial})
    : super(initial ?? const PushState()) {
    _openedSubscription = _channel.opened.listen(_opened.add);
    _channel.launchMessage().then(
      (message) => _launch = message,
      onError: (Object _) {},
    );
  }

  static const enabledKey = 'lingualink.notifications';

  /// The Firebase topics for new missions and for announcements to every
  /// member (see backend/src/notifications.js).
  static const missionsTopic = 'missions';
  static const announcementsTopic = 'announcements';

  final PushChannel _channel;
  final PushRepository _repository;
  final _opened = StreamController<PushMessage>.broadcast();
  StreamSubscription<PushMessage>? _openedSubscription;
  StreamSubscription<String>? _refreshSubscription;
  PushMessage? _launch;
  String? _token;
  bool _signedIn = false;

  /// Reads the member's choice from the last time the app ran.
  static Future<PushNotifications> load(
    PushChannel channel,
    PushRepository repository,
  ) async {
    var enabled = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled = prefs.getBool(enabledKey) ?? true;
    } catch (_) {
      // Keep the default if storage is unavailable.
    }
    return PushNotifications(
      channel,
      repository,
      initial: PushState(enabled: enabled),
    );
  }

  Stream<PushMessage> get received => _channel.received;
  Stream<PushMessage> get opened => _opened.stream;

  /// The notification that started the app; reading it clears it.
  PushMessage? takeLaunchMessage() {
    final message = _launch;
    _launch = null;
    return message;
  }

  /// Someone signed in, or the app started with a saved session.
  Future<void> signedIn() async {
    _signedIn = true;
    if (state.enabled) await _register();
  }

  /// The session has ended; [unregister] already ran if it could.
  void signedOut() {
    _signedIn = false;
    _token = null;
  }

  Future<void> setEnabled(bool enabled) async {
    emit(state.copyWith(enabled: enabled));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(enabledKey, enabled);
    } catch (_) {
      // The choice still applies until the app closes.
    }
    if (!_signedIn) return;
    if (enabled) {
      await _register();
    } else {
      emit(state.copyWith(busy: true));
      await unregister();
      emit(state.copyWith(busy: false));
    }
  }

  Future<void> _register() async {
    emit(state.copyWith(busy: true));
    try {
      if (!await _channel.requestPermission()) {
        emit(state.copyWith(blocked: true, busy: false));
        return;
      }
      final token = await _channel.getToken();
      if (token != null) {
        await _repository.register(token);
        _token = token;
        await _channel.subscribe(missionsTopic);
        await _channel.subscribe(announcementsTopic);
        _refreshSubscription ??= _channel.tokenRefreshes.listen(_refreshed);
      }
      emit(state.copyWith(blocked: false, busy: false));
    } catch (error) {
      // No notifications this time; the next start tries again.
      debugPrint('Could not register for notifications: $error');
      emit(state.copyWith(busy: false));
    }
  }

  Future<void> _refreshed(String token) async {
    if (_token == null) return;
    _token = token;
    try {
      await _repository.register(token);
    } catch (error) {
      debugPrint('Could not update the notification token: $error');
    }
  }

  /// Stops notifications to this phone. Runs before signing out, while the
  /// session can still reach the API. If the API cannot be reached, the
  /// deleted token is refused by Firebase and the API forgets it then.
  Future<void> unregister() async {
    final token = _token;
    _token = null;
    if (token != null) {
      try {
        await _repository.unregister(token).timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    try {
      await _channel.deleteToken();
    } catch (_) {}
  }

  @override
  Future<void> close() async {
    await _openedSubscription?.cancel();
    await _refreshSubscription?.cancel();
    await _opened.close();
    return super.close();
  }
}
