-- LinguaLink · reference lists
-- Run after migrations/0001_accounts.sql. Safe to run again.

insert into public.languages (code, name, native_name, sort_order) values
  ('en', 'English', 'English', 10),
  ('ms', 'Malay', 'Bahasa Melayu', 20),
  ('zh', 'Mandarin', '中文', 30),
  ('ta', 'Tamil', 'தமிழ்', 40),
  ('ja', 'Japanese', '日本語', 50),
  ('ko', 'Korean', '한국어', 60),
  ('es', 'Spanish', 'Español', 70),
  ('fr', 'French', 'Français', 80),
  ('de', 'German', 'Deutsch', 90),
  ('id', 'Indonesian', 'Bahasa Indonesia', 100),
  ('th', 'Thai', 'ไทย', 110),
  ('vi', 'Vietnamese', 'Tiếng Việt', 120),
  ('ar', 'Arabic', 'العربية', 130),
  ('hi', 'Hindi', 'हिन्दी', 140),
  ('it', 'Italian', 'Italiano', 150),
  ('pt', 'Portuguese', 'Português', 160)
on conflict (code) do nothing;

insert into public.proficiency_levels (code, label, rank, kind) values
  ('beginner', 'Beginner', 1, 'learning'),
  ('intermediate', 'Intermediate', 2, 'learning'),
  ('advanced', 'Advanced', 3, 'learning'),
  ('fluent', 'Fluent', 4, 'speaking'),
  ('native', 'Native', 5, 'speaking')
on conflict (code) do nothing;

insert into public.interests (slug, label) values
  ('travel', 'Travel'),
  ('food', 'Food'),
  ('music', 'Music'),
  ('anime', 'Anime'),
  ('movies', 'Movies & TV'),
  ('gaming', 'Gaming'),
  ('tech', 'Tech'),
  ('sports', 'Sports'),
  ('books', 'Books'),
  ('art', 'Art & design'),
  ('business', 'Business'),
  ('science', 'Science'),
  ('fitness', 'Fitness'),
  ('photography', 'Photography'),
  ('fashion', 'Fashion'),
  ('daily-life', 'Daily life')
on conflict (slug) do nothing;

insert into public.learning_goals (slug, label, sort_order) values
  ('travel', 'Travel', 10),
  ('career', 'Career', 20),
  ('study', 'School or university', 30),
  ('friends', 'Make friends', 40),
  ('culture', 'Culture and media', 50),
  ('exam', 'Pass an exam', 60)
on conflict (slug) do nothing;
