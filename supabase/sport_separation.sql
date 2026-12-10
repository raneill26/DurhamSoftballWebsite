-- ============================================================================
-- Separate softball and wiffle inside one Supabase project
--
-- Run once in the Supabase SQL editor. Safe to run again.
--
-- THE PROBLEM
-- The two sites share one `seasons` table and there is nothing on a season
-- saying which sport it belongs to. Three things follow from that:
--
--   1. The softball Seasons tab lists 2026-wiffle, because list_seasons()
--      returns every row.
--   2. is_current is ONE global flag. Only one season in the whole database
--      can be live, so the two sports are fighting over it.
--   3. Worst of the three: pressing "Make live" on the wiffle admin would
--      silently move SOFTBALL onto the wiffle season, because
--      admin_set_current_season clears the flag everywhere. The public
--      softball site reads that flag through current_season(), so its
--      standings and schedule would empty out with no error anywhere.
--
-- THE FIX
-- A `sport` column on seasons, a live season PER SPORT enforced by the
-- database rather than by convention, and the four season functions taught to
-- take a sport. Each site then passes its own, and neither can see or disturb
-- the other.
--
-- Teams, games, players, waivers and registrations all hang off season_id, so
-- they separate automatically once seasons do. Organizations (the charities)
-- stay shared and softball-only, which is correct: wiffle plays for Miracle
-- League as a whole, not team by team.
-- ============================================================================

-- ---------------------------------------------------------------- 1. column
alter table seasons add column if not exists sport text;

-- Existing rows: anything with "wiffle" in the id is the wiffle league, the
-- rest is softball. Only touches rows that have no sport yet, so re-running
-- will not undo a correction made by hand afterwards.
update seasons
   set sport = case when id ilike '%wiffle%' then 'wiffle' else 'softball' end
 where sport is null;

alter table seasons alter column sport set default 'softball';
alter table seasons alter column sport set not null;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'seasons_sport_check') then
    alter table seasons add constraint seasons_sport_check
      check (sport in ('softball','wiffle'));
  end if;
end $$;

-- ------------------------------------------------- 2. one live season, per sport
-- If more than one season in a sport is currently flagged live, keep the
-- newest and demote the rest. Without this the unique index below would fail
-- and take the whole migration with it.
with ranked as (
  select id,
         row_number() over (partition by sport
                            order by starts_on desc nulls last, id desc) as rn
  from seasons
  where is_current
)
update seasons s
   set is_current = false
  from ranked r
 where r.id = s.id and r.rn > 1;

-- Now the database enforces it instead of hoping the application does.
drop index if exists seasons_one_live_idx;
create unique index seasons_one_live_idx on seasons (sport) where is_current;

-- ---------------------------------------------------------------- 3. reads
-- Adding a parameter with a default alongside the old zero-argument version
-- would make a no-argument call ambiguous, so the old one has to go.
drop function if exists current_season();
create or replace function current_season(p_sport text default 'softball')
returns table (id text, label text, starts_on date, sport text)
language sql security definer set search_path = public, extensions as $$
  select s.id, s.label, s.starts_on, s.sport
  from seasons s
  where s.is_current and s.sport = p_sport
  limit 1;
$$;

drop function if exists list_seasons();
create or replace function list_seasons(p_sport text default null)
returns table (id text, label text, starts_on date, is_current boolean,
               sport text, team_count bigint)
language sql security definer set search_path = public, extensions as $$
  select s.id, s.label, s.starts_on, s.is_current, s.sport,
         (select count(*) from teams t where t.season_id = s.id)
  from seasons s
  where p_sport is null or s.sport = p_sport
  order by s.starts_on desc nulls last, s.id desc;
$$;

-- ---------------------------------------------------------------- 4. writes
drop function if exists admin_new_season(uuid, text, text, date, boolean, boolean);
create or replace function admin_new_season(
  p_token uuid, p_id text, p_label text, p_starts date,
  p_copy_teams boolean default true, p_make_current boolean default true,
  p_sport text default 'softball')
