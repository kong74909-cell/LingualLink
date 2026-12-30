import 'dart:math';

import '../../core/language/language.dart';
import 'catalog.dart' show Word;

/// Lessons in a unit: two with new words, one with sentences, a checkpoint.
const lessonsPerUnit = 4;
const checkpoint = lessonsPerUnit;
const lessonNames = ['First words', 'More words', 'Sentences', 'Checkpoint'];
const courseLevels = ['beginner', 'intermediate', 'advanced'];

/// XP for a lesson, as the API counts it (backend/src/course.js).
const perfectXp = 5, againXp = 5;
int lessonXp(int number) => number == checkpoint ? 20 : 10;

/// The practice course (supabase/migrations/0008_courses.sql). Every word and
/// sentence exists in all course languages, so each can be learned from any
/// of the others.
class Course {
  const Course(this.units);

  factory Course.fromJson(Map<String, dynamic> json) => Course([
    for (final u in json['units'] as List)
      CourseUnit.fromJson(u as Map<String, dynamic>),
  ]);

  /// Codes of the languages with lessons, and their own names.
  static const languages = {
    'en': 'English',
    'zh': '中文',
    'ms': 'Bahasa Melayu',
    'ja': '日本語',
  };

  final List<CourseUnit> units;

  static String key(String code, String unit, int number) =>
      '$code:$unit:$number';

  List<CourseUnit> level(String level) => [
    for (final u in units)
      if (u.level == level) u,
  ];

  /// The same rule as the API, which checks it again: levels below the
  /// learner's own are open for review, their own level starts open, and
  /// every other lesson opens when the one before it is done.
  bool open(Map<String, int> done, String own, String code, String id, int n) {
    final index = units.indexWhere((u) => u.id == id);
    if (index < 0) return false;
    final level = units[index].level;
    final previous = index == 0 ? null : units[index - 1];
    if (courseLevels.indexOf(level) < courseLevels.indexOf(own)) return true;
    if (level == own && n == 1 && previous?.level != level) return true;
    if (n > 1) return done.containsKey(key(code, id, n - 1));
    return previous == null ||
        done.containsKey(key(code, previous.id, lessonsPerUnit));
  }

  int doneIn(Map<String, int> done, String code, String level) => [
    for (final u in this.level(level))
      for (var n = 1; n <= lessonsPerUnit; n++)
        if (done.containsKey(key(code, u.id, n))) n,
  ].length;

  bool levelDone(Map<String, int> done, String code, String level) =>
      doneIn(done, code, level) == this.level(level).length * lessonsPerUnit;

  /// The level to show first: the learner's own, or the first one above it
  /// that is not finished yet.
  String currentLevel(Map<String, int> done, String own, String code) {
    final from = max(0, courseLevels.indexOf(own));
    return courseLevels
        .skip(from)
        .firstWhere(
          (l) => !levelDone(done, code, l),
          orElse: () => courseLevels.last,
        );
  }

  /// The first lesson of the current level that is not done yet, or null when
  /// all of them are. It is always open: the one before it is done.
  ({CourseUnit unit, int number})? next(
    Map<String, int> done,
    String own,
    String code,
  ) {
    for (final unit in level(currentLevel(done, own, code))) {
      for (var n = 1; n <= lessonsPerUnit; n++) {
        if (!done.containsKey(key(code, unit.id, n))) {
          return (unit: unit, number: n);
        }
      }
    }
    return null;
  }

  /// A word of [level] for this date: another unit every day, until every
  /// word had its turn.
  ({CourseUnit unit, CourseWord word})? wordOf(DateTime date, String level) {
    final units = this.level(level).where((u) => u.words.isNotEmpty).toList();
    if (units.isEmpty) return null;
    final day = DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(DateTime.utc(2026)).inDays;
    final unit = units[day % units.length];
    return (
      unit: unit,
      word: unit.words[day ~/ units.length % unit.words.length],
    );
  }
}

class CourseUnit {
  const CourseUnit({
    required this.id,
    required this.level,
    required this.title,
    required this.emoji,
    required this.words,
    required this.sentences,
  });

  factory CourseUnit.fromJson(Map<String, dynamic> json) => CourseUnit(
    id: json['id'] as String,
    level: json['level'] as String,
    title: json['title'] as String,
    emoji: json['emoji'] as String,
    words: [
      for (final w in json['words'] as List)
        CourseWord.fromJson(w as Map<String, dynamic>),
    ],
    sentences: [
      for (final s in json['sentences'] as List)
        CourseSentence.fromJson(s as Map<String, dynamic>),
    ],
  );

  final String id, level, title, emoji;
  final List<CourseWord> words;
  final List<CourseSentence> sentences;

