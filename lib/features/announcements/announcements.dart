import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/api_client.dart';
import '../../core/storage/offline_store.dart';
import '../profile/data/models.dart';

/// What the admins told every member. Always in English.
class Announcement extends Equatable {
  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    required this.sentAt,
  });

  factory Announcement.fromJson(Map<String, dynamic> j) => Announcement(
    id: j['id'] as String,
    title: j['title'] as String,
    body: j['body'] as String,
    sentAt: DateTime.parse(j['sentAt'] as String),
  );

  final String id, title, body;
  final DateTime sentAt;

  @override
  List<Object?> get props => [id, title, body, sentAt];
}

class AnnouncementRepository {
  AnnouncementRepository(this._api);
  final ApiClient _api;

  /// The newest first, as the API sends them.
  Future<List<dynamic>> load() async =>
      ((await _api.get('announcements')) as Map)['announcements'] as List;
}

class AnnouncementsState extends Equatable {
  const AnnouncementsState({
    this.items = const [],
    this.seen,
    this.loaded = false,
    this.failed = false,
  });

  final List<Announcement> items;

  /// When the newest one was sent that the member has seen. Null until this
  /// is known, and nothing counts as new until then.
  final DateTime? seen;

  /// There is something to show, from the API or from this phone.
  final bool loaded;

  /// The API did not answer the last time.
  final bool failed;

  int get unread => items.where((a) => isAfter(a, seen)).length;
  static bool isAfter(Announcement a, DateTime? seen) =>
      seen != null && a.sentAt.isAfter(seen);

  AnnouncementsState copyWith({
    List<Announcement>? items,
    DateTime? seen,
    bool? loaded,
    bool? failed,
  }) => AnnouncementsState(
    items: items ?? this.items,
    seen: seen ?? this.seen,
    loaded: loaded ?? this.loaded,
    failed: failed ?? this.failed,
  );

  @override
  List<Object?> get props => [items, seen, loaded, failed];
}

/// The announcements of the signed-in member, for the bell on Home and its
/// page. What this phone has seen is kept here, so a new phone shows the
/// older ones as new once.
class Announcements extends Cubit<AnnouncementsState> {
  Announcements(this._repository, {this.store})
    : super(const AnnouncementsState());

  final AnnouncementRepository? _repository;
  final OfflineStore? store;
  String? _member;

  static String seenKey(String member) => 'lingualink.announcements.$member';

  /// Someone signed in, or signed out when [profile] is null.
  Future<void> memberChanged(Profile? profile) async {
    final member = profile?.id;
    if (member == _member) return;
    _member = member;
    emit(const AnnouncementsState());
    if (profile == null || _repository == null) return;

    // Nothing from before they joined is news to them.
    var seen = profile.joinedAt ?? DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      seen =
          DateTime.tryParse(prefs.getString(seenKey(profile.id)) ?? '') ?? seen;
    } catch (_) {
      // Without storage everything since they joined is new.
    }
    final saved = await store?.read(profile.id, OfflineStore.announcements);
    if (isClosed || member != _member) return;
    emit(state.copyWith(seen: seen));
    if (saved != null) _show(saved.data);
    await refresh();
  }

  bool _show(Object? data) {
    try {
      final items = [
        for (final a in data! as List)
          Announcement.fromJson(a as Map<String, dynamic>),
      ];
      emit(state.copyWith(items: items, loaded: true, failed: false));
      return true;
    } catch (_) {
      return false; // Saved by a version that wrote it differently.
    }
  }

  Future<void> refresh() async {
    final member = _member;
    final repository = _repository;
    if (member == null || repository == null) return;
    try {
      final data = await repository.load();
      if (isClosed || member != _member) return;
      if (_show(data)) {
        unawaited(store?.write(member, OfflineStore.announcements, data));
      }
    } on ApiException {
      // What was there stays, and the next refresh tries again.
      if (!isClosed && member == _member) emit(state.copyWith(failed: true));
    }
  }

  /// The member has the page open: nothing on it is new any more.
  Future<void> markSeen() async {
    final member = _member;
    if (member == null || state.unread == 0) return;
    final newest = state.items
        .map((a) => a.sentAt)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    emit(state.copyWith(seen: newest));
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(seenKey(member), newest.toIso8601String());
    } catch (_) {
      // They are new again after the next start.
    }
  }
}
