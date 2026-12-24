-- LinguaLink · 0018 course review: admins can check and correct the content
--
-- Run once in the Supabase dashboard after 0001–0017:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- How it works
--   * content_reviews says who checked a word, sentence, mission or deck, in
--     which language, and whether it was fine. One row per item and language,
--     because someone who reads Malay cannot judge the Japanese.
--   * A check belongs to one version of the text. The API works the version
--     out from the text itself, so any change, also one made in the Table
--     Editor, makes the item "not checked" again.
--   * Words and sentences can be changed from the admin panel. The API checks
--     the rules in "Course content" in README.md, and the function below saves
--     only if the unit is still as the API read it.
--   * What a text was before a change is kept in admin_audit_log, for words
--     and sentences and from now on for missions and decks too.
--
-- Access model
--   * As in 0001–0017, only the Express API (service-role key) reads this
--     table and calls these functions. RLS is on with no policies.
--   * Every change of content is logged in the same transaction. Checks are
--     not: content_reviews already says who made them and when.

create table if not exists public.content_reviews (
  kind text not null check (kind in ('word', 'sentence', 'mission')),
  -- "<unit id>:<position>" for words and sentences, or the id of the mission.
  item_id text not null check (char_length(item_id) between 1 and 60),
  language_code text not null check (language_code ~ '^[a-z]{2,3}$'),
  version text not null check (version ~ '^[0-9a-f]{16}$'),
  status text not null check (status in ('ok', 'change')),
  note text check (char_length(btrim(note)) between 1 and 500),
  reviewed_by uuid references public.profiles (id) on delete set null,
  reviewed_at timestamptz not null default now(),
  primary key (kind, item_id, language_code),
  -- "Needs a change" always says what is wrong.
  constraint content_reviews_note check ((status = 'change') = (note is not null))
);

comment on table public.content_reviews is
  'Who checked which course text in which language. Counts only while the version is still the same.';

create index if not exists content_reviews_reviewed_by_idx on public.content_reviews (reviewed_by);

alter table public.content_reviews enable row level security;
revoke all on public.content_reviews from anon, authenticated;
grant select, insert, update, delete on public.content_reviews to service_role;

-- Audit log: content -------------------------------------------------------------

alter table public.admin_audit_log drop constraint if exists admin_audit_log_action_check;
alter table public.admin_audit_log add constraint admin_audit_log_action_check check (action in (
  'suspend', 'lift_suspension',
  'report_reviewing', 'report_resolved', 'report_dismissed', 'report_reopened',
  'mission_created', 'mission_updated', 'mission_published', 'mission_unpublished', 'mission_deleted',
  'appeal_approved', 'appeal_rejected',
  'announcement_sent', 'announcement_withdrawn',
  'warn',
  'matching_paused', 'matching_message_changed', 'matching_resumed',
  'content_updated'
));

-- The fields of p_old that are different in p_new, with their old values.
create or replace function public.changed_fields(p_old jsonb, p_new jsonb)
returns jsonb
language sql immutable
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(o.key, o.value), '{}')
  from jsonb_each(p_old) o
  where p_new -> o.key is distinct from o.value;
$$;

-- Reads ----------------------------------------------------------------------------

-- Everything learners can read in Learn and in missions, and every check.
create or replace function public.admin_content()
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'languages', coalesce((
      select jsonb_agg(jsonb_build_object('code', l.code, 'name', l.name) order by l.sort_order, l.name)
      from public.languages l), '[]'),
    'units', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', u.id, 'level', u.level, 'title', u.title, 'emoji', u.emoji,
        'words', coalesce((
          select jsonb_agg(to_jsonb(w) - 'unit_id' order by w.position)
          from public.course_words w where w.unit_id = u.id), '[]'),
        'sentences', coalesce((
          select jsonb_agg(to_jsonb(s) - 'unit_id' order by s.position)
          from public.course_sentences s where s.unit_id = u.id), '[]'))
        order by u.position)
      from public.course_units u), '[]'),
    'missions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id, 'kind', m.kind, 'title', m.title, 'level', m.level, 'status', m.status,
        'objectives', to_jsonb(m.objectives), 'questions', to_jsonb(m.questions),
        'vocabulary', m.vocabulary)
        order by m.kind = 'deck', m.position)
      from public.missions m), '[]'),
    'reviews', coalesce((
      select jsonb_agg(jsonb_build_object(
        'kind', r.kind, 'id', r.item_id, 'language', r.language_code, 'version', r.version,
        'status', r.status, 'note', r.note, 'by', p.display_name, 'at', r.reviewed_at))
      from public.content_reviews r
      left join public.profiles p on p.id = r.reviewed_by), '[]')
  );