  /// The words a lesson teaches or asks about.
  List<CourseWord> wordsIn(int number) {
    final half = (words.length / 2).ceil();
    final part = switch (number) {
      1 => words.take(half),
      2 => words.skip(half),
      _ => words,
    }.toList();
    return part.isEmpty ? words : part;
  }
}

class CourseWord {
  const CourseWord(this.emoji, this.terms, this.readings);

  factory CourseWord.fromJson(Map<String, dynamic> json) => CourseWord(
    json['emoji'] as String? ?? '',
    {for (final c in Course.languages.keys) c: json[c] as String},
    {
      for (final c in Course.languages.keys)
        if (json['${c}_reading'] case final String reading) c: reading,
    },
  );

  final String emoji;

  /// The word, and its pinyin or romaji, by language code.
  final Map<String, String> terms, readings;

  String term(String code) => terms[code]!;
  String reading(String code) => readings[code] ?? '';

  /// Written the same in both languages (一 in Mandarin and Japanese). Then
  /// only the reading is worth asking about.
  bool looksLike(String code, String other) =>
      term(code) == term(other) && reading(code).isNotEmpty;

  /// As a flashcard for My words.
  Word card(String code, String meanings) =>
      (term: term(code), reading: reading(code), meaning: term(meanings));
}

/// A word tile of a sentence, with its pinyin or romaji.
typedef Tile = ({String text, String reading});

class CourseSentence {
  const CourseSentence(this.question, this._texts, this._readings);

  factory CourseSentence.fromJson(Map<String, dynamic> json) => CourseSentence(
    json['question'] as bool? ?? false,
    {for (final c in Course.languages.keys) c: json[c] as String},
    {
      for (final c in Course.languages.keys)
        if (json['${c}_reading'] case final String reading) c: reading,
    },
  );

  final bool question;
  final Map<String, String> _texts, _readings;

  static final _marks = RegExp('[,，、]');
  static bool _spaced(String code) => code == 'en' || code == 'ms';

  List<String> _raw(String code) =>
      _texts[code]!.split(' / ').first.trim().split(RegExp(r'\s+'));

  /// The tiles in the order shown as the answer.
  List<Tile> tiles(String code) {
    final raw = _raw(code);
    final readings = reading(code).split(' ');
    return [
      for (var i = 0; i < raw.length; i++)
        (
          text: raw[i].replaceAll(_marks, ''),
          reading: readings.length == raw.length ? readings[i] : '',
        ),
    ];
  }

  String reading(String code) => _readings[code] ?? '';

  /// The finished sentence. [blank] hides the tiles from start to end.
  String text(String code, {(int, int)? blank}) {
    final parts = _raw(code);
    if (blank case (final start, final end)) {
      parts.replaceRange(start, end, ['____']);
    }
    var line = parts.join(_spaced(code) ? ' ' : '');
    if (!_spaced(code)) {
      return line + (question ? '？' : '。');
    }
    line = line[0].toUpperCase() + line.substring(1);
    return line + (question ? '?' : '.');
  }

  /// Whether [answer] is one of the correct orders.
  bool accepts(String code, List<String> answer) {
    final given = answer.join(' ');
    return _texts[code]!
        .split(' / ')
        .any(
          (order) =>
              order
                  .replaceAll(_marks, '')
                  .trim()
                  .replaceAll(RegExp(r'\s+'), ' ') ==
              given,
        );
  }

  /// Where [word] stands in the sentence, if it is there unchanged.
  (int, int)? find(String code, CourseWord word) {
    final parts = [for (final t in tiles(code)) t.text.toLowerCase()];
    final glue = _spaced(code) ? ' ' : '';
    final term = word.term(code).toLowerCase();
    for (var start = 0; start < parts.length; start++) {
      for (var end = start + 1; end <= parts.length; end++) {
        if (parts.sublist(start, end).join(glue) == term) return (start, end);
      }
    }
    return null;
  }

  /// Whether [word] is part of the sentence in any language. Such a word must
  /// not be offered as a wrong tile: it could make another correct sentence.
  bool mentions(CourseWord word) =>
      Course.languages.keys.any((code) => find(code, word) != null);
}

// Exercises ---------------------------------------------------------------------

/// One step of a lesson. [solution] is shown once it has been answered.
sealed class Exercise {
  const Exercise(
    this.title, {
    this.solution = '',
    this.solutionReading = '',
    this.solutionMeaning = '',
  });
  final String title, solution, solutionReading, solutionMeaning;
}

/// New words to look at before the questions start.
class IntroExercise extends Exercise {
  const IntroExercise(this.words) : super('New words');
  final List<CourseWord> words;
}

