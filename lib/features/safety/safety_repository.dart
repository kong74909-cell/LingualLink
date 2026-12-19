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
}
