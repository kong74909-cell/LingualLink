import 'dart:async';
import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/network/api_client.dart';

/// A message between two friends, as the API sends it.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.mine,
    required this.at,
    this.text,
    this.clientId,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    id: j['id'] as int,
    mine: j['mine'] as bool,
    at: DateTime.parse(j['at'] as String).toLocal(),
    text: j['text'] as String?,
    clientId: j['clientId'] as String?,
  );

  final int id;
  final bool mine;
  final DateTime at;

  /// Null when the server can no longer decrypt the message.
  final String? text;

  /// The name this phone gave the message; only for the member's own.
  final String? clientId;
}

/// A chat when it opens: its newest messages and who the friend is.
class OpenChat {
  const OpenChat({
    required this.messages,
    required this.more,
    required this.name,
    required this.nickname,
    this.avatarUrl,
    this.sessionId,
  });

  final List<ChatMessage> messages;

  /// There are older messages.
  final bool more;
  final String name, nickname;
  final String? avatarUrl;

  /// The last call with this friend, which reports and blocks refer to.
  final String? sessionId;
}

List<ChatMessage> _messages(dynamic page) => [
  for (final m in (page as Map)['messages'] as List)
    ChatMessage.fromJson(m as Map<String, dynamic>),
];

/// Chats with friends. A chat is named by the id of the friendship.
class FriendChatRepository {
  FriendChatRepository(this._api);
  final ApiClient _api;

  Future<OpenChat> open(String id) async {
    final page = await _api.get('friends/$id/messages') as Map<String, dynamic>;
    final friend = page['friend'] as Map<String, dynamic>;
    return OpenChat(
      messages: _messages(page),
      more: page['more'] as bool,
      name: friend['name'] as String,
      nickname: friend['nickname'] as String,
      avatarUrl: friend['avatarUrl'] as String?,
      sessionId: page['sessionId'] as String?,
    );
  }

  Future<({List<ChatMessage> messages, bool more})> older(
    String id,
    int before,
  ) async {
    final page = await _api.get('friends/$id/messages?before=$before') as Map;
    return (messages: _messages(page), more: page['more'] as bool);
  }

  /// Messages after [after], which is the last one on the screen: everything
  /// up to it counts as read. Waits up to 20 seconds for one to arrive, unless
  /// [wait] is false.
  Future<List<ChatMessage>> follow(
    String id,
    int after, {
    bool wait = true,
  }) async => _messages(
    await _api.get('friends/$id/messages?after=$after${wait ? '' : '&wait=0'}'),
  );

  /// Sends [text]. The same [clientId] is saved only once, however often it
  /// is sent.
  Future<ChatMessage> send(String id, String text, String clientId) async =>
      ChatMessage.fromJson(
        await _api.post('friends/$id/messages', {
          'text': text,
          'clientId': clientId,
        }) as Map<String, dynamic>,
      );

  Future<int> unread() async =>
      ((await _api.get('friends/unread')) as Map)['unread'] as int;
}

final _random = Random.secure();

/// A random id (UUID version 4) for a new message.
String newMessageId() {
  final hex = [
    for (var i = 0; i < 32; i++)
      switch (i) {
        12 => '4',
        16 => '89ab'[_random.nextInt(4)],
        _ => _random.nextInt(16).toRadixString(16),
      },
  ].join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}

/// How many messages from friends are unread, for the badges.
class ChatInbox extends Cubit<int> {
  ChatInbox(this._repository) : super(0);
  final FriendChatRepository? _repository;
  final _closed =
      StreamController<({String id, ChatMessage? last})>.broadcast();
  String? _member;

  /// Chats the member just left, with the newest message they saw there.
  Stream<({String id, ChatMessage? last})> get closed => _closed.stream;

  void chatClosed(String id, ChatMessage? last) {
    if (!isClosed) _closed.add((id: id, last: last));
    refresh();
  }

  @override
  Future<void> close() {
    _closed.close();
    return super.close();
  }

  /// Someone signed in, or signed out when [member] is null.
  void memberChanged(String? member) {
    if (member == _member) return;
    _member = member;
    emit(0);
    refresh();
  }

  Future<void> refresh() async {
    final member = _member;
    final repository = _repository;
    if (repository == null || member == null) return;
    try {
      final unread = await repository.unread();
      if (!isClosed && member == _member) emit(unread);
    } on ApiException {
      // The badge keeps what it showed; the next refresh tries again.
    }
  }
}
