-- LinguaLink · 0012 member locations: the city a member shows to partners
--
-- Run once in the Supabase dashboard after 0001–0011:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- What changes
--   * member_locations holds the city a member chose to show, with a point for
--     the map. Partners see it when they match and in calls. A member without a
--     row shows only the country of their profile.
--
-- Privacy
--   * Nobody has a row until they press the button in Profile, and it can be
--     removed there at any time. It is also deleted with the account.
--   * The point has one decimal, which is about 11 km. The columns cannot hold
--     more, so an exact position is never stored, whatever is sent.
--   * Only the latest one is kept, so there is no history of where anyone was.
--
-- Access model
--   * As in 0001–0011, only the Express API (service-role key) uses this
--     table and these functions. RLS is on with no policies.

create table if not exists public.member_locations (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  -- Null where the phone knows only the country.
  city text check (char_length(city) between 1 and 60),
  country text not null check (char_length(country) between 2 and 60),
  lat numeric(3, 1) not null check (lat between -90 and 90),
  lon numeric(4, 1) not null check (lon between -180 and 180),
  updated_at timestamptz not null default now()
);

-- The city a member shows, or null.
create or replace function public.member_location(p_user uuid)
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'city', l.city, 'country', l.country, 'lat', l.lat, 'lon', l.lon, 'updatedAt', l.updated_at)
  from public.member_locations l
  where l.user_id = p_user;
$$;

create or replace function public.member_location_save(
  p_user uuid,
  p_city text,
  p_country text,
  p_lat double precision,
  p_lon double precision
)
returns jsonb
language sql
set search_path = ''
as $$
  insert into public.member_locations as l (user_id, city, country, lat, lon)
  values (p_user, p_city, p_country, p_lat, p_lon)
  on conflict (user_id) do update
    set city = excluded.city, country = excluded.country,
        lat = excluded.lat, lon = excluded.lon, updated_at = now()
  returning jsonb_build_object(
    'city', l.city, 'country', l.country, 'lat', l.lat, 'lon', l.lon, 'updatedAt', l.updated_at);
$$;

create or replace function public.member_location_remove(p_user uuid)
returns void
language sql
set search_path = ''
as $$
  delete from public.member_locations where user_id = p_user;
$$;

-- Access -----------------------------------------------------------------------------

alter table public.member_locations enable row level security;
revoke all on public.member_locations from anon, authenticated;
grant select, insert, update, delete on public.member_locations to service_role;

-- Only the API may call them (see the same block in 0004).
revoke all on function public.member_location(uuid) from public, anon, authenticated;
revoke all on function public.member_location_save(uuid, text, text, double precision, double precision)
  from public, anon, authenticated;
revoke all on function public.member_location_remove(uuid) from public, anon, authenticated;
grant execute on function public.member_location(uuid) to service_role;
grant execute on function public.member_location_save(uuid, text, text, double precision, double precision)
  to service_role;
grant execute on function public.member_location_remove(uuid) to service_role;

-- Let the API see the new table and functions straight away.
notify pgrst, 'reload schema';
