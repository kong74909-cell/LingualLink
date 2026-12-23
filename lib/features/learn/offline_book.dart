import 'dart:convert';

import '../../core/storage/offline_store.dart';
import 'course.dart';

/// The learning record with [changes] added that the API has not seen yet.
///
/// The API stays in charge: these are its own rules (backend/src/course.js and
/// backend/src/routes/learn.js), so that the numbers do not jump once the
/// changes are sent. [book] itself is not changed.
Map<String, dynamic> withPending(
  Map<String, dynamic> book,
  Iterable<PendingChange> changes,
) {
  if (changes.isEmpty) return book;
  final copy = jsonDecode(jsonEncode(book)) as Map<String, dynamic>;
  for (final pending in changes) {
    _apply(copy, pending.change, pending.day);
  }
  return copy;
}

Map<String, dynamic> _map(Map<String, dynamic> book, String key) =>
    (book[key] ??= <String, dynamic>{}) as Map<String, dynamic>;

List<dynamic> _list(Map<String, dynamic> book, String key) =>
    (book[key] ??= <dynamic>[]) as List<dynamic>;

void _apply(
  Map<String, dynamic> book,
  Map<String, dynamic> change,
  String day,
) {
  void practised() => _map(book, 'days').putIfAbsent(day, () => 0);
  Map<String, dynamic> earn(String code, int xp) {
    final total = _map(book, 'xp');
    total[code] = (total[code] as int? ?? 0) + xp;
    practised();
    final today = _map(book, 'study').putIfAbsent(
      day,
      () => <String, dynamic>{'xp': 0, 'lessons': 0, 'perfect': 0},
    ) as Map<String, dynamic>;
    today['xp'] += xp;
    return today;
  }

  bool same(dynamic word) =>
      word['code'] == change['code'] && word['term'] == change['term'];

  switch (change['type']) {
    case 'lesson':
      // Sent before, but its answer was lost on the way.
      if (_list(book, 'attempts').contains(change['attempt'])) return;
      final key = change['lesson'] as String;
      final mistakes = change['mistakes'] as int;
      final [code, _, number] = key.split(':');
      final lessons = _map(book, 'lessons');
      final before = lessons[key] as int?;
      final stars = starsFor(mistakes);
      final xp = before != null
          ? againXp
          : lessonXp(int.parse(number)) + (mistakes == 0 ? perfectXp : 0);
      lessons[key] = before != null && before > stars ? before : stars;
      final today = earn(code, xp);
      today['lessons'] += 1;
      if (mistakes == 0) today['perfect'] += 1;
    case 'spoken':
      final unit = change['unit'] as String;
      final said = (_map(book, 'spoken')[unit] ??= <dynamic>[]) as List;
      final fresh = {...change['words'] as List}.difference({...said});
      said.addAll(fresh);
      earn(unit.split(':').first, fresh.length);
    case 'save':
      final words = _list(book, 'words')..removeWhere(same);
      words.insert(0, {...change}..remove('type'));
      practised();
    case 'remove':
      _list(book, 'words').removeWhere(same);
    case 'note':
      final notes = _map(book, 'notes');
      final text = (change['text'] as String).trim();
      text.isEmpty
          ? notes.remove(change['mission'])
          : notes[change['mission'] as String] = text;
    case 'objective':
      final key = '${change['mission']}:${change['index']}';
      final done = _list(book, 'done')..remove(key);
      if (change['done'] == true) {
        done.add(key);
        practised();
      }
  }
}
