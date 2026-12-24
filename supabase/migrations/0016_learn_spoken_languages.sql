-- LinguaLink · 0016 learn a language you speak
--
-- Run once in the Supabase dashboard after 0001–0015:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- What changes
--   * 0001 allowed each language once per member: spoken or being learned. A
--     speaker may want to refresh the basics or go further, so a language can
--     now be in both lists. It still cannot be twice in the same list.
--
-- Nothing is added, changed or deleted in anyone's profile. save_onboarding
-- already writes both lists and needs no change.
--
-- Access model
--   * As in 0001–0015: only the Express API (service-role key) uses this
--     table. RLS stays on with no policies.

-- One statement, so the table always has a primary key.
alter table public.user_languages
  drop constraint user_languages_pkey,
  add constraint user_languages_pkey primary key (user_id, language_id, kind);

comment on table public.user_languages is
  'Languages a member speaks (kind speaks) and learns (kind learning). One language can be both.';
