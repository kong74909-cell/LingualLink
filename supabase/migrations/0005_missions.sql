-- LinguaLink · 0005 missions: admins edit and publish learning content
--
-- Run once in the Supabase dashboard after 0001–0004:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- What changes
--   * Conversation missions and vocabulary decks move from the app's code into
--     public.missions. The five missions and the "Restaurant essentials" deck
--     are copied in exactly as the app had them, with the same ids, so the
--     objectives learners already ticked still count.
--   * Admins create drafts, edit them and publish them from the admin panel.
--     The app only ever receives published content.
--   * A mission always has three objectives, so progress stays comparable.
--   * Once published, a mission can be unpublished but not deleted, because
--     learners may have progress and notes on it. At least one mission stays
--     published so the Learn tab and matched calls always have one.
--
-- Access model (as in 0001–0004)
--   * Only the Express API (service-role key) reads this table and calls these
--     functions. RLS is on with no policies; the public key gets nothing.
--   * Every admin change writes to admin_audit_log in the same transaction.

-- Missions ---------------------------------------------------------------------

create table if not exists public.missions (
  id text primary key check (id ~ '^[a-z0-9][a-z0-9-]{1,39}$'),
  kind text not null check (kind in ('mission', 'deck')),
  title text not null check (char_length(title) between 3 and 80),
  level text not null check (level in ('beginner', 'intermediate', 'advanced')),
  minutes smallint not null check (minutes between 1 and 60),
  objectives text[] not null default '{}',
  questions text[] not null default '{}',
  -- {"ja": [{"term": "注文", "reading": "chūmon", "meaning": "order"}], ...}
  vocabulary jsonb not null default '{}'::jsonb check (
    jsonb_typeof(vocabulary) = 'object' and octet_length(vocabulary::text) <= 100000),
  status text not null default 'draft' check (status in ('draft', 'published')),
  position int not null,
  published_at timestamptz,
  first_published_at timestamptz,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz not null default now(),
  constraint missions_shape check (
    (kind = 'mission' and cardinality(objectives) = 3 and cardinality(questions) between 1 and 5)
    or (kind = 'deck' and cardinality(objectives) = 0 and cardinality(questions) = 0)),
  constraint missions_published check ((status = 'published') = (published_at is not null))
);

comment on table public.missions is
  'Conversation missions and vocabulary decks. The app shows rows whose status is published.';

create index if not exists missions_order_idx on public.missions (kind, position);
create index if not exists missions_created_by_idx on public.missions (created_by);
create index if not exists missions_updated_by_idx on public.missions (updated_by);

alter table public.missions enable row level security;
revoke all on public.missions from anon, authenticated;
grant select, insert, update, delete on public.missions to service_role;

-- The content the app shipped with. Meanings are English; the app shows the
-- learner's own language when that language has the same word.
insert into public.missions (
  id, kind, title, level, minutes, objectives, questions, vocabulary,
  status, position, published_at, first_published_at)
