import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/language/language.dart';
import '../../core/network/api_client.dart';
import '../../core/storage/offline_store.dart';
import '../../core/validation/validators.dart';
import '../profile/data/models.dart';
import 'catalog.dart';
import 'course.dart';
import 'offline_book.dart';

typedef LibraryData = Map<String, dynamic>;

class LearnRepository {
  LearnRepository(this.api);
  final ApiClient api;
  Future<LibraryData> load() async => await api.get('learn') as LibraryData;

  /// Published missions and decks: {missions: [...], decks: [...]}.
  Future<LibraryData> missions() async =>
      await api.get('learn/missions') as LibraryData;

  /// The practice lessons in every course language: {units: [...]}.
  Future<LibraryData> course() async =>
      await api.get('learn/course') as LibraryData;

  /// Saves a change. [day] is the date it was made, when that was earlier
  /// without a connection.
  Future<LibraryData> update(LibraryData change, {String? day}) async =>
      await api.put(
        'learn?offset=${DateTime.now().timeZoneOffset.inMinutes}'
        '${day == null ? '' : '&day=$day'}',
        change,
      ) as LibraryData;
}

class LearnCubit extends Cubit<int> {
  LearnCubit(this.repo, this.profile, {this.store, this.onOnline}) : super(0);
  final LearnRepository? repo;

  /// Null when nothing can be kept on this phone.
  final OfflineStore? store;

  /// Runs when the API has answered.
  final void Function()? onOnline;
  final Profile profile;
  late LanguageSkill target = profile.learning.first;

  /// The language to explain [code] in: the first other one the learner speaks.
  String nativeFor(String code) =>
      profile.speaks.where((s) => s.code != code).firstOrNull?.code ?? 'en';
  List<LibraryData> words = [];
  Set<String> done = {};
  Map<String, int> days = {};
  List<LibraryData> history = [];

  /// Published content, refreshed with every full reload (start, pull to
  /// refresh, retry). Empty until the first load succeeds.
  List<Lesson> missions = [], decks = [];
  bool catalogLoaded = false;
  Lesson? mission(String? id) =>
      missions.where((m) => m.id == id).firstOrNull ?? missions.firstOrNull;

  /// The level being worked on in the chosen language.
  String get level =>
      (hasCourse ? course : null)?.currentLevel(
        lessons,
        target.level,
        target.code,
      ) ??
      target.level;

  /// Missions with an objective left, those of [level] first.
  List<Lesson> get missionsLeft {
    bool here(Lesson m) => m.level.toLowerCase() == level;
    final left = missions.where(
      (m) => count('${target.code}:${m.id}') < m.goals.length,
    );
    return [...left.where(here), ...left.where((m) => !here(m))];
  }

  Future<bool> checkIn() => sync({'type': 'checkin'});

  /// The practice lessons. They rarely change, so they are loaded once and
  /// again on pull to refresh. [courseError] says why they are missing.
  Course? course;
  String? courseError;

  /// Stars by lesson ("ja:food:2"), XP by language, and totals by day.
  Map<String, int> lessons = {}, xp = {};
  Map<String, DayTotals> study = {};

  /// Course words said correctly, by language and unit ("ja:food").
  Map<String, Set<String>> spoken = {};
  bool said(CourseUnit unit, CourseWord word) =>
      spoken['${target.code}:${unit.id}']?.contains(word.term(target.code)) ??
      false;

  /// How many course words of a language were said correctly.
  int saidIn(String code) => spoken.entries
      .where((e) => e.key.startsWith('$code:'))
      .fold(0, (n, e) => n + e.value.length);
  bool get hasCourse => Course.languages.containsKey(target.code);

  static const meaningsKey = 'lingualink.meanings';
  String? _meanings;

  /// The language that meanings are shown in: the learner's choice, or the
  /// first course language they speak.
  String get meanings {
    bool fits(String code) =>
        code != target.code && Course.languages.containsKey(code);
    return [
      ?_meanings,
      for (final s in profile.speaks) s.code,
      'en',
      'ms',
    ].firstWhere(fits);
  }

