import 'course.dart';

/// Whether what the phone understood, best guess first, is [word] in [code].
///
/// The phone writes down what it hears, and the same sound can often be
/// written in several ways: "two" or "2", 是 or 事, 雨 or 飴. None of those is
/// a mistake in pronunciation, so they all count. A different tone in
/// Mandarin does not: 买 (mǎi) is not 卖 (mài).
bool saidCorrectly(CourseWord word, String code, Iterable<String> heard) {
  final term = word.term(code);
  final accepted = [
    term,
    ...?_alsoWritten[code]?[term],
  ].map((text) => _plain(text, code)).toSet();
  final reading = code == 'ja' ? _longVowels(word.reading(code)) : null;
  // The first guesses are close to each other; later ones are far-fetched.
  return heard
      .take(5)
      .expand((text) => _versions(text, code))
      .any(
        (said) =>
            accepted.contains(said) ||
            code == 'zh' && accepted.any((a) => _soundsAlike(a, said)) ||
            reading != null && kanaToRomaji(said) == reading,
      );
}

/// The text to give to the phone's voice. Some Japanese characters have
/// several readings, and the voice would pick another one than the course.
String toSayAloud(CourseWord word, String code) {
  final term = word.term(code);
  return code == 'ja' ? _japaneseReadings[term] ?? term : term;
}

/// What was said, without a small word in front, and only once when the
/// learner said it twice.
Iterable<String> _versions(String text, String code) sync* {
  final words = _words(text, code);
  yield words.join();
  final small = _smallWords[code];
  if (small != null && words.length > 1 && small.contains(words.first)) {
    yield words.skip(1).join();
  }
  final all = words.join();
  final half = all.substring(0, all.length ~/ 2);
  if (half.isNotEmpty && half + half == all) yield half;
}

String _plain(String text, String code) => _words(text, code).join();

List<String> _words(String text, String code) => [
  for (final word in text.toLowerCase().split(
    RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true),
  ))
    if (word.isNotEmpty) _digits[code]?[word] ?? word,
];

bool _soundsAlike(String a, String b) {
  final left = a.split(''), right = b.split('');
  if (left.length != right.length) return false;
  for (var i = 0; i < left.length; i++) {
    if (left[i] == right[i]) continue;
    if (!_sameSound.any((s) => s.contains(left[i]) && s.contains(right[i]))) {
      return false;
    }
  }
  return true;
}

/// "たまご" or "タマゴ" -> "tamago". Null for text with other characters.
String? kanaToRomaji(String text) {
  final out = <String>[];
  var double = false;
  for (final rune in text.runes) {
    // Katakana has the same order as hiragana.
    final kana = String.fromCharCode(
      rune >= 0x30a1 && rune <= 0x30f6 ? rune - 0x60 : rune,
    );
    final before = out.lastOrNull;
    if (kana == 'っ') {
      double = true;
    } else if (kana == 'ー' && before != null) {
      out.add(before[before.length - 1]);
    } else if (_smallKana[kana] case final small? when before != null) {
      // A small kana replaces the vowel before it: ki + ya = kya, te + i = ti.
      final start = before.substring(0, before.length - 1);
      final glide =
          small.startsWith('y') && RegExp(r'(sh|ch|j)$').hasMatch(start);
      out.last = before == 'u'
          ? 'w$small'
          : start + (glide ? small.substring(1) : small);
    } else {
      final syllable = _kana[kana];
      if (syllable == null) return null;
      out.add(double ? syllable[0] + syllable : syllable);
      double = false;
    }
  }
  return _longVowels(out.join());
}

const _smallKana = {
  'ゃ': 'ya',
  'ゅ': 'yu',
  'ょ': 'yo',
  'ぁ': 'a',
  'ぃ': 'i',
  'ぇ': 'e',
  'ぉ': 'o',
};

/// One way to write long vowels: both "otōsan" and "otousan" are "otoosan".
String _longVowels(String romaji) {
  var text = romaji.toLowerCase().replaceAll(RegExp("[^a-zāīūēō]"), '');
  const long = {'ā': 'aa', 'ī': 'ii', 'ū': 'uu', 'ē': 'ee', 'ō': 'oo'};
  for (final MapEntry(:key, :value) in long.entries) {
    text = text.replaceAll(key, value);
  }
  return text.replaceAll('ou', 'oo');
}

final _kana = {
  for (final m in RegExp('([ぁ-ん])([a-z]+)').allMatches(
    'あaいiうuえeおoかkaきkiくkuけkeこkoがgaぎgiぐguげgeごgoさsaしshiすsuせseそso'
    'ざzaじjiずzuぜzeぞzoたtaちchiつtsuてteとtoだdaぢjiづzuでdeどdoなnaにniぬnuねneのno'
    'はhaひhiふfuへheほhoばbaびbiぶbuべbeぼboぱpaぴpiぷpuぺpeぽpoまmaみmiむmuめmeもmo'
    'やyaゆyuよyoらraりriるruれreろroわwaをoんn',
  ))
    m[1]!: m[2]!,
};

const _numbers = {
  'en': 'zero one two three four five six seven eight nine ten',
  'zh': '零 一 二 三 四 五 六 七 八 九 十',
  'ms': 'kosong satu dua tiga empat lima enam tujuh lapan sembilan sepuluh',
  'ja': '零 一 二 三 四 五 六 七 八 九 十',
};

