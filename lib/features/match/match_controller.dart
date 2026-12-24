import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/network/api_client.dart';

typedef Json = Map<String, dynamic>;

class MatchRepository {
  MatchRepository(this.api);
  final ApiClient api;
  Future<Json> join(Json input) async => await api.put('match', input) as Json;
  Future<Json> poll(String ticket, String state, int after) async =>
      await api.get('match/$ticket?since=$state&after=$after') as Json;
  Future<Json> accept(String ticket) async =>
      await api.put('match/$ticket/accept', {}) as Json;
  Future<void> send(String ticket, Json event) async {
    await api.put('match/$ticket/events', event);
  }

  Future<void> leave(String ticket) async {
    await api.delete('match/$ticket');
  }

  /// Whether an admin paused matching, and the message for members.
  Future<Json> status() async => await api.get('match/status') as Json;
}

/// Why nobody can start a match at the moment, or null when everyone can. The
/// API decides; this only lets the Match tab say so before someone tries.
class MatchPause extends Cubit<String?> {
  MatchPause(this._repo) : super(null);
  final MatchRepository? _repo;

  /// How soon a pause that ended is noticed without anyone asking.
  static const every = Duration(seconds: 30);
  Timer? _again;

  void show(String? message) {
    if (isClosed) return;
    _again?.cancel();
    if (message != null) _again = Timer(every, refresh);
    emit(message);
  }

  Future<void> refresh() async {
    final repo = _repo;
    if (repo == null) return;
    try {
      final now = await repo.status();
      show(now['paused'] == true ? now['message'] as String : null);
    } on ApiException {
      // Out of reach: what it said last stays.
      show(state);
    }
  }

  @override
  Future<void> close() {
    _again?.cancel();
    return super.close();
  }
}

class MatchController extends Cubit<Json> {
  MatchController(this.repo, {this.onPause}) : super({'state': 'searching'});
  final MatchRepository repo;

  /// Told what each search shows about a pause: its message, or null.
  final ValueChanged<String?>? onPause;

  /// How long to keep trying when the API can't be reached. It gives up on
  /// an app it hasn't heard from after 35 seconds.
  static const patience = Duration(seconds: 20);

  String? _ticket;
  int _revision = 0;
  Timer? _poll;
  Timer? _clock;
  Timer? _giveUp;
  bool _stopped = false;
  // A peer can join video before the first frame of the call page.
  final _inbox = StreamController<Json>();
  Stream<Json> get events => _inbox.stream;

  Future<void> send(Json event) async {
    if (_stopped || state['state'] != 'confirmed') {
      throw StateError('Conversation ended');
    }
    await repo.send(_ticket!, event);
  }

  Future<void> start(Json input) async {
    try {
      final result = await repo.join(input);
      _ticket = result['ticket'] as String;
      if (_stopped) {
        await _leave();
        return;
      }
      onPause?.call(null);
      _update(result);
    } on ApiException catch (e) {
      if (_stopped || e.code != 'matching_paused') return _fail(e);
      _update({'state': 'paused', 'message': e.message});
    }
  }

  void _update(Json result) {
    if (_stopped) return;
    _giveUp?.cancel();
    _giveUp = null;
    _clock?.cancel();
    if (result['state'] == 'paused') onPause?.call(result['message'] as String);
    final ms = result['remainingMs'] as int?;
    if (ms != null) {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      result = {...result, 'seconds': (ms / 1000).ceil()};
      _clock = Timer.periodic(const Duration(milliseconds: 250), (timer) {
        final seconds = (end.difference(DateTime.now()).inMilliseconds / 1000)
            .ceil()
            .clamp(0, 24);
        if (seconds != state['seconds']) emit({...state, 'seconds': seconds});
        if (seconds == 0) timer.cancel();
      });
    }
    for (final event in (result['events'] as List? ?? const []).cast<Json>()) {
      _inbox.add(event);
    }
    emit(result);
    if ({
      'searching',
      'waiting',
      'confirmed',
      'found',
    }.contains(result['state'])) {
      // An unanswered offer cannot become confirmed. Listen for withdrawal too.
      _poll = Timer(Duration.zero, _listen);
    } else {
      _ticket = null;
      _clock?.cancel();
    }
  }

  Future<void> _listen() => _ask(
    () => repo.poll(
      _ticket!,
      state['state'] as String,
      state['version'] as int? ?? 0,
    ),
  );

  /// Asks the API, and again every second while it can't be reached: it may
  /// be restarting, or the phone may be changing networks. The match itself
  /// is safe meanwhile, and asking twice has the same effect as once.
  Future<void> _ask(Future<Json> Function() request) async {
    final revision = _revision;
    try {
      final next = await request();
      if (revision == _revision) _update(next);
    } on ApiException catch (e) {
      if (_stopped || revision != _revision) return;
      if (!e.isConnectionProblem) return _fail(e);
      _giveUp ??= Timer(patience, () => _fail(e));
      _poll = Timer(const Duration(seconds: 1), () => _ask(request));
    }
  }

  Future<void> accept() async {
    if (_stopped || state['state'] != 'found') return;
    _revision++;
    _poll?.cancel();
    emit({...state, 'state': 'accepting'});
    await _ask(() => repo.accept(_ticket!));
  }

  void _fail(ApiException e) {
    if (_stopped) return;
    emit({'state': 'error', 'message': e.message});
    unawaited(stop());
  }

  Future<void> _leave() async {
    final ticket = _ticket;
    _ticket = null;
    if (ticket == null) return;
    try {
      await repo.leave(ticket);
    } on ApiException catch (_) {
      // The server also expires disconnected clients.
    }
  }

  /// Leaves the search or call. The future completes once the API knows,
  /// which is when it saves a finished call to Progress.
  Future<void> stop() {
    _stopped = true;
    _clock?.cancel();
    _giveUp?.cancel();
    _poll?.cancel();
    return _leave();
  }

  @override
  Future<void> close() {
    unawaited(stop());
    unawaited(_inbox.close());
    return super.close();
  }
}