returns text language plpgsql security definer set search_path = public, extensions as $$
declare v_prev text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_id is null or length(trim(p_id)) = 0 then raise exception 'season id required'; end if;
  if p_sport not in ('softball','wiffle') then raise exception 'unknown sport: %', p_sport; end if;

  -- Carry teams over from the previous season OF THE SAME SPORT only.
  select id into v_prev from seasons where is_current and sport = p_sport limit 1;

  insert into seasons (id, label, starts_on, is_current, sport)
  values (trim(p_id), p_label, p_starts, false, p_sport)
  on conflict (id) do update set label = excluded.label,
                                 starts_on = excluded.starts_on,
                                 sport = excluded.sport;

  if p_copy_teams and v_prev is not null then
    insert into teams (id, name, league, season_id)
    select t.id || '-' || trim(p_id), t.name, t.league, trim(p_id)
    from teams t where t.season_id = v_prev
    on conflict (id) do nothing;
  end if;

  if p_make_current then
    update seasons set is_current = false
     where is_current is true and sport = p_sport;
    update seasons set is_current = true where id = trim(p_id);
  end if;

  return trim(p_id);
end; $$;

create or replace function admin_set_current_season(p_token uuid, p_id text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare v_sport text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;

  select sport into v_sport from seasons where id = p_id;
  if v_sport is null then raise exception 'no season with id %', p_id; end if;

  -- Scoped to the season's own sport. This is the line that stops the wiffle
  -- admin from knocking softball off its live season.
  update seasons set is_current = false
   where is_current is true and sport = v_sport;
  update seasons set is_current = true where id = p_id;
end; $$;

-- ------------------------------------------------- 5. free-text teams for wiffle
-- Wiffle teams are colours, not charities, so they are not in organizations
-- and admin_add_season_team cannot reach them. This adds one by name.
create or replace function admin_add_team(
  p_token uuid, p_season text, p_name text, p_league text default 'A')
returns text language plpgsql security definer set search_path = public, extensions as $$
declare v_id text; v_base text; v_n integer := 1;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_league not in ('A','B') then raise exception 'league must be A or B'; end if;
  if length(trim(coalesce(p_name,''))) < 2 then raise exception 'team name required'; end if;
  if not exists (select 1 from seasons where id = p_season) then
    raise exception 'no season with id %', p_season;
  end if;

  -- Slug the name, then append the season so the same name can field a team
  -- in several seasons, matching how copied teams are keyed.
  v_base := lower(regexp_replace(trim(p_name), '[^a-zA-Z0-9]+', '', 'g'));
  if length(v_base) < 2 then raise exception 'name needs at least 2 letters or digits'; end if;
  v_id := v_base || '-' || p_season;

  -- Two teams could slug the same ("Red Hots" and "Red-Hots"), so number them
  -- rather than quietly overwriting the first.
  while exists (select 1 from teams where id = v_id) loop
    v_n := v_n + 1;
    v_id := v_base || v_n || '-' || p_season;
  end loop;

  insert into teams (id, name, league, season_id)
  values (v_id, trim(p_name), p_league, p_season);

  return v_id;
end; $$;

-- ------------------------------------------- 6. organizations stay softball-only
-- These two fell back to "whatever season is live", which is now ambiguous
-- across two sports. Charities belong to softball, so pin them to it.
create or replace function list_organizations(p_season text default null)
returns table (id text, name text, short_name text, cause text, blurb text,
               logo_url text, website text, legacy_url text, status text, league text)
language sql security definer set search_path = public, extensions as $$
  select o.id, o.name, o.short_name, o.cause, o.blurb, o.logo_url, o.website,
         o.legacy_url, o.status,
         (select t.league from teams t
           where t.id = o.id and t.season_id = coalesce(p_season,
                 (select s.id from seasons s
                   where s.is_current and s.sport = 'softball' limit 1)))
  from organizations o
  order by o.sort_order, o.name;
$$;

-- ---------------------------------------------------------------- grants
revoke all on function current_season(text) from public, anon;
revoke all on function list_seasons(text) from public, anon;
revoke all on function admin_new_season(uuid, text, text, date, boolean, boolean, text) from public, anon;
revoke all on function admin_set_current_season(uuid, text) from public, anon;
revoke all on function admin_add_team(uuid, text, text, text) from public, anon;
revoke all on function list_organizations(text) from public, anon;

grant execute on function current_season(text) to anon;
grant execute on function list_seasons(text) to anon;
grant execute on function admin_new_season(uuid, text, text, date, boolean, boolean, text) to anon;
grant execute on function admin_set_current_season(uuid, text) to anon;
grant execute on function admin_add_team(uuid, text, text, text) to anon;
grant execute on function list_organizations(text) to anon;

notify pgrst, 'reload schema';

-- Checks live in supabase/verify_sports.sql so a mistake in a read-only query
-- cannot roll this migration back.
