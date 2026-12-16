-- LinguaLink · 0001 accounts and language profiles
--
-- Run once in the Supabase dashboard: SQL Editor → New query → paste → Run.
-- Then run supabase/seed.sql for the reference lists.
--
-- Access model
--   * The mobile app signs in with Supabase Auth and never reads these tables
--     directly. It calls the Express API, which uses the service-role key.
--   * Row Level Security is on for every table. Reference lists are readable;
--     user tables have no policies, so the public (anon) key cannot read them.

-- Reference lists ------------------------------------------------------------

create table public.languages (
  id smallint generated always as identity primary key,
  code text not null unique check (code ~ '^[a-z]{2,3}$'),
  name text not null,
  native_name text not null,
  is_active boolean not null default true,
  sort_order smallint not null default 100
);

create table public.proficiency_levels (
  code text primary key,
  label text not null,
  rank smallint not null unique,
  -- 'speaking' levels describe languages a user already speaks,
  -- 'learning' levels describe languages they are learning.
  kind text not null check (kind in ('speaking', 'learning'))
);

create table public.interests (
  id smallint generated always as identity primary key,
  slug text not null unique,
  label text not null,
  is_active boolean not null default true
);

create table public.learning_goals (
  slug text primary key,
  label text not null,
  sort_order smallint not null default 100
);

-- Users ----------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '' check (char_length(display_name) <= 40),
  date_of_birth date,
  country text check (char_length(country) <= 60),
  bio text check (char_length(bio) <= 160),
  avatar_path text,
  weekly_goal_minutes smallint check (weekly_goal_minutes between 15 and 600),
  exchange_type text check (exchange_type in ('one_way', 'mutual', 'fellow', 'any')),
  -- Only the server can change role and status: the app has no write access.
  role text not null default 'user' check (role in ('user', 'admin')),
  status text not null default 'active' check (status in ('active', 'suspended')),
  onboarding_completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- A language is either spoken or being learned by a user, never both.
create table public.user_languages (
  user_id uuid not null references public.profiles (id) on delete cascade,
  language_id smallint not null references public.languages (id),
  kind text not null check (kind in ('speaks', 'learning')),
  level_code text not null references public.proficiency_levels (code),
  created_at timestamptz not null default now(),
  primary key (user_id, language_id)
);

create table public.user_interests (
  user_id uuid not null references public.profiles (id) on delete cascade,
  interest_id smallint not null references public.interests (id),
  primary key (user_id, interest_id)
);

create table public.user_goals (
  user_id uuid not null references public.profiles (id) on delete cascade,
  goal_slug text not null references public.learning_goals (slug),
  primary key (user_id, goal_slug)
);

create index user_languages_language_idx on public.user_languages (language_id, kind);

-- Keep updated_at current ---------------------------------------------------

create function public.set_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

-- Create a profile row for every new Supabase Auth user ---------------------

create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  dob date;
begin
  begin
    dob := (new.raw_user_meta_data ->> 'date_of_birth')::date;
  exception when others then
    dob := null; -- a bad value must never block sign-up
  end;
  insert into public.profiles (id, display_name, date_of_birth)
  values (
    new.id,
    left(coalesce(new.raw_user_meta_data ->> 'display_name', ''), 40),
    dob
  );
  return new;
end;
$$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- Save the whole onboarding form in one transaction -------------------------
-- Called only by the API server (service role). Input is validated there first.

create function public.save_onboarding(p_user uuid, p jsonb) returns void
language plpgsql set search_path = '' as $$
begin
  update public.profiles set
    display_name = p ->> 'displayName',
    date_of_birth = (p ->> 'dateOfBirth')::date,
    country = p ->> 'country',
    bio = nullif(p ->> 'bio', ''),
    weekly_goal_minutes = (p ->> 'weeklyGoalMinutes')::smallint,
    exchange_type = p ->> 'exchangeType',
    onboarding_completed_at = coalesce(onboarding_completed_at, now())
  where id = p_user;
  if not found then
    raise exception 'profile_not_found';
  end if;

  delete from public.user_languages where user_id = p_user;
  insert into public.user_languages (user_id, language_id, kind, level_code)
  select p_user, (x ->> 'languageId')::smallint, 'speaks', x ->> 'level'
  from jsonb_array_elements(p -> 'speaks') as x
  union all
  select p_user, (x ->> 'languageId')::smallint, 'learning', x ->> 'level'
  from jsonb_array_elements(p -> 'learning') as x;

  if exists (
    select 1
    from public.user_languages ul
    join public.proficiency_levels pl on pl.code = ul.level_code
    where ul.user_id = p_user
      and (ul.kind = 'speaks') <> (pl.kind = 'speaking')
  ) then
    raise exception 'level_kind_mismatch';
  end if;

  delete from public.user_interests where user_id = p_user;
  insert into public.user_interests (user_id, interest_id)
  select p_user, (v #>> '{}')::smallint
  from jsonb_array_elements(p -> 'interestIds') as v;

  delete from public.user_goals where user_id = p_user;
  insert into public.user_goals (user_id, goal_slug)
  select p_user, v #>> '{}'
  from jsonb_array_elements(p -> 'goals') as v;
end;
$$;

revoke execute on function public.save_onboarding(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.save_onboarding(uuid, jsonb) to service_role;

-- Row Level Security ---------------------------------------------------------

alter table public.languages enable row level security;
alter table public.proficiency_levels enable row level security;
alter table public.interests enable row level security;
alter table public.learning_goals enable row level security;
alter table public.profiles enable row level security;
alter table public.user_languages enable row level security;
alter table public.user_interests enable row level security;
alter table public.user_goals enable row level security;

create policy "Active languages are public" on public.languages
  for select to anon, authenticated using (is_active);
create policy "Levels are public" on public.proficiency_levels
  for select to anon, authenticated using (true);
create policy "Active interests are public" on public.interests
  for select to anon, authenticated using (is_active);
create policy "Goals are public" on public.learning_goals
  for select to anon, authenticated using (true);
-- profiles, user_languages, user_interests, user_goals: no policies on purpose.

-- Profile photos -------------------------------------------------------------
-- Public bucket so match partners can see photos. Only the server uploads:
-- there are no insert or update policies for app users.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 2097152, array['image/png', 'image/jpeg'])
on conflict (id) do nothing;
