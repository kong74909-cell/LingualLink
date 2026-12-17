class Lesson {
  const Lesson(
    this.id,
    this.title,
    this.level,
    this.minutes,
    this.goals,
    this.prompts,
    this.start,
  );
  final String id, title, level;
  final int minutes, start;
  final List<String> goals, prompts;
}

const lessons = [
  Lesson(
    'food',
    'Ordering Food at a Restaurant',
    'Beginner',
    10,
    [
      'Ask for a recommendation',
      'Order one dish and one drink',
      'Ask for the bill',
    ],
    [
      'What would you like to order?',
      'Do you have any recommendations?',
      'How much does this cost?',
    ],
    0,
  ),
  Lesson(
    'directions',
    'Asking for Directions',
    'Beginner',
    8,
    [
      'Ask where the station is',
      'Give directions using two turns',
      'Confirm the route',
    ],
    [
      'Where is the nearest station?',
      'Should I turn left or right?',
      'Can I walk there?',
    ],
    4,
  ),
  Lesson(
    'weekend',
    'Weekend Plans',
    'Beginner',
    8,
    [
      'Describe your weekend',
      'Invite your partner to an activity',
      'Agree on a meeting time',
    ],
    [
      'What do you usually do on Saturdays?',
      'Would you like to see a film?',
      'What time shall we meet?',
    ],
    8,
  ),
  Lesson(
    'travel',
    'Planning a Trip',
    'Intermediate',
    12,
    [
      'Suggest a destination',
      'Compare two transport options',
      'Agree on a budget',
    ],
    [
      'What makes this place worth visiting?',
      'Would you take a train or fly?',
      'How can we spend less?',
    ],
    12,
  ),
  Lesson(
    'opinion',
    'Debating Remote Work',
    'Advanced',
    15,
    [
      'State your view with an example',
      'Challenge an assumption politely',
      'Propose a compromise',
    ],
    [
      'Who benefits most from remote work?',
      'How do teams build trust online?',
      'What would a fair policy look like?',
    ],
    16,
  ),
];

typedef Word = ({String term, String reading, String meaning});