$$;

-- The last changes of one item, newest first, with what it was before each.
create or replace function public.admin_content_history(p_kind text, p_item text)
returns jsonb
language sql stable
set search_path = ''
as $$
  select coalesce(jsonb_agg(t.entry order by t.id desc), '[]')
  from (
    select l.id, jsonb_build_object(
      'id', l.id, 'at', l.created_at, 'by', a.display_name, 'before', l.details -> 'before') as entry
    from public.admin_audit_log l
    left join public.profiles a on a.id = l.admin_id
    where case when p_kind = 'mission'
               then l.action = 'mission_updated' and l.details ->> 'missionId' = p_item
               else l.action = 'content_updated' and l.details ->> 'item' = p_kind || ':' || p_item end
      and l.details -> 'before' <> '{}'
    order by l.id desc
    limit 20) t;
$$;

-- Writes ---------------------------------------------------------------------------

-- Marks items in one language, or takes the mark away when p_status is null.
-- p_items is [{"kind": "word", "id": "food:3", "version": "…"}, …]. Returns
-- the check as admin_content() gives it.
create or replace function public.admin_review_content(
  p_admin uuid,
  p_language text,
  p_status text,
  p_note text,
  p_items jsonb
)
returns jsonb
language plpgsql
set search_path = ''
as $$
begin
  if p_status is null then
    delete from public.content_reviews r
     using jsonb_to_recordset(p_items) as i (kind text, id text)
     where r.kind = i.kind and r.item_id = i.id and r.language_code = p_language;
    return null;
  end if;

  insert into public.content_reviews
    (kind, item_id, language_code, version, status, note, reviewed_by)
  select i.kind, i.id, p_language, i.version, p_status, nullif(btrim(p_note), ''), p_admin
  from jsonb_to_recordset(p_items) as i (kind text, id text, version text)
  on conflict (kind, item_id, language_code) do update
    set version = excluded.version, status = excluded.status, note = excluded.note,
        reviewed_by = excluded.reviewed_by, reviewed_at = excluded.reviewed_at;

  return jsonb_build_object(
    'status', p_status, 'note', nullif(btrim(p_note), ''), 'at', now(),
    'by', (select display_name from public.profiles where id = p_admin));
end;
$$;

-- Changes one word or sentence. p_before is every word (or sentence) of the
-- unit as the API read it when it checked the rules. If the unit changed since
-- then, nothing is saved. Returns false when there was nothing to change.
create or replace function public.admin_save_course_text(
  p_admin uuid,
  p_kind text,
  p_unit text,
  p_position int,
  p_before jsonb,
  p_after jsonb
)
returns boolean
language plpgsql
set search_path = ''
as $$
declare
  v_unit jsonb;
  v_old jsonb;
