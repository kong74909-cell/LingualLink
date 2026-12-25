import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/features/chat/friend_chat.dart';

import 'safety_fakes.dart';

const chatOffline = ApiException(ApiErrorKind.network, "Can't reach us.");
const chatGone = ApiException(
  ApiErrorKind.forbidden,
  'This chat is no longer available. You can only message your friends.',
  code: 'chat_unavailable',
);

/// Plays the API's chat between the member and one friend.
class FakeChats extends Fake implements FriendChatRepository {
  final talk = <ChatMessage>[];
  final sent = <({String text, String id})>[];

  /// Where each request for news started; what came before counts as read.
  final followed = <int>[];
  final _waiting = <Completer<void>>[];

  /// Thrown by every request while set.
  ApiException? down;

  /// Sent messages are saved, but the app never hears that they were.
  bool loseAnswers = false;
  int count = 0, requests = 0, accepted = 0;
  int pageSize = 50;
  String? opened;

  void _check() {
    if (down case final error?) throw error;
  }

  void _news() {
    for (final w in _waiting.toList()) {
      if (!w.isCompleted) w.complete();
    }
    _waiting.clear();
  }

  ChatMessage add(String? text, {bool mine = false, DateTime? at, String? id}) {
    final message = ChatMessage(
      id: talk.length + 1,
      mine: mine,
      at: at ?? DateTime.now(),
      text: text,
      clientId: id,
    );
    talk.add(message);
    _news();
    return message;
  }

  /// Requests that are waiting end with [error].
  void drop(ApiException error) {
    down = error;
    _news();
  }

  @override
  Future<OpenChat> open(String id) async {
    _check();
    opened = id;
    final from = talk.length > pageSize ? talk.length - pageSize : 0;
    return OpenChat(
      messages: talk.sublist(from),
      more: from > 0,
      name: 'Naomi Sato',
      nickname: 'Nao',
      sessionId: 'call-1',
    );
  }

  @override
  Future<({List<ChatMessage> messages, bool more})> older(
    String id,
    int before,
  ) async {
    _check();
    final end = before - 1, from = end > pageSize ? end - pageSize : 0;
    return (messages: talk.sublist(from, end), more: from > 0);
  }

  @override
  Future<List<ChatMessage>> follow(
    String id,
    int after, {
    bool wait = true,
  }) async {
    _check();
    followed.add(after);
    if (talk.length <= after && wait) {
      final wait = Completer<void>();
      _waiting.add(wait);
      await wait.future;
      _check();
    }
    return talk.sublist(after);
  }

  @override
  Future<ChatMessage> send(String id, String text, String clientId) async {
    _check();
    sent.add((text: text, id: clientId));
    final before = talk.where((m) => m.clientId == clientId).firstOrNull;
    final message = before ?? add(text, mine: true, id: clientId);
    if (loseAnswers) throw chatOffline;
    return message;
  }

  @override
  Future<FriendNews> news() async {
    _check();
    return FriendNews(messages: count, requests: requests, accepted: accepted);
  }
}

/// Plays the API's friends list.
class FriendsApi extends Fake implements ApiClient {
  final rows = <Map<String, dynamic>>[];
  final actions = <String>[];

  /// Requests wait for this one while it is set.
  Completer<void>? hold;

  /// Thrown by every request while set.
  ApiException? down;

  /// What the summary of a call hears about the partner.
  Map<String, dynamic> afterCall = {'state': 'none'};

  @override
  Future<dynamic> get(String path) async {
    await hold?.future;
    if (down case final error?) throw error;
    if (path.startsWith('friends/call/')) return afterCall;
    return {
      'contacts': [
        for (final r in rows) {...r},
      ],
    };
  }

  @override
  Future<dynamic> put(String path, Object? body) async {
    await hold?.future;
    if (down case final error?) throw error;
    final action = (body as Map)['action'];
    actions.add('$path $action');
    bool named(Map<String, dynamic> r) => path == 'friends/${r['id']}';
    switch (action) {
      case 'accept':
        rows.firstWhere(named).addAll({'state': 'friends', 'name': 'Mei Lin'});
      case 'seen':
        rows.firstWhere(named).remove('new');
      default:
        rows.removeWhere(named);
    }
  }
}

class FriendsSafety extends FakeSafetyRepository {
  FriendsSafety({super.blocked});
  final _friends = FriendsApi();

  @override
  FriendsApi get api => _friends;
}

Map<String, dynamic> friendRow(
  String id,
  String name,
  String nickname, {
  int unread = 0,
  String? text,
  bool mine = false,
  DateTime? at,
}) => {
  'id': id,
  'state': 'friends',
  'name': name,
  'nickname': nickname,
  'unread': unread,
  if (at != null)
    'last': {'text': text, 'mine': mine, 'at': at.toUtc().toIso8601String()},
};
