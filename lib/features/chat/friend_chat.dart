import 'dart:async';
import 'dart:math';

import 'package:equatable/equatable.dart';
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

  Future<FriendNews> news() async {
    final news = await _api.get('friends/unread') as Map;
    return FriendNews(
      messages: news['unread'] as int,
      requests: news['requests'] as int? ?? 0,
      accepted: news['accepted'] as int? ?? 0,
    );
  }
}

/// What the member has not seen or answered yet, for the badges.
class FriendNews extends Equatable {
  const FriendNews({this.messages = 0, this.requests = 0, this.accepted = 0});

  /// Unread messages from friends.
  final int messages;

  /// Friend requests to answer.
  final int requests;

  /// Friend requests of the member that were accepted.
  final int accepted;

  int get total => messages + requests + accepted;

  /// Something arrived since [before].
  bool moreThan(FriendNews before) =>
      messages > before.messages ||
      requests > before.requests ||
      accepted > before.accepted;

  @override
  List<Object?> get props => [messages, requests, accepted];
}

/// What someone is to the member: a friend, someone who asked to be one, or
/// someone the member asked.
enum ContactState { received, friends, sent }

/// Someone in the friends list, as the API sends it.
class Contact {
  const Contact({
    required this.id,
    required this.state,
    required this.nickname,
    this._name,
    this.avatarUrl,
    this.since,
    this.fresh = false,
    this.unread = 0,
    this.last,
  });

  factory Contact.fromJson(Map<String, dynamic> j) {
    DateTime? time(Object? at) =>
        at is String ? DateTime.parse(at).toLocal() : null;
    final last = j['last'] as Map<String, dynamic>?;
    return Contact(
      id: j['id'] as String,
      state: ContactState.values.byName(j['state'] as String),
      nickname: j['nickname'] as String,
      name: j['name'] as String?,
      avatarUrl: j['avatarUrl'] as String?,
      since: time(j['at']),
      fresh: j['new'] == true,
      unread: j['unread'] as int? ?? 0,
      last: last == null
          ? null
          : (
              mine: last['mine'] as bool,
              text: last['text'] as String?,
              at: time(last['at'])!,
            ),
    );
  }

  /// The id of the friendship, also while it is only a request.
  final String id;
  final ContactState state;
  final String nickname;
  final String? _name, avatarUrl;

  /// When they became friends, or the request was sent. Not known for the
  /// ones from before version 1.4.
  final DateTime? since;

  /// They accepted, and the member has not seen that yet.
  final bool fresh;
  final int unread;

  /// The text is null when the server can no longer decrypt it.
  final ({bool mine, String? text, DateTime at})? last;

  /// Only friends see the real name.
  String get name => _name ?? nickname;
  DateTime? get latest => last?.at ?? since;

  Contact accepted() => Contact(
    id: id,
    state: ContactState.friends,
    nickname: nickname,
    since: DateTime.now(),
  );

  /// The chat was open until [message], the last one in it.
  Contact read(ChatMessage message) => Contact(
    id: id,
    state: state,
    nickname: nickname,
    name: _name,
    avatarUrl: avatarUrl,
    since: since,
    last: (mine: message.mine, text: message.text, at: message.at),
  );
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

/// Unread messages and friend requests, for the badges.
class ChatInbox extends Cubit<FriendNews> {
  ChatInbox(this._repository) : super(const FriendNews());
  final FriendChatRepository? _repository;

  /// The friends list as it was last shown, to show it at once next time.
  List<Contact>? contacts;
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
    contacts = null;
    emit(const FriendNews());
    refresh();
  }

  Future<void> refresh() async {
    final member = _member;
    final repository = _repository;
    if (repository == null || member == null) return;
    try {
      final news = await repository.news();
      if (!isClosed && member == _member) emit(news);
    } on ApiException {
      // The badge keeps what it showed; the next refresh tries again.
    }
  }
}