begin
  -- One change to a unit at a time.
  perform 1 from public.course_units where id = p_unit for update;
  if p_kind = 'word' then
    select jsonb_agg(to_jsonb(w) - 'unit_id' order by w.position) into v_unit
    from public.course_words w where w.unit_id = p_unit;
  else
    select jsonb_agg(to_jsonb(s) - 'unit_id' order by s.position) into v_unit
    from public.course_sentences s where s.unit_id = p_unit;
  end if;
  if v_unit is distinct from p_before then
    raise exception 'content_changed';
  end if;
  select t.item - 'position' into v_old
  from jsonb_array_elements(v_unit) as t (item)
  where (t.item ->> 'position')::int = p_position;
  if v_old is null then
    raise exception 'content_not_found';
  end if;
  if v_old = p_after then
    return false;
  end if;

  if p_kind = 'word' then
    update public.course_words
       set emoji = p_after ->> 'emoji', en = p_after ->> 'en',
           zh = p_after ->> 'zh', zh_reading = p_after ->> 'zh_reading',
           ms = p_after ->> 'ms',
           ja = p_after ->> 'ja', ja_reading = p_after ->> 'ja_reading'
     where unit_id = p_unit and position = p_position;
  else
    update public.course_sentences
       set question = (p_after ->> 'question')::boolean, en = p_after ->> 'en',
           zh = p_after ->> 'zh', zh_reading = p_after ->> 'zh_reading',
           ms = p_after ->> 'ms',
           ja = p_after ->> 'ja', ja_reading = p_after ->> 'ja_reading'
     where unit_id = p_unit and position = p_position;
  end if;

  insert into public.admin_audit_log (admin_id, action, details)
  values (p_admin, 'content_updated', jsonb_build_object(
    'item', p_kind || ':' || p_unit || ':' || p_position,
    'title', p_after ->> 'en',
    'before', public.changed_fields(v_old, p_after)));
  return true;
end;
$$;

-- As in 0005, and the log now also keeps what the mission was before.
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
  v_vocabulary jsonb := coalesce(p_mission -> 'vocabulary', '{}');
  v_old public.missions;
  v_before jsonb;
  v_words jsonb;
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
      v_objectives, v_questions, v_vocabulary,
      coalesce((select max(position) from public.missions), 0) + 10, p_admin, p_admin);

    insert into public.admin_audit_log (admin_id, action, details)
    values (p_admin, 'mission_created',
            jsonb_build_object('missionId', v_id, 'title', v_title, 'kind', v_kind));
    return v_id;
  end if;

  select * into v_old from public.missions where id = v_id for update;
  if not found then
    raise exception 'mission_not_found';
  end if;
  if v_old.kind <> v_kind then
    raise exception 'mission_kind_locked';
  end if;

  update public.missions
     set title = v_title,
         level = p_mission ->> 'level',
         minutes = (p_mission ->> 'minutes')::smallint,
         objectives = v_objectives,
         questions = v_questions,
         vocabulary = v_vocabulary,
         updated_by = p_admin,
         updated_at = now()
   where id = v_id;

  v_before := public.changed_fields(
    jsonb_build_object(
      'title', v_old.title, 'level', v_old.level, 'minutes', v_old.minutes,
      'objectives', to_jsonb(v_old.objectives), 'questions', to_jsonb(v_old.questions)),
    jsonb_build_object(
      'title', v_title, 'level', p_mission ->> 'level', 'minutes', (p_mission ->> 'minutes')::smallint,
      'objectives', to_jsonb(v_objectives), 'questions', to_jsonb(v_questions)));
  -- Only the languages whose words changed.
  v_words := public.changed_fields(v_old.vocabulary, v_vocabulary);
  if v_words <> '{}' then
    v_before := v_before || jsonb_build_object('vocabulary', v_words);
  end if;

  insert into public.admin_audit_log (admin_id, action, details)
  values (p_admin, 'mission_updated',
          jsonb_build_object('missionId', v_id, 'title', v_title, 'kind', v_kind, 'before', v_before));
  return v_id;
end;
$$;

-- Access -----------------------------------------------------------------------------

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.changed_fields(jsonb, jsonb)',
    'public.admin_content()',
    'public.admin_content_history(text, text)',
    'public.admin_review_content(uuid, text, text, text, jsonb)',
    'public.admin_save_course_text(uuid, text, text, int, jsonb, jsonb)',
    'public.admin_save_mission(uuid, text, jsonb)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
