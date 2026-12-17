typedef Word = ({String term, String reading, String meaning});

/// A conversation mission or a vocabulary deck, as an admin published it in
/// the admin panel (supabase/migrations/0005_missions.sql).
class Lesson {
  const Lesson({
    required this.id,
    required this.title,
    required this.level,
    required this.minutes,
    this.deck = false,
    this.goals = const [],
    this.prompts = const [],
    this.vocabulary = const {},
  });

  factory Lesson.fromJson(Map<String, dynamic> json) {
    final level = json['level'] as String;
    return Lesson(
      id: json['id'] as String,
      deck: json['kind'] == 'deck',
      title: json['title'] as String,
      level: level[0].toUpperCase() + level.substring(1),
      minutes: json['minutes'] as int,
      goals: (json['objectives'] as List? ?? const []).cast<String>(),
      prompts: (json['questions'] as List? ?? const []).cast<String>(),
      vocabulary: {
        for (final entry in (json['vocabulary'] as Map? ?? const {}).entries)
          entry.key as String: [
            for (final w in entry.value as List)
              (
                term: w['term'] as String,
                reading: w['reading'] as String? ?? '',
                meaning: w['meaning'] as String,
              ),
          ],
      },
    );
  }

  /// Stable: saved objectives and notes are stored under `code:id`.
  final String id, title, level;
  final bool deck;
  final int minutes;

  /// Objectives (always three for a mission) and suggested questions.
  final List<String> goals, prompts;

  /// Words by language code. Meanings are written in English.
  final Map<String, List<Word>> vocabulary;
}

/// The words of [lesson] in the language [code]. Each meaning is shown in the
/// learner's own language ([native]) when that language lists a word with the
/// same English meaning, and in English otherwise.
List<Word> wordsFor(Lesson lesson, String code, String native) {
  final own = native == code ? null : lesson.vocabulary[native];
  String meaning(Word w) {
    final key = w.meaning.toLowerCase();
    return own
            ?.where((t) => t.meaning.toLowerCase() == key)
            .firstOrNull
            ?.term ??
        w.meaning;
  }

  return [
    for (final w in lesson.vocabulary[code] ?? const <Word>[])
      (term: w.term, reading: w.reading, meaning: meaning(w)),
  ];
}