values
  ('food', 'mission', 'Ordering Food at a Restaurant', 'beginner', 10, array['Ask for a recommendation', 'Order one dish and one drink', 'Ask for the bill']::text[], array['What would you like to order?', 'Do you have any recommendations?', 'How much does this cost?']::text[], '{"en":[{"term":"order","reading":"","meaning":"order"},{"term":"recommendation","reading":"","meaning":"recommendation"},{"term":"bill","reading":"","meaning":"bill"},{"term":"delicious","reading":"","meaning":"delicious"}],"ja":[{"term":"注文","reading":"chūmon","meaning":"order"},{"term":"おすすめ","reading":"osusume","meaning":"recommendation"},{"term":"お会計","reading":"okaikei","meaning":"bill"},{"term":"美味しい","reading":"oishii","meaning":"delicious"}],"zh":[{"term":"点餐","reading":"diǎn cān","meaning":"order"},{"term":"推荐","reading":"tuī jiàn","meaning":"recommendation"},{"term":"账单","reading":"zhàng dān","meaning":"bill"},{"term":"美味","reading":"měi wèi","meaning":"delicious"}],"ko":[{"term":"주문","reading":"jumun","meaning":"order"},{"term":"추천","reading":"chucheon","meaning":"recommendation"},{"term":"계산서","reading":"gyesanseo","meaning":"bill"},{"term":"맛있다","reading":"masitda","meaning":"delicious"}],"ms":[{"term":"pesanan","reading":"","meaning":"order"},{"term":"cadangan","reading":"","meaning":"recommendation"},{"term":"bil","reading":"","meaning":"bill"},{"term":"sedap","reading":"","meaning":"delicious"}],"id":[{"term":"pesanan","reading":"","meaning":"order"},{"term":"rekomendasi","reading":"","meaning":"recommendation"},{"term":"tagihan","reading":"","meaning":"bill"},{"term":"lezat","reading":"","meaning":"delicious"}],"es":[{"term":"pedido","reading":"","meaning":"order"},{"term":"recomendación","reading":"","meaning":"recommendation"},{"term":"cuenta","reading":"","meaning":"bill"},{"term":"delicioso","reading":"","meaning":"delicious"}],"fr":[{"term":"commande","reading":"","meaning":"order"},{"term":"recommandation","reading":"","meaning":"recommendation"},{"term":"addition","reading":"","meaning":"bill"},{"term":"délicieux","reading":"","meaning":"delicious"}],"de":[{"term":"Bestellung","reading":"","meaning":"order"},{"term":"Empfehlung","reading":"","meaning":"recommendation"},{"term":"Rechnung","reading":"","meaning":"bill"},{"term":"köstlich","reading":"","meaning":"delicious"}],"it":[{"term":"ordinazione","reading":"","meaning":"order"},{"term":"consiglio","reading":"","meaning":"recommendation"},{"term":"conto","reading":"","meaning":"bill"},{"term":"delizioso","reading":"","meaning":"delicious"}],"pt":[{"term":"pedido","reading":"","meaning":"order"},{"term":"recomendação","reading":"","meaning":"recommendation"},{"term":"conta","reading":"","meaning":"bill"},{"term":"delicioso","reading":"","meaning":"delicious"}],"vi":[{"term":"gọi món","reading":"","meaning":"order"},{"term":"gợi ý","reading":"","meaning":"recommendation"},{"term":"hóa đơn","reading":"","meaning":"bill"},{"term":"ngon","reading":"","meaning":"delicious"}],"th":[{"term":"สั่งอาหาร","reading":"","meaning":"order"},{"term":"คำแนะนำ","reading":"","meaning":"recommendation"},{"term":"ใบเสร็จ","reading":"","meaning":"bill"},{"term":"อร่อย","reading":"","meaning":"delicious"}],"hi":[{"term":"ऑर्डर","reading":"","meaning":"order"},{"term":"सुझाव","reading":"","meaning":"recommendation"},{"term":"बिल","reading":"","meaning":"bill"},{"term":"स्वादिष्ट","reading":"","meaning":"delicious"}],"ta":[{"term":"ஆர்டர்","reading":"","meaning":"order"},{"term":"பரிந்துரை","reading":"","meaning":"recommendation"},{"term":"பில்","reading":"","meaning":"bill"},{"term":"சுவையான","reading":"","meaning":"delicious"}],"ar":[{"term":"طلب","reading":"","meaning":"order"},{"term":"توصية","reading":"","meaning":"recommendation"},{"term":"فاتورة","reading":"","meaning":"bill"},{"term":"لذيذ","reading":"","meaning":"delicious"}]}'::jsonb, 'published', 10, now(), now()),
  ('directions', 'mission', 'Asking for Directions', 'beginner', 8, array['Ask where the station is', 'Give directions using two turns', 'Confirm the route']::text[], array['Where is the nearest station?', 'Should I turn left or right?', 'Can I walk there?']::text[], '{"en":[{"term":"station","reading":"","meaning":"station"},{"term":"left","reading":"","meaning":"left"},{"term":"right","reading":"","meaning":"right"},{"term":"straight ahead","reading":"","meaning":"straight ahead"}],"ja":[{"term":"駅","reading":"eki","meaning":"station"},{"term":"左","reading":"hidari","meaning":"left"},{"term":"右","reading":"migi","meaning":"right"},{"term":"まっすぐ","reading":"massugu","meaning":"straight ahead"}],"zh":[{"term":"车站","reading":"chē zhàn","meaning":"station"},{"term":"左边","reading":"zuǒ biān","meaning":"left"},{"term":"右边","reading":"yòu biān","meaning":"right"},{"term":"直走","reading":"zhí zǒu","meaning":"straight ahead"}],"ko":[{"term":"역","reading":"yeok","meaning":"station"},{"term":"왼쪽","reading":"oenjjok","meaning":"left"},{"term":"오른쪽","reading":"oreunjjok","meaning":"right"},{"term":"직진","reading":"jikjin","meaning":"straight ahead"}],"ms":[{"term":"stesen","reading":"","meaning":"station"},{"term":"kiri","reading":"","meaning":"left"},{"term":"kanan","reading":"","meaning":"right"},{"term":"terus ke hadapan","reading":"","meaning":"straight ahead"}],"id":[{"term":"stasiun","reading":"","meaning":"station"},{"term":"kiri","reading":"","meaning":"left"},{"term":"kanan","reading":"","meaning":"right"},{"term":"lurus","reading":"","meaning":"straight ahead"}],"es":[{"term":"estación","reading":"","meaning":"station"},{"term":"izquierda","reading":"","meaning":"left"},{"term":"derecha","reading":"","meaning":"right"},{"term":"todo recto","reading":"","meaning":"straight ahead"}],"fr":[{"term":"gare","reading":"","meaning":"station"},{"term":"gauche","reading":"","meaning":"left"},{"term":"droite","reading":"","meaning":"right"},{"term":"tout droit","reading":"","meaning":"straight ahead"}],"de":[{"term":"Bahnhof","reading":"","meaning":"station"},{"term":"links","reading":"","meaning":"left"},{"term":"rechts","reading":"","meaning":"right"},{"term":"geradeaus","reading":"","meaning":"straight ahead"}],"it":[{"term":"stazione","reading":"","meaning":"station"},{"term":"sinistra","reading":"","meaning":"left"},{"term":"destra","reading":"","meaning":"right"},{"term":"sempre dritto","reading":"","meaning":"straight ahead"}],"pt":[{"term":"estação","reading":"","meaning":"station"},{"term":"esquerda","reading":"","meaning":"left"},{"term":"direita","reading":"","meaning":"right"},{"term":"em frente","reading":"","meaning":"straight ahead"}],"vi":[{"term":"nhà ga","reading":"","meaning":"station"},{"term":"bên trái","reading":"","meaning":"left"},{"term":"bên phải","reading":"","meaning":"right"},{"term":"đi thẳng","reading":"","meaning":"straight ahead"}],"th":[{"term":"สถานี","reading":"","meaning":"station"},{"term":"ซ้าย","reading":"","meaning":"left"},{"term":"ขวา","reading":"","meaning":"right"},{"term":"ตรงไป","reading":"","meaning":"straight ahead"}],"hi":[{"term":"स्टेशन","reading":"","meaning":"station"},{"term":"बायाँ","reading":"","meaning":"left"},{"term":"दायाँ","reading":"","meaning":"right"},{"term":"सीधे आगे","reading":"","meaning":"straight ahead"}],"ta":[{"term":"நிலையம்","reading":"","meaning":"station"},{"term":"இடது","reading":"","meaning":"left"},{"term":"வலது","reading":"","meaning":"right"},{"term":"நேராக","reading":"","meaning":"straight ahead"}],"ar":[{"term":"محطة","reading":"","meaning":"station"},{"term":"يسار","reading":"","meaning":"left"},{"term":"يمين","reading":"","meaning":"right"},{"term":"إلى الأمام مباشرة","reading":"","meaning":"straight ahead"}]}'::jsonb, 'published', 20, now(), now()),
  ('weekend', 'mission', 'Weekend Plans', 'beginner', 8, array['Describe your weekend', 'Invite your partner to an activity', 'Agree on a meeting time']::text[], array['What do you usually do on Saturdays?', 'Would you like to see a film?', 'What time shall we meet?']::text[], '{"en":[{"term":"weekend","reading":"","meaning":"weekend"},{"term":"film","reading":"","meaning":"film"},{"term":"friend","reading":"","meaning":"friend"},{"term":"tomorrow","reading":"","meaning":"tomorrow"}],"ja":[{"term":"週末","reading":"shūmatsu","meaning":"weekend"},{"term":"映画","reading":"eiga","meaning":"film"},{"term":"友達","reading":"tomodachi","meaning":"friend"},{"term":"明日","reading":"ashita","meaning":"tomorrow"}],"zh":[{"term":"周末","reading":"zhōu mò","meaning":"weekend"},{"term":"电影","reading":"diàn yǐng","meaning":"film"},{"term":"朋友","reading":"péng you","meaning":"friend"},{"term":"明天","reading":"míng tiān","meaning":"tomorrow"}],"ko":[{"term":"주말","reading":"jumal","meaning":"weekend"},{"term":"영화","reading":"yeonghwa","meaning":"film"},{"term":"친구","reading":"chingu","meaning":"friend"},{"term":"내일","reading":"naeil","meaning":"tomorrow"}],"ms":[{"term":"hujung minggu","reading":"","meaning":"weekend"},{"term":"filem","reading":"","meaning":"film"},{"term":"kawan","reading":"","meaning":"friend"},{"term":"esok","reading":"","meaning":"tomorrow"}],"id":[{"term":"akhir pekan","reading":"","meaning":"weekend"},{"term":"film","reading":"","meaning":"film"},{"term":"teman","reading":"","meaning":"friend"},{"term":"besok","reading":"","meaning":"tomorrow"}],"es":[{"term":"fin de semana","reading":"","meaning":"weekend"},{"term":"película","reading":"","meaning":"film"},{"term":"amigo","reading":"","meaning":"friend"},{"term":"mañana","reading":"","meaning":"tomorrow"}],"fr":[{"term":"week-end","reading":"","meaning":"weekend"},{"term":"film","reading":"","meaning":"film"},{"term":"ami","reading":"","meaning":"friend"},{"term":"demain","reading":"","meaning":"tomorrow"}],"de":[{"term":"Wochenende","reading":"","meaning":"weekend"},{"term":"Film","reading":"","meaning":"film"},{"term":"Freund","reading":"","meaning":"friend"},{"term":"morgen","reading":"","meaning":"tomorrow"}],"it":[{"term":"fine settimana","reading":"","meaning":"weekend"},{"term":"film","reading":"","meaning":"film"},{"term":"amico","reading":"","meaning":"friend"},{"term":"domani","reading":"","meaning":"tomorrow"}],"pt":[{"term":"fim de semana","reading":"","meaning":"weekend"},{"term":"filme","reading":"","meaning":"film"},{"term":"amigo","reading":"","meaning":"friend"},{"term":"amanhã","reading":"","meaning":"tomorrow"}],"vi":[{"term":"cuối tuần","reading":"","meaning":"weekend"},{"term":"phim","reading":"","meaning":"film"},{"term":"bạn bè","reading":"","meaning":"friend"},{"term":"ngày mai","reading":"","meaning":"tomorrow"}],"th":[{"term":"สุดสัปดาห์","reading":"","meaning":"weekend"},{"term":"ภาพยนตร์","reading":"","meaning":"film"},{"term":"เพื่อน","reading":"","meaning":"friend"},{"term":"พรุ่งนี้","reading":"","meaning":"tomorrow"}],"hi":[{"term":"सप्ताहांत","reading":"","meaning":"weekend"},{"term":"फ़िल्म","reading":"","meaning":"film"},{"term":"दोस्त","reading":"","meaning":"friend"},{"term":"कल","reading":"","meaning":"tomorrow"}],"ta":[{"term":"வார இறுதி","reading":"","meaning":"weekend"},{"term":"திரைப்படம்","reading":"","meaning":"film"},{"term":"நண்பர்","reading":"","meaning":"friend"},{"term":"நாளை","reading":"","meaning":"tomorrow"}],"ar":[{"term":"عطلة نهاية الأسبوع","reading":"","meaning":"weekend"},{"term":"فيلم","reading":"","meaning":"film"},{"term":"صديق","reading":"","meaning":"friend"},{"term":"غدًا","reading":"","meaning":"tomorrow"}]}'::jsonb, 'published', 30, now(), now()),
  ('travel', 'mission', 'Planning a Trip', 'intermediate', 12, array['Suggest a destination', 'Compare two transport options', 'Agree on a budget']::text[], array['What makes this place worth visiting?', 'Would you take a train or fly?', 'How can we spend less?']::text[], '{"en":[{"term":"trip","reading":"","meaning":"trip"},{"term":"ticket","reading":"","meaning":"ticket"},{"term":"hotel","reading":"","meaning":"hotel"},{"term":"budget","reading":"","meaning":"budget"}],"ja":[{"term":"旅行","reading":"ryokō","meaning":"trip"},{"term":"切符","reading":"kippu","meaning":"ticket"},{"term":"ホテル","reading":"hoteru","meaning":"hotel"},{"term":"予算","reading":"yosan","meaning":"budget"}],"zh":[{"term":"旅行","reading":"lǚ xíng","meaning":"trip"},{"term":"车票","reading":"chē piào","meaning":"ticket"},{"term":"酒店","reading":"jiǔ diàn","meaning":"hotel"},{"term":"预算","reading":"yù suàn","meaning":"budget"}],"ko":[{"term":"여행","reading":"yeohaeng","meaning":"trip"},{"term":"표","reading":"pyo","meaning":"ticket"},{"term":"호텔","reading":"hotel","meaning":"hotel"},{"term":"예산","reading":"yesan","meaning":"budget"}],"ms":[{"term":"perjalanan","reading":"","meaning":"trip"},{"term":"tiket","reading":"","meaning":"ticket"},{"term":"hotel","reading":"","meaning":"hotel"},{"term":"bajet","reading":"","meaning":"budget"}],"id":[{"term":"perjalanan","reading":"","meaning":"trip"},{"term":"tiket","reading":"","meaning":"ticket"},{"term":"hotel","reading":"","meaning":"hotel"},{"term":"anggaran","reading":"","meaning":"budget"}],"es":[{"term":"viaje","reading":"","meaning":"trip"},{"term":"billete","reading":"","meaning":"ticket"},{"term":"hotel","reading":"","meaning":"hotel"},{"term":"presupuesto","reading":"","meaning":"budget"}],"fr":[{"term":"voyage","reading":"","meaning":"trip"},{"term":"billet","reading":"","meaning":"ticket"},{"term":"hôtel","reading":"","meaning":"hotel"},{"term":"budget","reading":"","meaning":"budget"}],"de":[{"term":"Reise","reading":"","meaning":"trip"},{"term":"Fahrkarte","reading":"","meaning":"ticket"},{"term":"Hotel","reading":"","meaning":"hotel"},{"term":"Budget","reading":"","meaning":"budget"}],"it":[{"term":"viaggio","reading":"","meaning":"trip"},{"term":"biglietto","reading":"","meaning":"ticket"},{"term":"albergo","reading":"","meaning":"hotel"},{"term":"budget","reading":"","meaning":"budget"}],"pt":[{"term":"viagem","reading":"","meaning":"trip"},{"term":"bilhete","reading":"","meaning":"ticket"},{"term":"hotel","reading":"","meaning":"hotel"},{"term":"orçamento","reading":"","meaning":"budget"}],"vi":[{"term":"chuyến đi","reading":"","meaning":"trip"},{"term":"vé","reading":"","meaning":"ticket"},{"term":"khách sạn","reading":"","meaning":"hotel"},{"term":"ngân sách","reading":"","meaning":"budget"}],"th":[{"term":"การเดินทาง","reading":"","meaning":"trip"},{"term":"ตั๋ว","reading":"","meaning":"ticket"},{"term":"โรงแรม","reading":"","meaning":"hotel"},{"term":"งบประมาณ","reading":"","meaning":"budget"}],"hi":[{"term":"यात्रा","reading":"","meaning":"trip"},{"term":"टिकट","reading":"","meaning":"ticket"},{"term":"होटल","reading":"","meaning":"hotel"},{"term":"बजट","reading":"","meaning":"budget"}],"ta":[{"term":"பயணம்","reading":"","meaning":"trip"},{"term":"பயணச்சீட்டு","reading":"","meaning":"ticket"},{"term":"விடுதி","reading":"","meaning":"hotel"},{"term":"செலவுத் திட்டம்","reading":"","meaning":"budget"}],"ar":[{"term":"رحلة","reading":"","meaning":"trip"},{"term":"تذكرة","reading":"","meaning":"ticket"},{"term":"فندق","reading":"","meaning":"hotel"},{"term":"ميزانية","reading":"","meaning":"budget"}]}'::jsonb, 'published', 40, now(), now()),
  ('opinion', 'mission', 'Debating Remote Work', 'advanced', 15, array['State your view with an example', 'Challenge an assumption politely', 'Propose a compromise']::text[], array['Who benefits most from remote work?', 'How do teams build trust online?', 'What would a fair policy look like?']::text[], '{"en":[{"term":"work","reading":"","meaning":"work"},{"term":"freedom","reading":"","meaning":"freedom"},{"term":"trust","reading":"","meaning":"trust"},{"term":"compromise","reading":"","meaning":"compromise"}],"ja":[{"term":"仕事","reading":"shigoto","meaning":"work"},{"term":"自由","reading":"jiyū","meaning":"freedom"},{"term":"信頼","reading":"shinrai","meaning":"trust"},{"term":"妥協","reading":"dakyō","meaning":"compromise"}],"zh":[{"term":"工作","reading":"gōng zuò","meaning":"work"},{"term":"自由","reading":"zì yóu","meaning":"freedom"},{"term":"信任","reading":"xìn rèn","meaning":"trust"},{"term":"妥协","reading":"tuǒ xié","meaning":"compromise"}],"ko":[{"term":"일","reading":"il","meaning":"work"},{"term":"자유","reading":"jayu","meaning":"freedom"},{"term":"신뢰","reading":"silloe","meaning":"trust"},{"term":"타협","reading":"tahyeop","meaning":"compromise"}],"ms":[{"term":"kerja","reading":"","meaning":"work"},{"term":"kebebasan","reading":"","meaning":"freedom"},{"term":"kepercayaan","reading":"","meaning":"trust"},{"term":"kompromi","reading":"","meaning":"compromise"}],"id":[{"term":"pekerjaan","reading":"","meaning":"work"},{"term":"kebebasan","reading":"","meaning":"freedom"},{"term":"kepercayaan","reading":"","meaning":"trust"},{"term":"kompromi","reading":"","meaning":"compromise"}],"es":[{"term":"trabajo","reading":"","meaning":"work"},{"term":"libertad","reading":"","meaning":"freedom"},{"term":"confianza","reading":"","meaning":"trust"},{"term":"compromiso","reading":"","meaning":"compromise"}],"fr":[{"term":"travail","reading":"","meaning":"work"},{"term":"liberté","reading":"","meaning":"freedom"},{"term":"confiance","reading":"","meaning":"trust"},{"term":"compromis","reading":"","meaning":"compromise"}],"de":[{"term":"Arbeit","reading":"","meaning":"work"},{"term":"Freiheit","reading":"","meaning":"freedom"},{"term":"Vertrauen","reading":"","meaning":"trust"},{"term":"Kompromiss","reading":"","meaning":"compromise"}],"it":[{"term":"lavoro","reading":"","meaning":"work"},{"term":"libertà","reading":"","meaning":"freedom"},{"term":"fiducia","reading":"","meaning":"trust"},{"term":"compromesso","reading":"","meaning":"compromise"}],"pt":[{"term":"trabalho","reading":"","meaning":"work"},{"term":"liberdade","reading":"","meaning":"freedom"},{"term":"confiança","reading":"","meaning":"trust"},{"term":"compromisso","reading":"","meaning":"compromise"}],"vi":[{"term":"công việc","reading":"","meaning":"work"},{"term":"tự do","reading":"","meaning":"freedom"},{"term":"niềm tin","reading":"","meaning":"trust"},{"term":"thỏa hiệp","reading":"","meaning":"compromise"}],"th":[{"term":"งาน","reading":"","meaning":"work"},{"term":"อิสระ","reading":"","meaning":"freedom"},{"term":"ความไว้วางใจ","reading":"","meaning":"trust"},{"term":"การประนีประนอม","reading":"","meaning":"compromise"}],"hi":[{"term":"काम","reading":"","meaning":"work"},{"term":"आज़ादी","reading":"","meaning":"freedom"},{"term":"भरोसा","reading":"","meaning":"trust"},{"term":"समझौता","reading":"","meaning":"compromise"}],"ta":[{"term":"வேலை","reading":"","meaning":"work"},{"term":"சுதந்திரம்","reading":"","meaning":"freedom"},{"term":"நம்பிக்கை","reading":"","meaning":"trust"},{"term":"சமரசம்","reading":"","meaning":"compromise"}],"ar":[{"term":"عمل","reading":"","meaning":"work"},{"term":"حرية","reading":"","meaning":"freedom"},{"term":"ثقة","reading":"","meaning":"trust"},{"term":"حل وسط","reading":"","meaning":"compromise"}]}'::jsonb, 'published', 50, now(), now()),
  ('restaurant-essentials', 'deck', 'Restaurant essentials', 'beginner', 5, array[]::text[], array[]::text[], '{"en":[{"term":"order","reading":"","meaning":"order"},{"term":"recommendation","reading":"","meaning":"recommendation"},{"term":"bill","reading":"","meaning":"bill"},{"term":"delicious","reading":"","meaning":"delicious"}],"ja":[{"term":"注文","reading":"chūmon","meaning":"order"},{"term":"おすすめ","reading":"osusume","meaning":"recommendation"},{"term":"お会計","reading":"okaikei","meaning":"bill"},{"term":"美味しい","reading":"oishii","meaning":"delicious"}],"zh":[{"term":"点餐","reading":"diǎn cān","meaning":"order"},{"term":"推荐","reading":"tuī jiàn","meaning":"recommendation"},{"term":"账单","reading":"zhàng dān","meaning":"bill"},{"term":"美味","reading":"měi wèi","meaning":"delicious"}],"ko":[{"term":"주문","reading":"jumun","meaning":"order"},{"term":"추천","reading":"chucheon","meaning":"recommendation"},{"term":"계산서","reading":"gyesanseo","meaning":"bill"},{"term":"맛있다","reading":"masitda","meaning":"delicious"}],"ms":[{"term":"pesanan","reading":"","meaning":"order"},{"term":"cadangan","reading":"","meaning":"recommendation"},{"term":"bil","reading":"","meaning":"bill"},{"term":"sedap","reading":"","meaning":"delicious"}],"id":[{"term":"pesanan","reading":"","meaning":"order"},{"term":"rekomendasi","reading":"","meaning":"recommendation"},{"term":"tagihan","reading":"","meaning":"bill"},{"term":"lezat","reading":"","meaning":"delicious"}],"es":[{"term":"pedido","reading":"","meaning":"order"},{"term":"recomendación","reading":"","meaning":"recommendation"},{"term":"cuenta","reading":"","meaning":"bill"},{"term":"delicioso","reading":"","meaning":"delicious"}],"fr":[{"term":"commande","reading":"","meaning":"order"},{"term":"recommandation","reading":"","meaning":"recommendation"},{"term":"addition","reading":"","meaning":"bill"},{"term":"délicieux","reading":"","meaning":"delicious"}],"de":[{"term":"Bestellung","reading":"","meaning":"order"},{"term":"Empfehlung","reading":"","meaning":"recommendation"},{"term":"Rechnung","reading":"","meaning":"bill"},{"term":"köstlich","reading":"","meaning":"delicious"}],"it":[{"term":"ordinazione","reading":"","meaning":"order"},{"term":"consiglio","reading":"","meaning":"recommendation"},{"term":"conto","reading":"","meaning":"bill"},{"term":"delizioso","reading":"","meaning":"delicious"}],"pt":[{"term":"pedido","reading":"","meaning":"order"},{"term":"recomendação","reading":"","meaning":"recommendation"},{"term":"conta","reading":"","meaning":"bill"},{"term":"delicioso","reading":"","meaning":"delicious"}],"vi":[{"term":"gọi món","reading":"","meaning":"order"},{"term":"gợi ý","reading":"","meaning":"recommendation"},{"term":"hóa đơn","reading":"","meaning":"bill"},{"term":"ngon","reading":"","meaning":"delicious"}],"th":[{"term":"สั่งอาหาร","reading":"","meaning":"order"},{"term":"คำแนะนำ","reading":"","meaning":"recommendation"},{"term":"ใบเสร็จ","reading":"","meaning":"bill"},{"term":"อร่อย","reading":"","meaning":"delicious"}],"hi":[{"term":"ऑर्डर","reading":"","meaning":"order"},{"term":"सुझाव","reading":"","meaning":"recommendation"},{"term":"बिल","reading":"","meaning":"bill"},{"term":"स्वादिष्ट","reading":"","meaning":"delicious"}],"ta":[{"term":"ஆர்டர்","reading":"","meaning":"order"},{"term":"பரிந்துரை","reading":"","meaning":"recommendation"},{"term":"பில்","reading":"","meaning":"bill"},{"term":"சுவையான","reading":"","meaning":"delicious"}],"ar":[{"term":"طلب","reading":"","meaning":"order"},{"term":"توصية","reading":"","meaning":"recommendation"},{"term":"فاتورة","reading":"","meaning":"bill"},{"term":"لذيذ","reading":"","meaning":"delicious"}]}'::jsonb, 'published', 60, now(), now()),
  ('getting-around', 'deck', 'Getting around', 'beginner', 5, array[]::text[], array[]::text[], '{"en":[{"term":"station","reading":"","meaning":"station"},{"term":"left","reading":"","meaning":"left"},{"term":"right","reading":"","meaning":"right"},{"term":"straight ahead","reading":"","meaning":"straight ahead"}],"ja":[{"term":"駅","reading":"eki","meaning":"station"},{"term":"左","reading":"hidari","meaning":"left"},{"term":"右","reading":"migi","meaning":"right"},{"term":"まっすぐ","reading":"massugu","meaning":"straight ahead"}],"zh":[{"term":"车站","reading":"chē zhàn","meaning":"station"},{"term":"左边","reading":"zuǒ biān","meaning":"left"},{"term":"右边","reading":"yòu biān","meaning":"right"},{"term":"直走","reading":"zhí zǒu","meaning":"straight ahead"}],"ko":[{"term":"역","reading":"yeok","meaning":"station"},{"term":"왼쪽","reading":"oenjjok","meaning":"left"},{"term":"오른쪽","reading":"oreunjjok","meaning":"right"},{"term":"직진","reading":"jikjin","meaning":"straight ahead"}],"ms":[{"term":"stesen","reading":"","meaning":"station"},{"term":"kiri","reading":"","meaning":"left"},{"term":"kanan","reading":"","meaning":"right"},{"term":"terus ke hadapan","reading":"","meaning":"straight ahead"}],"id":[{"term":"stasiun","reading":"","meaning":"station"},{"term":"kiri","reading":"","meaning":"left"},{"term":"kanan","reading":"","meaning":"right"},{"term":"lurus","reading":"","meaning":"straight ahead"}],"es":[{"term":"estación","reading":"","meaning":"station"},{"term":"izquierda","reading":"","meaning":"left"},{"term":"derecha","reading":"","meaning":"right"},{"term":"todo recto","reading":"","meaning":"straight ahead"}],"fr":[{"term":"gare","reading":"","meaning":"station"},{"term":"gauche","reading":"","meaning":"left"},{"term":"droite","reading":"","meaning":"right"},{"term":"tout droit","reading":"","meaning":"straight ahead"}],"de":[{"term":"Bahnhof","reading":"","meaning":"station"},{"term":"links","reading":"","meaning":"left"},{"term":"rechts","reading":"","meaning":"right"},{"term":"geradeaus","reading":"","meaning":"straight ahead"}],"it":[{"term":"stazione","reading":"","meaning":"station"},{"term":"sinistra","reading":"","meaning":"left"},{"term":"destra","reading":"","meaning":"right"},{"term":"sempre dritto","reading":"","meaning":"straight ahead"}],"pt":[{"term":"estação","reading":"","meaning":"station"},{"term":"esquerda","reading":"","meaning":"left"},{"term":"direita","reading":"","meaning":"right"},{"term":"em frente","reading":"","meaning":"straight ahead"}],"vi":[{"term":"nhà ga","reading":"","meaning":"station"},{"term":"bên trái","reading":"","meaning":"left"},{"term":"bên phải","reading":"","meaning":"right"},{"term":"đi thẳng","reading":"","meaning":"straight ahead"}],"th":[{"term":"สถานี","reading":"","meaning":"station"},{"term":"ซ้าย","reading":"","meaning":"left"},{"term":"ขวา","reading":"","meaning":"right"},{"term":"ตรงไป","reading":"","meaning":"straight ahead"}],"hi":[{"term":"स्टेशन","reading":"","meaning":"station"},{"term":"बायाँ","reading":"","meaning":"left"},{"term":"दायाँ","reading":"","meaning":"right"},{"term":"सीधे आगे","reading":"","meaning":"straight ahead"}],"ta":[{"term":"நிலையம்","reading":"","meaning":"station"},{"term":"இடது","reading":"","meaning":"left"},{"term":"வலது","reading":"","meaning":"right"},{"term":"நேராக","reading":"","meaning":"straight ahead"}],"ar":[{"term":"محطة","reading":"","meaning":"station"},{"term":"يسار","reading":"","meaning":"left"},{"term":"يمين","reading":"","meaning":"right"},{"term":"إلى الأمام مباشرة","reading":"","meaning":"straight ahead"}]}'::jsonb, 'draft', 70, null, null)