// Each row has five sets of four words in the same order as the lessons.
const _terms = <String, String>{
  'en': 'order|recommendation|bill|delicious|station|left|right|straight ahead|weekend|film|friend|tomorrow|trip|ticket|hotel|budget|work|freedom|trust|compromise',
  'ja': '注文|おすすめ|お会計|美味しい|駅|左|右|まっすぐ|週末|映画|友達|明日|旅行|切符|ホテル|予算|仕事|自由|信頼|妥協',
  'zh': '点餐|推荐|账单|美味|车站|左边|右边|直走|周末|电影|朋友|明天|旅行|车票|酒店|预算|工作|自由|信任|妥协',
  'ko': '주문|추천|계산서|맛있다|역|왼쪽|오른쪽|직진|주말|영화|친구|내일|여행|표|호텔|예산|일|자유|신뢰|타협',
  'ms': 'pesanan|cadangan|bil|sedap|stesen|kiri|kanan|terus ke hadapan|hujung minggu|filem|kawan|esok|perjalanan|tiket|hotel|bajet|kerja|kebebasan|kepercayaan|kompromi',
  'id': 'pesanan|rekomendasi|tagihan|lezat|stasiun|kiri|kanan|lurus|akhir pekan|film|teman|besok|perjalanan|tiket|hotel|anggaran|pekerjaan|kebebasan|kepercayaan|kompromi',
  'es': 'pedido|recomendación|cuenta|delicioso|estación|izquierda|derecha|todo recto|fin de semana|película|amigo|mañana|viaje|billete|hotel|presupuesto|trabajo|libertad|confianza|compromiso',
  'fr': 'commande|recommandation|addition|délicieux|gare|gauche|droite|tout droit|week-end|film|ami|demain|voyage|billet|hôtel|budget|travail|liberté|confiance|compromis',
  'de': 'Bestellung|Empfehlung|Rechnung|köstlich|Bahnhof|links|rechts|geradeaus|Wochenende|Film|Freund|morgen|Reise|Fahrkarte|Hotel|Budget|Arbeit|Freiheit|Vertrauen|Kompromiss',
  'it': 'ordinazione|consiglio|conto|delizioso|stazione|sinistra|destra|sempre dritto|fine settimana|film|amico|domani|viaggio|biglietto|albergo|budget|lavoro|libertà|fiducia|compromesso',
  'pt': 'pedido|recomendação|conta|delicioso|estação|esquerda|direita|em frente|fim de semana|filme|amigo|amanhã|viagem|bilhete|hotel|orçamento|trabalho|liberdade|confiança|compromisso',
  'vi': 'gọi món|gợi ý|hóa đơn|ngon|nhà ga|bên trái|bên phải|đi thẳng|cuối tuần|phim|bạn bè|ngày mai|chuyến đi|vé|khách sạn|ngân sách|công việc|tự do|niềm tin|thỏa hiệp',
  'th': 'สั่งอาหาร|คำแนะนำ|ใบเสร็จ|อร่อย|สถานี|ซ้าย|ขวา|ตรงไป|สุดสัปดาห์|ภาพยนตร์|เพื่อน|พรุ่งนี้|การเดินทาง|ตั๋ว|โรงแรม|งบประมาณ|งาน|อิสระ|ความไว้วางใจ|การประนีประนอม',
  'hi': 'ऑर्डर|सुझाव|बिल|स्वादिष्ट|स्टेशन|बायाँ|दायाँ|सीधे आगे|सप्ताहांत|फ़िल्म|दोस्त|कल|यात्रा|टिकट|होटल|बजट|काम|आज़ादी|भरोसा|समझौता',
  'ta': 'ஆர்டர்|பரிந்துரை|பில்|சுவையான|நிலையம்|இடது|வலது|நேராக|வார இறுதி|திரைப்படம்|நண்பர்|நாளை|பயணம்|பயணச்சீட்டு|விடுதி|செலவுத் திட்டம்|வேலை|சுதந்திரம்|நம்பிக்கை|சமரசம்',
  'ar': 'طلب|توصية|فاتورة|لذيذ|محطة|يسار|يمين|إلى الأمام مباشرة|عطلة نهاية الأسبوع|فيلم|صديق|غدًا|رحلة|تذكرة|فندق|ميزانية|عمل|حرية|ثقة|حل وسط',
};

const _readings = {
  'ja': 'chūmon|osusume|okaikei|oishii|eki|hidari|migi|massugu|shūmatsu|eiga|tomodachi|ashita|ryokō|kippu|hoteru|yosan|shigoto|jiyū|shinrai|dakyō',
  'zh': 'diǎn cān|tuī jiàn|zhàng dān|měi wèi|chē zhàn|zuǒ biān|yòu biān|zhí zǒu|zhōu mò|diàn yǐng|péng you|míng tiān|lǚ xíng|chē piào|jiǔ diàn|yù suàn|gōng zuò|zì yóu|xìn rèn|tuǒ xié',
  'ko': 'jumun|chucheon|gyesanseo|masitda|yeok|oenjjok|oreunjjok|jikjin|jumal|yeonghwa|chingu|naeil|yeohaeng|pyo|hotel|yesan|il|jayu|silloe|tahyeop',
};

List<Word> wordsFor(Lesson lesson, String code, String native) {
  final terms = _terms[code]?.split('|');
  if (terms == null) return [];
  final meanings = (_terms[native == code ? 'en' : native] ?? _terms['en']!)
      .split('|');
  final readings = _readings[code]?.split('|');
  return [
    for (int i = lesson.start; i < lesson.start + 4; i++)
      (term: terms[i], reading: readings?[i] ?? '', meaning: meanings[i]),
  ];
}
