import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/features/learn/course.dart';
import 'package:lingual_link/features/learn/pronunciation.dart';

import 'course_test.dart' show realCourse;

void main() {
  final words = [for (final u in realCourse().units) ...u.words];
  CourseWord word(String english) =>
      words.firstWhere((w) => w.term('en') == english);
  bool said(String english, String code, List<String> heard) =>
      saidCorrectly(word(english), code, heard);

  test('every course word counts when the phone hears exactly that word', () {
    for (final code in Course.languages.keys) {
      for (final w in words) {
        final term = w.term(code);
        for (final heard in [term, '$term.', '$term $term', ' $term ']) {
          expect(saidCorrectly(w, code, [heard]), true, reason: heard);
        }
      }
    }
  });

  test('no course word counts for another one', () {
    for (final code in Course.languages.keys) {
      for (final a in words) {
        for (final b in words) {
          if (a.term(code) == b.term(code)) continue;
          expect(
            saidCorrectly(a, code, [b.term(code)]),
            false,
            reason: '${b.term(code)} was taken for ${a.term(code)}',
          );
        }
      }
    }
  });

  test('silence, other words and whole sentences do not count', () {
    expect(said('water', 'en', []), false);
    expect(said('water', 'en', ['', ' ', '...']), false);
    expect(said('water', 'en', ['what']), false);
    expect(said('water', 'en', ['give me some water please']), false);
    // Far down the list the phone is only guessing.
    expect(said('water', 'en', ['a', 'b', 'c', 'd', 'e', 'water']), false);
    expect(said('water', 'en', ['what a', 'Water']), true);
    expect(said('water', 'en', ['the water']), true);
  });

  test('numbers may be written as digits', () {
    for (final MapEntry(key: code, value: digit) in {
      'en': '2',
      'zh': '2',
      'ms': '2',
      'ja': '２',
    }.entries) {
      expect(said('two', code, [digit]), true, reason: code);
      expect(said('three', code, [digit]), false, reason: code);
    }
    expect(said('two', 'en', ['too']), true);
  });

  test('Mandarin needs the right tone, not the right character', () {
    expect(said('buy', 'zh', ['买']), true);
    expect(said('buy', 'zh', ['卖']), false);
    expect(said('sell', 'zh', ['麦']), true);
    expect(said('yes', 'zh', ['事']), word('yes').term('zh') == '是');
    expect(said('ten', 'zh', ['四']), false);
  });

  test('Japanese may be written in kana or with other characters', () {
    expect(said('egg', 'ja', ['たまご']), true);
    expect(said('egg', 'ja', ['タマゴ']), true);
    expect(said('egg', 'ja', ['玉子']), true);
    expect(said('rain', 'ja', ['飴']), true);
    expect(said('rain', 'ja', ['雪']), false);
    expect(kanaToRomaji('きっぷ'), 'kippu');
    expect(kanaToRomaji('でんしゃ'), 'densha');
    expect(kanaToRomaji('りょこう'), 'ryokoo');
    expect(kanaToRomaji('コーヒー'), 'koohii');
    expect(kanaToRomaji('ソフトウェア'), 'sofutowea');
    expect(kanaToRomaji('パーティー'), 'paatii');
    expect(kanaToRomaji('チェック'), 'chekku');
    expect(kanaToRomaji('卵'), null);
  });

  test('the Japanese voice reads every word as the course does', () {
    final kana = RegExp(r'^[ぁ-んァ-ヶー]+$');
    var checked = 0;
    for (final w in words) {
      final spoken = toSayAloud(w, 'ja');
      // Kanji are read by the phone; what is in kana can be checked here. The
      // "ha" in こんにちは is the particle, read as "wa".
      if (!kana.hasMatch(spoken) || spoken == 'こんにちは') continue;
      checked++;
      final asHeard = CourseWord('', {'ja': '-'}, {'ja': w.reading('ja')});
      expect(
        saidCorrectly(asHeard, 'ja', [spoken]),
        true,
        reason: '$spoken is not ${w.reading('ja')}',
      );
    }
    expect(checked, greaterThan(20));
  });
}
