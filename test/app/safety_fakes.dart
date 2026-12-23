import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';

/// Records reports and blocks instead of calling the API.
class FakeSafetyRepository extends Fake implements SafetyRepository {
  FakeSafetyRepository({List<BlockedPerson> blocked = const []})
    : people = [...blocked];

  /// Only for what asks first; nothing is sent.
  @override
  final ApiClient api = _NoApi();

  final List<BlockedPerson> people;
  final reports = <Map<String, Object?>>[];
  final blockedSessions = <String>[];
  final unblocked = <String>[];

  /// Thrown once by the next report, to test error handling.
  ApiException? nextReportError;

  @override
  Future<void> report({
    required String sessionId,
    required String reason,
    String details = '',
    bool block = false,
  }) async {
    final error = nextReportError;
    if (error != null) {
      nextReportError = null;
      throw error;
    }
    reports.add({
      'sessionId': sessionId,
      'reason': reason,
      'details': details,
      'block': block,
    });
  }

  @override
  Future<void> block(String sessionId) async => blockedSessions.add(sessionId);

  @override
  Future<List<BlockedPerson>> blocks() async => List.of(people);

  /// The suspension of the signed-in member.
  Suspension? suspended;

  @override
  Future<Suspension?> suspension() async => suspended;

  @override
  Future<void> unblock(String id) async {
    unblocked.add(id);
    people.removeWhere((p) => p.id == id);
  }
}

class _NoApi extends Fake implements ApiClient {}
