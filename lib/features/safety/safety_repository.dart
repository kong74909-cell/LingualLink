import 'package:equatable/equatable.dart';

import '../../core/language/language.dart';
import '../../core/network/api_client.dart';

/// Report reasons. The codes match the API and the admin "Feedback & Reports"
/// design; the labels are what the user picks from.
const reportReasons = <(String, String)>[
  ('harassment', 'Harassment or bullying'),
  ('unwanted_messages', 'Unwanted messages'),
  ('inappropriate', 'Sexual or inappropriate content'),
  ('spam', 'Spam or scam'),
  ('promotion', 'Advertising or off-topic promotion'),
  ('underage', 'Seems to be under 18'),
  ('other', 'Something else'),
];

/// A reason as the member it is about reads it: as in the report form, except
/// for the one that says nothing on its own.
String? reasonForMember(String? reason) {
  if (reason == 'other') return tr('Breaking the community guidelines');
  for (final (code, label) in reportReasons) {
    if (code == reason) return tr(label);
  }
  return null;
}

/// Someone the signed-in user blocked. [id] identifies the block, not the
/// person: the app never sees other users' account ids.
class BlockedPerson {
  const BlockedPerson({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    this.blockedAt,
  });

  factory BlockedPerson.fromJson(Map<String, dynamic> j) => BlockedPerson(
    id: j['id'] as String,
    displayName: j['nickname'] as String? ?? tr('LinguaLink member'),
    avatarUrl: j['avatarUrl'] as String?,
    blockedAt: DateTime.tryParse(j['blockedAt'] as String? ?? '')?.toLocal(),
  );

  final String id, displayName;
  final String? avatarUrl;
  final DateTime? blockedAt;
}

/// Why this account is suspended and what became of the appeal against it.
class Suspension {
  const Suspension({
    this.reason,
    this.since,
    this.endsAt,
    this.canAppeal = false,
    this.appeal,
  });

  factory Suspension.fromJson(Map<String, dynamic> j) => Suspension(
    reason: j['reason'] as String?,
    since: _time(j['since']),
    endsAt: _time(j['endsAt']),
    canAppeal: j['canAppeal'] == true,
    appeal: switch (j['appeal']) {
      final Map<String, dynamic> appeal => Appeal.fromJson(appeal),
      _ => null,
    },
  );

  /// One of the codes in [reportReasons], if a reason was given.
  final String? reason;
  final DateTime? since;

  /// Null if the suspension is permanent.
  final DateTime? endsAt;
  final bool canAppeal;
  final Appeal? appeal;
}

class Appeal {
  const Appeal({
    required this.message,
    required this.sentAt,
    this.rejected = false,
    this.reviewedAt,
    this.reply,
  });

  factory Appeal.fromJson(Map<String, dynamic> j) => Appeal(
    message: j['message'] as String,
    sentAt: _time(j['sentAt'])!,
    rejected: j['status'] == 'rejected',
    reviewedAt: _time(j['reviewedAt']),
    reply: j['reply'] as String?,
  );

  final String message;
  final DateTime sentAt;

  /// An approved appeal ends the suspension, so it is never shown.
  final bool rejected;
  final DateTime? reviewedAt;

  /// What the moderators wrote back.
  final String? reply;
}

/// What an admin told this member about something they did.
class MemberWarning extends Equatable {
  const MemberWarning({
    required this.id,
    required this.reason,
    required this.message,
    required this.sentAt,
  });

  factory MemberWarning.fromJson(Map<String, dynamic> j) => MemberWarning(
    id: j['id'] as String,
    reason: j['reason'] as String,
    message: j['message'] as String,
    sentAt: _time(j['sentAt'])!,
  );

  /// [reason] is one of the codes in [reportReasons].
  final String id, reason, message;
  final DateTime sentAt;

  @override
  List<Object?> get props => [id, reason, message, sentAt];
}

DateTime? _time(Object? value) =>
    DateTime.tryParse(value as String? ?? '')?.toLocal();

/// Reports and blocks always name a call (its session id). The API works out
/// who the other person was.
class SafetyRepository {
  SafetyRepository(this.api);
  final ApiClient api;

  /// Sends a report and, if [block] is true, blocks the partner too.
  Future<void> report({
    required String sessionId,
    required String reason,
    String details = '',
    bool block = false,
  }) async {
    await api.post('safety/reports', {
      'sessionId': sessionId,
      'reason': reason,
      if (details.trim().isNotEmpty) 'details': details.trim(),
      'block': block,
    });
  }

  Future<void> block(String sessionId) async {
    await api.put('safety/blocks', {'sessionId': sessionId});
  }

  Future<List<BlockedPerson>> blocks() async {
    final result = await api.get('safety/blocks') as Map<String, dynamic>;
    return [
      for (final j in result['blocks'] as List)
        BlockedPerson.fromJson(j as Map<String, dynamic>),
    ];
  }

  Future<void> unblock(String id) async {
    await api.delete('safety/blocks/$id');
  }

  /// The suspension this account is under, or null when there is none.
  Future<Suspension?> suspension() async =>
      _suspension(await api.get('users/me/suspension'));

  /// Asks the moderators to look at the suspension again.
  Future<Suspension?> appeal(String message) async => _suspension(
    await api.post('users/me/suspension/appeal', {'message': message}),
  );

  /// Warnings this member has not confirmed yet, the oldest first.
  Future<List<MemberWarning>> warnings() async {
    final result = await api.get('users/me/warnings') as Map<String, dynamic>;
    return [
      for (final j in result['warnings'] as List)
        MemberWarning.fromJson(j as Map<String, dynamic>),
    ];
  }

  /// "I understand".
  Future<void> confirmWarning(String id) async {
    await api.post('users/me/warnings/$id/acknowledgement', null);
  }

  static Suspension? _suspension(Object? body) =>
      switch ((body as Map<String, dynamic>)['suspension']) {
        final Map<String, dynamic> j => Suspension.fromJson(j),
        _ => null,
      };
}