on conflict (id) do nothing;

-- Audit log: mission changes -------------------------------------------------

alter table public.admin_audit_log drop constraint if exists admin_audit_log_action_check;
alter table public.admin_audit_log add constraint admin_audit_log_action_check check (action in (
  'suspend', 'lift_suspension',
  'report_reviewing', 'report_resolved', 'report_dismissed', 'report_reopened',
  'mission_created', 'mission_updated', 'mission_published', 'mission_unpublished', 'mission_deleted'
));

-- Admin reads --------------------------------------------------------------------

-- Every mission and deck, drafts included, plus the languages vocabulary can use.
create or replace function public.admin_list_missions()
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'items', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id,
        'kind', m.kind,
        'title', m.title,
        'level', m.level,
        'minutes', m.minutes,
        'status', m.status,
        'publishedAt', m.published_at,
        'updatedAt', m.updated_at,
        'canDelete', m.first_published_at is null,
        'languages', (select count(*) from jsonb_object_keys(m.vocabulary)),
        'words', (select coalesce(sum(jsonb_array_length(v)), 0)
                    from jsonb_each(m.vocabulary) as e(k, v)))
        order by m.kind = 'deck', m.position)
      from public.missions m), '[]'::jsonb),
    'languages', coalesce((
      select jsonb_agg(jsonb_build_object('code', l.code, 'name', l.name)
        order by l.sort_order, l.name)
      from public.languages l
      where l.is_active), '[]'::jsonb)
  );