final _digits = {
  for (final MapEntry(key: code, value: names) in _numbers.entries)
    code: {
      for (final (i, name) in names.split(' ').indexed) ...{
        '$i': name,
        // Full-width digits, as Japanese text often has them.
        '$i'.replaceAllMapped(
          RegExp(r'\d'),
          (m) => String.fromCharCode(m[0]!.codeUnitAt(0) + 0xfee0),
        ): name,
      },
    },
};

const _smallWords = {
  'en': {'a', 'an', 'the', 'to'},
};

/// Other spellings of the same sound, for the words of the course. A new word
/// works without an entry; add one when the phone writes it differently.
const _alsoWritten = {
  'en': {
    'one': ['won'],
    'two': ['to', 'too'],
    'four': ['for', 'fore'],
    'eight': ['ate'],
    'no': ['know'],
    'night': ['knight'],
    'morning': ['mourning'],
    'tea': ['tee', 't'],
    'bread': ['bred'],
    'week': ['weak'],
    'time': ['thyme'],
    'buy': ['by', 'bye'],
    'sell': ['cell'],
    'right': ['write', 'rite'],
    'rain': ['reign', 'rein'],
    'sun': ['son'],
    'sea': ['see', 'c'],
    'flower': ['flour'],
    'eye': ['i', 'aye'],
    'rest': ['wrest'],
    'size': ['sighs'],
    'tax': ['tacks'],
    'rubbish': ['rubish'],
  },
  'ms': {
    'helo': ['hello', 'halo'],
    'kopi': ['copy', 'coffee'],
    'teh': ['the', 'té'],
    'restoran': ['restaurant'],
    'saiz': ['size'],
    'resit': ['receipt'],
    'tiket': ['ticket'],
    'bas': ['bus'],
    'pasport': ['passport'],
    'doktor': ['doctor'],
    'muzik': ['music', 'musik'],
    'filem': ['film'],
    'kontrak': ['contract'],
    'skrin': ['screen'],
    'privasi': ['privacy'],
    'bagasi': ['baggage'],
  },
  'ja': {
    'こんにちは': ['今日は', 'こんにちわ'],
    'おはようございます': ['お早うございます'],
    'おやすみなさい': ['お休みなさい'],
    'ありがとう': ['有難う', '有り難う'],
    'ごめんなさい': ['御免なさい'],
    'はい': ['杯', '灰'],
    '一': ['位置', '市'],
    '二': ['荷'],
    '三': ['参'],
    '五': ['語', '碁', '後'],
    '六': ['録'],
    '八': ['鉢', '蜂'],
    '九': ['球', '級', '急', '旧'],
    '十': ['銃', '住', '重'],
    'ご飯': ['御飯'],
    '卵': ['玉子'],
    '鶏肉': ['鳥肉', 'とり肉'],
    '友達': ['友だち'],
    '子供': ['子ども'],
    '今': ['居間'],
    '朝': ['麻'],
    '夜': ['寄る'],
    '週': ['周', '州', '集'],
    '年': ['歳', '都市'],
    '店': ['見せ'],
    '駅': ['液', '益'],
    '公園': ['講演', '公演', '後援'],
    '寝る': ['練る'],
    '帰る': ['変える', '買える', '代える', '蛙'],
    '買う': ['飼う'],
    '雨': ['飴'],
    '太陽': ['大洋'],
    '風': ['風邪'],
    '暑い': ['熱い', '厚い'],
    '雲': ['蜘蛛'],
    '木': ['気', '黄', '期'],
    '花': ['鼻'],
    '目': ['芽'],
    '歌う': ['唄う', '謳う'],
    '描く': ['書く', '欠く'],
    '会議': ['懐疑'],
    '締め切り': ['締切', '締切り'],
    '辞める': ['止める'],
    '悲しい': ['哀しい'],
    '怒っている': ['怒ってる'],
    '感謝している': ['感謝してる'],
    '寂しい': ['淋しい'],
    '選挙': ['占拠'],
    '人口': ['人工'],
    '気候': ['機構', '寄稿', '紀行'],
    '森': ['盛り'],
    '守る': ['護る'],
    '洪水': ['香水'],
    '意見': ['違憲', '異見'],
    'したがって': ['従って'],
  },
};

/// Characters of the course that share syllable and tone with others. Phones
/// mix these up in short words, where the context does not help them.
const _sameSound = [
  '请顷', '是事市式试视室世士适势释饰', '不部步布簿', '一医衣依伊', '二贰', //
  '三叁', '四寺似肆', '五武舞午伍', '七期妻漆欺戚', '八巴吧扒疤', '九酒久玖',
  '十时石食实拾识', '鱼于余愚渔娱', '茶查察', '月越乐阅悦跃岳粤', '年粘黏',
  '家加佳嘉夹', '吃痴', '喝呵', '贵桂跪柜', '卖迈麦脉', '钱前潜钳', '票漂',
  '左佐', '右又幼诱佑', '雨语与羽宇予', '风封丰疯峰锋蜂枫', '云匀耘芸', '山删衫珊',
  '树数竖束术述', '头投', '手首守', '疼腾藤', '药要耀钥', '累类泪', '书叔输舒梳殊蔬',
  '税睡', '画话化划', '职直值执', '园元员原圆', '李里理礼', '工公功供', '议意义易亿',
];

const _japaneseReadings = {
  '四': 'よん',
  '七': 'なな',
  '家': 'いえ',
  '朝': 'あさ',
  '夜': 'よる',
  '月': 'つき',
  '年': 'とし',
  '明日': 'あした',
  '昨日': 'きのう',
  '市場': 'いちば',
};
