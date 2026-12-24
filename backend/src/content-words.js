/**
 * Words that probably do not belong in a lesson. The admin panel points them
 * out and an admin decides: nothing is hidden or deleted because of this list.
 * It is short and can miss things. To add a word, write it in the language and
 * group it belongs to; "*" stands for any ending ("gambl*").
 */
const WORDS = {
  en: {
    'Swear word or insult': 'fuck* shit* bitch* bastard* asshole* arsehole* bullshit damn cunt* wanker* idiot* moron* retard* stupid',
    'Sexual content': 'sex sexy sexual* porn* nude* naked penis vagina breast* prostitut* whore* slut* erotic* rape* rapist*',
    'Violence or self-harm': 'kill* murder* suicid* terroris* bomb bombs bomber* bombing* behead* massacre* gun guns',
    'Drugs, alcohol or gambling': 'cocaine heroin cannabis marijuana meth drug drugs drunk beer wine vodka whisky gambl* casino* betting',
    'Hate': 'nazi* racist* racism',
  },
  ms: {
    'Swear word or insult': 'bodoh bangang sial celaka babi anjing haram* jahanam keparat pukimak puki lancau pantat',
    'Sexual content': 'seks* lucah bogel telanjang pelacur* rogol* zakar faraj sundal',
    'Violence or self-harm': 'bunuh* membunuh pembunuh* pengganas* bom senapang',
    'Drugs, alcohol or gambling': 'dadah ganja judi berjudi perjudian kasino arak bir mabuk',
    'Hate': 'keling',
  },
};

// Without spaces between words: found anywhere, so each has to be clear alone.
const PARTS = {
  zh: {
    'Swear word or insult': /他妈的|妈的|操你|傻[逼屄瓜]|王八蛋|混蛋|贱人|婊子|白痴|笨蛋|去死|滚蛋|狗屎/g,
    'Sexual content': /色情|裸体|裸照|强奸|做爱|性交|性爱|妓女|卖淫|阴茎|阴道|乳房/g,
    'Violence or self-harm': /杀人|杀死|谋杀|自杀|自残|恐怖分子|炸弹|屠杀|手枪/g,
    'Drugs, alcohol or gambling': /毒品|吸毒|大麻|海洛因|可卡因|冰毒|赌博|赌场|啤酒|白酒|喝醉|酗酒/g,
    'Hate': /支那|纳粹|鬼子/g,
  },
  ja: {
    // "やくそく" (promise) and "バカンス" (holiday) are fine.
    'Swear word or insult': /(?<![ぁ-ん])くそ(?![ぁ-ん])|クソ|糞|馬鹿|バカ(?!ンス)|(?<![ぁ-ん])ばか(?!り)|アホ|死ね|ブス|畜生/g,
    'Sexual content': /セックス|ポルノ|エロ(?!イカ)|ヌード|裸|強姦|レイプ|売春|陰茎|乳房/g,
    'Violence or self-harm': /殺す|殺し|殺人|自殺|自傷|テロ|爆弾|虐殺|拳銃/g,
    'Drugs, alcohol or gambling': /麻薬|大麻|覚醒剤|ヘロイン|コカイン|ギャンブル|賭博|カジノ|ビール|酔っ払/g,
    'Hate': /ナチス|支那/g,
  },
};

const wholeWords = (list) =>
  new RegExp(`(?<!\\p{L})(?:${list.split(' ').map((w) => w.replace('*', '\\p{L}*')).join('|')})(?!\\p{L})`, 'giu');

const LISTS = {
  ...Object.fromEntries(Object.entries(WORDS).map(([code, groups]) =>
    [code, Object.entries(groups).map(([group, list]) => [group, wholeWords(list)])])),
  ...Object.fromEntries(Object.entries(PARTS).map(([code, groups]) => [code, Object.entries(groups)])),
};

// In any language: lessons never send learners to someone or somewhere.
const CONTACT = [
  'Link or contact details',
  /https?:\/\/\S+|www\.\S+|\S+@\S+\.\S+|(?<!\S)@\w{2,}|\b[\w-]+\.(?:com|net|org|my|sg|io|me)\b|\+?\d[\d\s-]{6,}\d/gi,
];

/** Languages with a word list. In others only links and numbers are found. */
export const CHECKED_LANGUAGES = Object.keys(LISTS);

/** What to look at in a text: [{ word, why }], each word once. */
export function flagsIn(code, text) {
  const found = new Map();
  for (const [why, pattern] of [...(LISTS[code] ?? []), CONTACT]) {
    for (const [word] of text.matchAll(pattern)) {
      const key = word.toLowerCase();
      if (!found.has(key)) found.set(key, { word, why });
    }
  }
  return [...found.values()];
}