$$;

create or replace function public.admin_get_mission(p_id text)
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', m.id,
    'kind', m.kind,
    'title', m.title,
    'level', m.level,
    'minutes', m.minutes,
    'objectives', to_jsonb(m.objectives),
    'questions', to_jsonb(m.questions),
    'vocabulary', m.vocabulary,
    'status', m.status,
    'publishedAt', m.published_at,
    'canDelete', m.first_published_at is null,
    'createdAt', m.created_at,
    'updatedAt', m.updated_at,
    'updatedBy', u.display_name,
    'history', coalesce((
      select jsonb_agg(jsonb_build_object(
        'at', l.created_at, 'action', l.action, 'admin', a.display_name)
        order by l.created_at desc)
      from public.admin_audit_log l
      left join public.profiles a on a.id = l.admin_id
      where l.action like 'mission\_%' and l.details ->> 'missionId' = m.id), '[]'::jsonb)
  )
  from public.missions m
  left join public.profiles u on u.id = m.updated_by
  where m.id = p_id;
$$;

-- Admin writes (one transaction each, each logged) -------------------------------

-- Creates a draft when p_id is null, otherwise updates the content. The id is
-- made from the title and never changes, because progress is stored under it.
create or replace function public.admin_save_mission(
  p_admin uuid,
  p_id text,
  p_mission jsonb
)
returns text
language plpgsql
set search_path = ''
as $$
declare
  v_id text := p_id;
  v_kind text := p_mission ->> 'kind';
  v_title text := btrim(p_mission ->> 'title');
  v_objectives text[] := array(
    select x from jsonb_array_elements_text(coalesce(p_mission -> 'objectives', '[]')) with ordinality t(x, n)
    order by n);
  v_questions text[] := array(
    select x from jsonb_array_elements_text(coalesce(p_mission -> 'questions', '[]')) with ordinality t(x, n)
    order by n);
  v_base text;
  v_n int := 1;