typedef Option = ({String text, String reading});

/// Pick one of up to four answers.
class ChoiceExercise extends Exercise {
  const ChoiceExercise(
    super.title, {
    required this.prompt,
    this.promptReading = '',
    this.hint = '',
    this.promptInTarget = false,
    this.optionsInTarget = false,
    required this.options,
    required this.answer,
    super.solution,
    super.solutionReading,
    super.solutionMeaning,
  });
  final String prompt, promptReading, hint;

  /// Which side is written in the language being learned, for its font.
  final bool promptInTarget, optionsInTarget;
  final List<Option> options;
  final int answer;
}

/// Type the word.
class TypeExercise extends Exercise {
  const TypeExercise(
    super.title, {
    required this.prompt,
    required this.answer,
    super.solution,
    super.solutionMeaning,
  });
  final String prompt, answer;

  /// The first letter of each word, so that of two words with the same
  /// meaning only one fits.
  String get clue =>
      [for (final w in answer.split(' ')) '${w[0]}${' _' * (w.length - 1)}']
          .join('   ');

  bool accepts(String text) =>
      text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') ==
      answer.toLowerCase();
}

/// Tap the words that belong together.
class MatchExercise extends Exercise {
  const MatchExercise(this.left, this.right, this.pairs)
    : super('Match the pairs');

  /// Left in the language being learned. [pairs] gives, for each left word,
  /// the place of its meaning on the right.
  final List<String> left, right;
  final List<int> pairs;
}

/// Put the tiles in order.
class OrderExercise extends Exercise {
  const OrderExercise({
    required this.sentence,
    required this.code,
    required this.prompt,
    required this.bank,
    super.solution,
    super.solutionReading,
  }) : super('Build the sentence');
  final CourseSentence sentence;
  final String code, prompt;

  /// The tiles to choose from, including a few that do not belong.
  final List<Tile> bank;
  bool accepts(List<String> answer) => sentence.accepts(code, answer);
}

