import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/api_client.dart';
import '../../core/storage/offline_store.dart';
import '../profile/data/models.dart';

/// The kinds of notice under the bell (backend/src/inbox.js).
enum NoticeType {
  announcement('announcement'),
  mission('mission'),
  report('report'),
  warning('warning'),
  appeal('appeal'),
  restored('restored'),
  friendRequest('friend_request'),
  friendAccepted('friend_accepted'),
  friendMessage('friend_message');

  const NoticeType(this.code);
  final String code;
}

/// Something the member is told, as the API sends it.
class Notice extends Equatable {
  const Notice({
    required this.id,
    required this.type,
    required this.at,
    this.title,
    this.body,
    this.name,
    this.chat,
    this.count = 0,
    this.deck = false,
    this.read = false,
  });

  /// Null for a kind that this version of the app does not know.
  static Notice? fromJson(Map<String, dynamic> j) {
    final type = NoticeType.values.where((t) => t.code == j['type']);
    if (type.isEmpty) return null;
    return Notice(
      id: j['id'] as String,
      type: type.first,
      at: j['at'] as String,
      title: j['title'] as String?,
      body: j['body'] as String?,
      name: j['name'] as String?,
      chat: j['chatId'] as String?,
      count: j['count'] as int? ?? 0,
      deck: j['kind'] == 'deck',
      read: j['read'] == true,
    );
  }

  final String id;
  final NoticeType type;

  /// The time as the API wrote it, which is what it wants back.
  final String at;

  /// What an admin wrote. Always in English.
  final String? title, body;

  /// The friend, or the nickname of someone who wants to be one.
  final String? name;

  /// The chat with unread messages, and how many there are.
  final String? chat;
  final int count;

  /// The new mission is a vocabulary deck.
  final bool deck;

  /// Read somewhere else in the app, whatever the bell has shown.
  final bool read;

  DateTime get time => DateTime.parse(at);

  bool isNew(DateTime? seen) => seen != null && !read && time.isAfter(seen);

  @override
  List<Object?> get props => [
    id,
    type,
    at,
    title,
    body,
    name,
    chat,
    count,
    deck,
    read,
  ];
}

class NoticeRepository {
  NoticeRepository(this._api);
  final ApiClient _api;

  /// `notifications`, the newest first, and `seenAt`, as the API sends them.
  Future<Map<String, dynamic>> load() async =>
      await _api.get('notifications') as Map<String, dynamic>;

  /// The member has seen everything up to [at].
  Future<void> seen(String at) => _api.put('notifications/seen', {'at': at});

  Future<void> dismiss(List<Notice> notices) =>
      _api.post('notifications/dismissals', {
        'items': [
          for (final n in notices) {'id': n.id, 'at': n.at},
        ],
      });
}

class NoticesState extends Equatable {
  const NoticesState({
    this.items = const [],
    this.seen,
    this.loaded = false,
    this.failed = false,
  });

  final List<Notice> items;

  /// Everything up to then has been seen. Null until this is known, and
  /// nothing counts as new until then.
  final DateTime? seen;

  /// There is something to show, from the API or from this phone.
  final bool loaded;

  /// The API did not answer the last time.
  final bool failed;

  int get unread => items.where((n) => n.isNew(seen)).length;

  NoticesState copyWith({
    List<Notice>? items,
    DateTime? seen,
    bool? loaded,
    bool? failed,
  }) => NoticesState(
    items: items ?? this.items,
    seen: seen ?? this.seen,
    loaded: loaded ?? this.loaded,
    failed: failed ?? this.failed,
  );

  @override
  List<Object?> get props => [items, seen, loaded, failed];
}

/// Everything there is to tell the signed-in member, for the bell on Home and
/// its page: news from the admins, friends and new missions.
class Notices extends Cubit<NoticesState> {
  Notices(this._repository, {this.store}) : super(const NoticesState());

  final NoticeRepository? _repository;
  final OfflineStore? store;
  final _opened = StreamController<Notice>.broadcast();
  String? _member;
  Future<void>? _loading;

  /// What was dismissed since the member signed in, with its time: an answer
  /// that was already on its way must not bring it back.
  final _dismissed = <String, DateTime>{};

  /// What the API has not heard about yet.
  final _unsent = <Notice>[];
  String? _unsentSeen;