  Future<void> showMeaningsIn(String code) async {
    _meanings = code;
    emit(state + 1);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(meaningsKey, code);
    } catch (_) {
      // The choice still applies until the app closes.
    }
  }

  Future<void> _loadMeanings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _meanings ??= prefs.getString(meaningsKey);
    } catch (_) {
      // Without storage the profile decides.
    }
  }

  /// Saves a finished lesson. [attempt] stays the same when it is sent again,
  /// so that a lost answer cannot count the lesson twice.
  Future<bool> finish(String lesson, int mistakes, String attempt) => sync({
    'type': 'lesson',
    'lesson': lesson,
    'mistakes': mistakes,
    'attempt': attempt,
  });

  /// Saves words of [unit] that were said correctly. Each counts once, so
  /// sending them again is safe.
  Future<bool> speak(String code, CourseUnit unit, List<CourseWord> words) =>
      sync({
        'type': 'spoken',
        'unit': '$code:${unit.id}',
        'words': [for (final w in words) w.term(code)],
      });

  /// Reloads everything, the lessons included.
  Future<bool> refresh() {
    _courseDue = true;
    return sync();
  }

  bool _courseDue = true;
  Future<void> _loadCourse() async {
    if (!_courseDue) return;
    try {
      final data = await repo!.course();
      course = Course.fromJson(data);
      _keepAnswer(OfflineStore.course, data);
      courseError = null;
      _courseDue = false;
    } on ApiException catch (e) {
      // Missions and saved words work without the lessons.
      courseError = e.message;
    }
  }

  Map<String, String> notes = {};
  bool busy = false, loaded = false;
  String? error;
  LibraryData? _retry;

  void select(LanguageSkill value) {
    target = value;
    emit(state + 1);
  }

  bool saved(String code, String term) =>
      words.any((w) => w['code'] == code && w['term'] == term);
  int count(String key) => done.where((v) => v.startsWith('$key:')).length;
  Future<bool> retry() => sync(_retry);

  // Without a connection ------------------------------------------------------

  /// What the API answered last, before [_queue] is added to it.
  LibraryData? _book;
  List<PendingChange> _queue = [];
  bool _opened = false;
  Timer? _again;
  Future<bool>? _reconnecting;

  /// The API could not be reached: the pages show what this phone saved at
  /// [savedAt], and changes wait here until it can.
  bool offline = false;
  DateTime? savedAt;

  /// How many changes the API has not seen yet.
  int get waiting => _queue.length;

  /// Why a change made offline was refused later, until it has been read.
  String? refused;
  void dismissRefused() {
    refused = null;
    emit(state + 1);
  }

  /// How often to look for the API while it is needed.
  static const patience = Duration(seconds: 20);

  /// How long a reload may hold up the pages when there is something to show.
  /// After that it goes on while the member uses what the phone saved.
  static const slow = Duration(seconds: 10);

  /// Shows what the phone kept, before the API has answered.
  Future<void> _openSaved() async {
    final store = this.store;
    if (store == null || _opened) return;
    _opened = true;
    final [book, lessons, content] = await Future.wait([
      store.read(profile.id, OfflineStore.library),
      store.read(profile.id, OfflineStore.course),
      store.read(profile.id, OfflineStore.missions),
    ]);
    _queue = await store.pending(profile.id);
    if (isClosed || book == null) return;
    try {
      _book = book.data as LibraryData;
      _show();
      if (lessons != null) {
        course = Course.fromJson(lessons.data as LibraryData);
      }
      if (content != null) _showCatalog(content.data as LibraryData);
      savedAt = book.at;
      loaded = true;
    } catch (_) {
      // Saved by a version that wrote it differently: wait for the API.
    }
    if (!isClosed) emit(state + 1);
  }

  void _show() {
    final book = withPending(_book!, _queue);
    words = (book['words'] as List).cast<LibraryData>();
    notes = Map<String, String>.from(book['notes'] as Map);
    done = (book['done'] as List).cast<String>().toSet();
    days = Map<String, int>.from(book['days'] as Map? ?? {});
    history = (book['history'] as List? ?? []).cast<LibraryData>();
    lessons = Map<String, int>.from(book['lessons'] as Map? ?? {});
    xp = Map<String, int>.from(book['xp'] as Map? ?? {});
    study = {
      for (final MapEntry(:key, :value)
          in (book['study'] as Map? ?? {}).entries)
        key as String: (
          xp: value['xp'] as int,
          lessons: value['lessons'] as int,
          perfect: value['perfect'] as int,
        ),
    };
    spoken = {
      for (final MapEntry(:key, :value)
          in (book['spoken'] as Map? ?? {}).entries)
        key as String: (value as List).cast<String>().toSet(),
    };
  }

  void _showCatalog(LibraryData catalog) {
    List<Lesson> read(String key) => [
      for (final m in catalog[key] as List) Lesson.fromJson(m as LibraryData),
    ];
    missions = read('missions');
    decks = read('decks');
    catalogLoaded = true;
  }

  void _keepAnswer(String key, LibraryData data) {
    if (!isClosed) unawaited(store?.write(profile.id, key, data));
  }

  /// The API answered with the whole learning record.
  void _take(LibraryData book) {
    if (isClosed) return;
    _book = book;
    savedAt = DateTime.now();
    _show();
    loaded = true;
    _keepAnswer(OfflineStore.library, book);
  }

  Future<PendingChange> _write(LibraryData change) =>
      store!.add(profile.id, change, isoDate(DateTime.now()));

  /// Keeps a change on the phone and shows it as if it were saved. [written]
  /// is the change when it is on the phone already.
  Future<bool> _keep(LibraryData change, [PendingChange? written]) async {
    // It counts for the day the API receives it, so it cannot wait.
    if (change['type'] == 'checkin') {
      error = tr('Checking in needs an internet connection.');
      emit(state + 1);
      return false;
    }
    try {
      _queue.add(written ?? await _write(change));
    } catch (_) {
      if (isClosed) return false;
      _retry = change;
      error = tr('This phone could not save it. Please try again.');
      emit(state + 1);
      return false;
    }
    if (isClosed) return true;
    error = null;
    _show();
    _plan();
    emit(state + 1);
    return true;
  }

  /// Sends what is waiting, oldest first. A change is only forgotten once the
  /// API has answered it.
  Future<void> _flush() async {
    while (_queue.isNotEmpty && !isClosed) {
      final next = _queue.first;
      try {
        final book = await repo!.update(next.change, day: next.day);
        await store!.remove(next);
        _queue.remove(next);
        _take(book);
      } on ApiException catch (e) {
        // Sending it again would not help, such as a lesson that is locked
        // since the level was changed on another phone.
        if ({400, 409, 422}.contains(e.status)) {
          await store!.remove(next);
          _queue.remove(next);
          refused = e.message;
        } else if (e.kind == ApiErrorKind.server) {
          return; // It stays, and the rest can still be loaded.
        } else {
          rethrow;
        }
      }
    }
  }

  Future<void> _reload() async {
    await _flush();
    final book = await repo!.load();
    if (isClosed) return;
    _take(book);
    final others = Future.wait([_loadCourse(), _loadMeanings()]);
    final LibraryData catalog;
    try {
      catalog = await repo!.missions();
    } finally {
      await others;
    }
    if (isClosed) return;
    _showCatalog(catalog);
    _keepAnswer(OfflineStore.missions, catalog);
    onOnline?.call();
  }

  /// Looks again later, for as long as something is missing or waiting.
  void _plan() {
    _again?.cancel();
    if (isClosed || !(offline || _queue.isNotEmpty)) return;
    _again = Timer(patience, reconnect);
  }

  /// Tries the API again without holding up the pages. Does nothing while
  /// everything is saved.
  Future<bool> reconnect() {
    if (isClosed || !(offline || _queue.isNotEmpty)) return Future.value(true);
    if (!offline) return sync();
    return _reconnecting ??= _reconnect().whenComplete(
      () => _reconnecting = null,
    );
  }

  Future<bool> _reconnect([Future<void>? started]) async {
    try {
      await (started ?? _reload());
      offline = false;
      error = null;
      return true;
    } on ApiException catch (e) {
      if (!e.isConnectionProblem) {
        offline = false;
        error = e.message;
        onOnline?.call();
      }
      return false;
    } finally {
      _plan();
      if (!isClosed) emit(state + 1);
    }
  }

  /// Leaves a slow [reload] to finish by itself, as without a connection.
  void _goOn(Future<void> reload) {
    if (isClosed) return;
    offline = true;
    _reconnecting = _reconnect(reload).whenComplete(() => _reconnecting = null);
  }

  /// Puts a change on the phone before it is sent: the app may be closed
  /// before the API answers. Null when it cannot be kept or need not be.
  Future<PendingChange?> _writeFirst(LibraryData change) async {
    if (store == null || !loaded || change['type'] == 'checkin') return null;
    try {
      return await _write(change);
    } catch (_) {
      return null; // It is still sent.
    }
  }

  /// Saves [change], or reloads everything without one. Without a connection
  /// a change is kept on the phone, which counts as saved.
  Future<bool> sync([LibraryData? change]) async {
    if (isClosed || repo == null) return false;
    if (offline) return change == null ? reconnect() : _keep(change);
    if (busy) return false;
    busy = true;
    error = null;
    _retry = change;
    emit(state + 1);
    PendingChange? written;
    try {
      if (change == null) {
        await _openSaved();
        final reload = _reload();
        await (store == null || !loaded
            ? reload
            : reload.timeout(slow, onTimeout: () => _goOn(reload)));
      } else {
        // After the ones that were made before it.
        await _flush();
        if (_queue.isNotEmpty) return await _keep(change);
        written = await _writeFirst(change);
        final book = await repo!.update(change);
        if (written != null) await store!.remove(written);
        _take(book);
      }
      if (isClosed) return false;
      _retry = null;
      return !offline;
    } on ApiException catch (e) {
      // The member hears about it now, so it is not sent again by itself.
      if (written != null && !e.isConnectionProblem) {
        await store!.remove(written);
      }
      if (isClosed) return false;
      if (store == null || !loaded || !e.isConnectionProblem) {
        error = e.message;
        return false;
      }
      offline = true;
      _retry = null;
      return change != null && await _keep(change, written);
    } finally {
      busy = false;
      _plan();
      if (!isClosed) emit(state + 1);
    }
  }

  @override
  Future<void> close() {
    _again?.cancel();
    return super.close();
  }

  /// New words saved since the app started. A call compares it before and
  /// after to count the words saved during that call.
  int added = 0;

  Future<bool> save(String code, Word word, String source) async {
    final fresh = !saved(code, word.term);
    final ok = await sync({
      'type': 'save',
      'code': code,
      'term': word.term,
      'meaning': word.meaning,
      'reading': word.reading,
      'source': source,
    });
    if (ok && fresh) added++;
    return ok;
  }

  Future<bool> remove(String code, String term) =>
      sync({'type': 'remove', 'code': code, 'term': term});
}
