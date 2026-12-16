-- LinguaLink: table access, set explicitly.
--
-- Supabase projects do not all grant table access by default, so this file
-- sets it instead of relying on the project's defaults.
--
-- The app never reads these tables directly: it goes through the Express API,
-- which uses the service_role key. So service_role gets full access and the
-- public roles (anon, signed-in users) get none. Row Level Security stays on
-- as a second guard.

grant usage on schema public to service_role;

grant select, insert, update, delete
  on public.languages,
     public.proficiency_levels,
     public.interests,
     public.learning_goals,
     public.profiles,
     public.user_languages,
     public.user_interests,
     public.user_goals
  to service_role;

grant usage, select on all sequences in schema public to service_role;

revoke all
  on public.profiles,
     public.user_languages,
     public.user_interests,
     public.user_goals
  from anon, authenticated;