begin
  if v_id is null then
    v_base := btrim(left(btrim(regexp_replace(lower(v_title), '[^a-z0-9]+', '-', 'g'), '-'), 36), '-');
    if char_length(v_base) < 2 then
      v_base := v_kind;
    end if;
    v_id := v_base;
    while exists (select 1 from public.missions where id = v_id) loop
      v_n := v_n + 1;
      v_id := v_base || '-' || v_n;
    end loop;

    insert into public.missions (
      id, kind, title, level, minutes, objectives, questions, vocabulary,
      position, created_by, updated_by)
    values (
      v_id, v_kind, v_title, p_mission ->> 'level', (p_mission ->> 'minutes')::smallint,
      v_objectives, v_questions, coalesce(p_mission -> 'vocabulary', '{}'),
      coalesce((select max(position) from public.missions), 0) + 10, p_admin, p_admin);

    insert into public.admin_audit_log (admin_id, action, details)
    values (p_admin, 'mission_created',
            jsonb_build_object('missionId', v_id, 'title', v_title, 'kind', v_kind));
    return v_id;
  end if;

  update public.missions
     set title = v_title,
         level = p_mission ->> 'level',
         minutes = (p_mission ->> 'minutes')::smallint,
         objectives = v_objectives,
         questions = v_questions,
         vocabulary = coalesce(p_mission -> 'vocabulary', '{}'),
         updated_by = p_admin,
         updated_at = now()
   where id = v_id and kind = v_kind;
  if not found then
    if exists (select 1 from public.missions where id = v_id) then
      raise exception 'mission_kind_locked';
    end if;
    raise exception 'mission_not_found';
  end if;

  insert into public.admin_audit_log (admin_id, action, details)
  values (p_admin, 'mission_updated',
          jsonb_build_object('missionId', v_id, 'title', v_title, 'kind', v_kind));
  return v_id;