/// Builds the exercises of a lesson for a learner of [code] who reads the
/// meanings in [meanings]. Beginner lessons show every reading and only ask to
/// recognise words; higher levels hide the readings until the answer and also
/// ask to recall words.
List<Exercise> buildLesson(
  CourseUnit unit,
  int number, {
  required String code,
  required String meanings,
  required Random random,
}) {
  final hard = unit.level != courseLevels.first;
  List<T> shuffled<T>(Iterable<T> items) => items.toList()..shuffle(random);
  Iterable<CourseWord> others(CourseWord word) =>
      shuffled(unit.words.where((w) => w != word)).take(3);

  ChoiceExercise choice(
    String title,
    CourseWord word,
    Option Function(CourseWord) label, {
    required String prompt,
    String promptReading = '',
    String hint = '',
    bool promptInTarget = false,
    bool optionsInTarget = false,
    String? solution,
    String? solutionReading,
    String? solutionMeaning,
  }) {
    final words = shuffled([word, ...others(word)]);
    return ChoiceExercise(
      title,
      prompt: prompt,
      promptReading: promptReading,
      hint: hint,
      promptInTarget: promptInTarget,
      optionsInTarget: optionsInTarget,
      options: [for (final w in words) label(w)],
      answer: words.indexOf(word),
      solution: solution ?? word.term(code),
      solutionReading: solutionReading ?? word.reading(code),
      solutionMeaning: solutionMeaning ?? word.term(meanings),
    );
  }

  /// How words appear as answers. Where [word] looks the same in both
  /// languages only readings are shown, or the answer would give itself away.
  Option Function(CourseWord) inTarget(CourseWord word) =>
      word.looksLike(code, meanings)
      ? (w) => (text: w.reading(code), reading: '')
      : (w) => (text: w.term(code), reading: hard ? '' : w.reading(code));

  Exercise meaning(CourseWord word) {
    final same = word.looksLike(code, meanings);
    return choice(
      'What does this mean?',
      word,
      (w) => (text: w.term(meanings), reading: ''),
      prompt: same ? word.reading(code) : word.term(code),
      promptReading: same || hard ? '' : word.reading(code),
      promptInTarget: !same,
    );
  }

  Exercise term(CourseWord word) => choice(
    tr('Choose the {language} word', {'language': tr(_names[code]!)}),
    word,
    inTarget(word),
    prompt: word.term(meanings),
    optionsInTarget: true,
  );

  Exercise recall(CourseWord word) => word.reading(code).isEmpty
      ? TypeExercise(
          tr('Type this in {language}', {'language': tr(_names[code]!)}),
          prompt: word.term(meanings),
          answer: word.term(code),
          solution: word.term(code),
          solutionMeaning: word.term(meanings),
        )
      : choice(
          'How do you read this?',
          word,
          (w) => (text: w.reading(code), reading: ''),
          prompt: word.term(code),
          promptInTarget: true,
        );

  Exercise match(Iterable<CourseWord> words) {
    final left = shuffled(words.take(5)), right = shuffled(left);
    return MatchExercise(
      [
        for (final w in left)
          w.looksLike(code, meanings) ? w.reading(code) : w.term(code),
      ],
      [for (final w in right) w.term(meanings)],
      [for (final w in left) right.indexOf(w)],
    );
  }

  Exercise order(CourseSentence s) {
    final tiles = s.tiles(code);
    final extra = shuffled(
      unit.words.where((w) => !w.term(code).contains(' ') && !s.mentions(w)),
    ).take(2);
    return OrderExercise(
      sentence: s,
      code: code,
      prompt: s.text(meanings),
      bank: shuffled([
        ...tiles,
        for (final w in extra) (text: w.term(code), reading: w.reading(code)),
      ]),
      solution: s.text(code),
      solutionReading: s.reading(code),
    );
  }

  Exercise? blank(CourseSentence s) {
    for (final word in shuffled(unit.words)) {
      if (s.find(code, word) case final place?) {
        return choice(
          'Fill in the blank',
          word,
          inTarget(word),
          prompt: s.text(code, blank: place),
          hint: s.text(meanings),
          promptInTarget: true,
          optionsInTarget: true,
          solution: s.text(code),
          solutionReading: s.reading(code),
          solutionMeaning: '',
        );
      }
    }
    return null;
  }

  final words = unit.wordsIn(number);
  final sentences = shuffled(unit.sentences);
  if (number < 3) {
    final second = shuffled(words);
    return [
      IntroExercise(words),
      for (final w in shuffled(words)) meaning(w),
      match(words),
      for (final (i, w) in second.indexed)
        hard && i.isOdd ? recall(w) : term(w),
    ];
  }
  if (number == 3 && sentences.isNotEmpty) {
    final warmUp = shuffled(words).take(2);
    return [
      for (final w in warmUp) meaning(w),
      for (final (i, s) in sentences.indexed)
        i.isEven ? order(s) : blank(s) ?? order(s),
      for (final (i, s) in sentences.indexed)
        if (i.isOdd) order(s) else ?blank(s),
    ];
  }
  final asked = shuffled(words);
  return [
    for (final w in asked.take(3)) meaning(w),
    for (final w in asked.skip(3).take(3)) term(w),
    match(shuffled(words)),
    for (final w in asked.skip(6)) hard ? recall(w) : term(w),
    for (final (i, s) in sentences.take(3).indexed)
      i == 1 ? blank(s) ?? order(s) : order(s),
  ];
}

const _names = {
  'en': 'English',
  'zh': 'Mandarin',
  'ms': 'Malay',
  'ja': 'Japanese',
};

/// The state of a lesson being taken. A question answered wrong comes back at
/// the end until it is right, so finishing means every answer was found.
class LessonRun {
  LessonRun(Iterable<Exercise> exercises) : _queue = [...exercises] {
    total = _queue.length;
  }

  final List<Exercise> _queue;
  late final int total;
  int _finished = 0, mistakes = 0;

  /// Counts every step shown, so that a question coming back starts afresh.
  int step = 0;

  Exercise? get current => _queue.firstOrNull;
  double get progress => total == 0 ? 1 : _finished / total;

  void answer(bool correct) {
    final exercise = _queue.removeAt(0);
    step++;
    if (!correct) mistakes++;
    // Every pair was found in the end, so there is nothing to ask again.
    if (correct || exercise is MatchExercise) {
      _finished++;
    } else {
      _queue.add(exercise);
    }
  }
}

/// Stars as the API gives them: three without a mistake, two with up to two.
int starsFor(int mistakes) => switch (mistakes) {
  0 => 3,
  <= 2 => 2,
  _ => 1,
};

// Daily quests ------------------------------------------------------------------

/// What was practised on one day, as the API adds it up.
typedef DayTotals = ({int xp, int lessons, int perfect});

/// A small goal for today. All three start again every day.
class Quest {
  const Quest(this.title, this.goal, this.value);
  final String title;
  final int goal, value;
  bool get done => value >= goal;
  int get shown => min(value, goal);

  static List<Quest> today(DayTotals? day) => [
    Quest('Earn 30 XP', 30, day?.xp ?? 0),
    Quest('Finish 2 lessons', 2, day?.lessons ?? 0),
    Quest('Finish a lesson without a mistake', 1, day?.perfect ?? 0),
  ];
}
