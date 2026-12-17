import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/network/api_client.dart';
import '../profile/data/models.dart';
import 'catalog.dart';

typedef LibraryData = Map<String, dynamic>;

class LearnRepository {
  LearnRepository(this.api);
  final ApiClient api;
  Future<LibraryData> load() async => await api.get('learn') as LibraryData;

  /// Published missions and decks: {missions: [...], decks: [...]}.
  Future<LibraryData> missions() async =>
      await api.get('learn/missions') as LibraryData;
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
  Future<bool> checkIn() => sync({'type': 'checkin'});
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
      loaded = true;
      _retry = null;
      if (change == null) {
        final catalog = await repo!.missions();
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