end;
$$;

create or replace function public.admin_set_mission_status(
  p_admin uuid,
  p_id text,
  p_status text
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_row public.missions;
begin
  if p_status not in ('draft', 'published') then
    raise exception 'invalid_status';
  end if;

  -- Lock the published missions too, so two admins cannot unpublish the last
  -- two at the same moment.
  perform 1 from public.missions where status = 'published' and kind = 'mission' for update;
  select * into v_row from public.missions where id = p_id for update;
  if not found then
    raise exception 'mission_not_found';
  end if;
  if v_row.status = p_status then
    return;
  end if;
  if p_status = 'draft' and v_row.kind = 'mission' and not exists (
    select 1 from public.missions where kind = 'mission' and status = 'published' and id <> p_id
  ) then
    raise exception 'last_mission';
  end if;

  update public.missions
     set status = p_status,
         published_at = case when p_status = 'published' then now() end,
         first_published_at = coalesce(first_published_at,
                                       case when p_status = 'published' then now() end),
         updated_by = p_admin,
         updated_at = now()
   where id = p_id;

  insert into public.admin_audit_log (admin_id, action, details)
  values (p_admin,
          case when p_status = 'published' then 'mission_published' else 'mission_unpublished' end,
          jsonb_build_object('missionId', p_id, 'title', v_row.title, 'kind', v_row.kind));
end;
$$;

-- Only drafts that were never published: learners may have progress on the rest.
create or replace function public.admin_delete_mission(p_admin uuid, p_id text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_row public.missions;
begin
  select * into v_row from public.missions where id = p_id for update;
  if not found then
    raise exception 'mission_not_found';
  end if;
  if v_row.first_published_at is not null then
    raise exception 'mission_published';
  end if;

  delete from public.missions where id = p_id;

  insert into public.admin_audit_log (admin_id, action, details)
  values (p_admin, 'mission_deleted',
          jsonb_build_object('missionId', p_id, 'title', v_row.title, 'kind', v_row.kind));
end;
$$;

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.admin_list_missions()',
    'public.admin_get_mission(text)',
    'public.admin_save_mission(uuid, text, jsonb)',
    'public.admin_set_mission_status(uuid, text, text)',
    'public.admin_delete_mission(uuid, text)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;
