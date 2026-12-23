import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/api_client.dart';
import '../profile/data/models.dart';
import 'catalog.dart';
import 'course.dart';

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
  Future<LibraryData> update(LibraryData change) async => await api.put(
    'learn?offset=${DateTime.now().timeZoneOffset.inMinutes}',
    change,
  ) as LibraryData;
}

class LearnCubit extends Cubit<int> {
  LearnCubit(this.repo, this.profile) : super(0);
  final LearnRepository? repo;
  final Profile profile;
  late LanguageSkill target = profile.learning.first;
  String get native => profile.speaks.firstOrNull?.code ?? 'en';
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
      course = Course.fromJson(await repo!.course());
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
  Future<bool> sync([LibraryData? change]) async {
    if (busy || isClosed || repo == null) return false;
    busy = true;
    error = null;
    _retry = change;
    emit(state + 1);
    try {
      final result = change == null
          ? await repo!.load()
          : await repo!.update(change);
      if (isClosed) return false;
      words = (result['words'] as List).cast<LibraryData>();
      notes = Map<String, String>.from(result['notes'] as Map);
      done = (result['done'] as List).cast<String>().toSet();
      days = Map<String, int>.from(result['days'] as Map? ?? {});
      history = (result['history'] as List? ?? []).cast<LibraryData>();
      lessons = Map<String, int>.from(result['lessons'] as Map? ?? {});
      xp = Map<String, int>.from(result['xp'] as Map? ?? {});
      study = {
        for (final MapEntry(:key, :value)
            in (result['study'] as Map? ?? {}).entries)
          key as String: (
            xp: value['xp'] as int,
            lessons: value['lessons'] as int,
            perfect: value['perfect'] as int,
          ),
      };
      spoken = {
        for (final MapEntry(:key, :value)
            in (result['spoken'] as Map? ?? {}).entries)
          key as String: (value as List).cast<String>().toSet(),
      };
      loaded = true;
      _retry = null;
      if (change == null) {
        final others = Future.wait([_loadCourse(), _loadMeanings()]);
        final LibraryData catalog;
        try {
          catalog = await repo!.missions();
        } finally {
          await others;
        }
        if (isClosed) return false;
        List<Lesson> read(String key) => [
          for (final m in catalog[key] as List)
            Lesson.fromJson(m as LibraryData),
        ];
        missions = read('missions');
        decks = read('decks');
        catalogLoaded = true;
      }
      return true;
    } on ApiException catch (e) {
      error = e.message;
      return false;
    } finally {
      busy = false;
      if (!isClosed) emit(state + 1);
    }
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