  /// The name is from when the bell had only announcements, so that an update
  /// of the app does not show the old ones as new.
  static String seenKey(String member) => 'lingualink.announcements.$member';

  /// Notices the member tapped.
  Stream<Notice> get opened => _opened.stream;
  void open(Notice notice) => _opened.add(notice);

  @override
  Future<void> close() {
    _opened.close();
    return super.close();
  }

  /// Someone signed in, or signed out when [profile] is null.
  Future<void> memberChanged(Profile? profile) async {
    final member = profile?.id;
    if (member == _member) return;
    _member = member;
    _loading = null;
    _dismissed.clear();
    _unsent.clear();
    _unsentSeen = null;
    emit(const NoticesState());
    if (profile == null || _repository == null) return;

    // Nothing from before they joined is news to them.
    var seen = profile.joinedAt ?? DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      seen =
          DateTime.tryParse(prefs.getString(seenKey(profile.id)) ?? '') ?? seen;
    } catch (_) {
      // Without storage the API knows what was seen.
    }
    final saved = await store?.read(profile.id, OfflineStore.notices);
    if (isClosed || member != _member) return;
    emit(state.copyWith(seen: seen));
    if (saved != null) _show(saved.data);
    await refresh();
  }

  bool _show(Object? data) {
    try {
      final answer = data! as Map<String, dynamic>;
      final seen = DateTime.tryParse(answer['seenAt'] as String? ?? '');
      final items = [
        for (final j in answer['notifications'] as List)
          if (Notice.fromJson(j as Map<String, dynamic>) case final n?
              when !(_dismissed[n.id]?.isBefore(n.time) == false))
            n,
      ];
      emit(
        state.copyWith(
          items: items,
          // Whichever phone looked last.
          seen: seen != null && seen.isAfter(state.seen!) ? seen : null,
          loaded: true,
          failed: false,
        ),
      );
      return true;
    } catch (_) {
      return false; // Saved by a version that wrote it differently.
    }
  }

  /// Asks the API again. Several calls at once are one request.
  Future<void> refresh() {
    // Signed out, or still reading what this phone knows.
    if (_member == null || state.seen == null) return Future.value();
    if (_loading case final running?) return running;
    late final Future<void> mine;
    mine = _load().whenComplete(() {
      if (identical(_loading, mine)) _loading = null;
    });
    return _loading = mine;
  }

  Future<void> _load() async {
    final member = _member!;
    final repository = _repository!;
    try {
      await _send(repository);
      final data = await repository.load();
      if (isClosed || member != _member) return;
      if (_show(data)) {
        unawaited(store?.write(member, OfflineStore.notices, data));
      }
    } on ApiException {
      // What was there stays, and the next refresh tries again.
      if (!isClosed && member == _member) emit(state.copyWith(failed: true));
    }
  }

  Future<void> _send(NoticeRepository repository) async {
    if (_unsentSeen case final at?) {
      await repository.seen(at);
      if (_unsentSeen == at) _unsentSeen = null;
    }
    while (_unsent.isNotEmpty) {
      // The API takes 100 at a time.
      final some = _unsent.take(100).toList();
      await repository.dismiss(some);
      _unsent.removeWhere(some.contains);
    }
  }

  Future<void> _tell() async {
    try {
      await _send(_repository!);
    } on ApiException {
      // Sent again with the next refresh.
    }
  }

  /// The member has the page open: nothing on it is new any more.
  Future<void> markSeen() async {
    final member = _member;
    if (member == null || state.unread == 0) return;
    final newest = state.items.reduce((a, b) => a.time.isAfter(b.time) ? a : b);
    emit(state.copyWith(seen: newest.time));
    _unsentSeen = newest.at;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(seenKey(member), newest.at);
    } catch (_) {
      // The API still hears about it.
    }
    if (member == _member) await _tell();
  }

  /// Takes [notices] off the page at once, also without a connection.
  Future<void> dismiss(Iterable<Notice> notices) async {
    final gone = notices.toList();
    if (_member == null || _repository == null || gone.isEmpty) return;
    for (final n in gone) {
      _dismissed[n.id] = n.time;
    }
    _unsent.addAll(gone);
    emit(
      state.copyWith(
        items: [
          for (final n in state.items)
            if (!gone.contains(n)) n,
        ],
      ),
    );
    await _tell();
  }
}
