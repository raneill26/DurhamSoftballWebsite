-- ============================================================================
-- Team logos stored on the team, not hardcoded in data.js
--
-- Run once in the Supabase SQL editor. Safe to run again.
--
-- WHY
-- Team crests currently come from the TEAMS array in assets/js/data.js. That
-- means adding or changing one needs a code edit and a push, and a team created
-- through the admin has no crest at all. Worse, a season rollover gives teams
-- new ids (alp416 becomes alp416-2027-spring), which do not match anything in
-- data.js, so a rolled-over season loses every logo at once.
--
-- This puts the logo on the team row. data.js stays as the fallback for teams
-- that have no uploaded logo yet, so nothing changes until a logo is set.
--
-- Uploads reuse the existing "photos" storage bucket, so supabase/storage_photos.sql
-- must have been run first.
-- ============================================================================

alter table teams add column if not exists logo_url text;

-- ---------------------------------------------------------------- reads
-- Adding a column to a RETURNS TABLE changes the return type, which
-- "create or replace" cannot do, so these have to be dropped first.
drop function if exists public_teams(text);
create or replace function public_teams(p_season text)
returns table (id text, name text, league text, has_login boolean, logo_url text)
language sql security definer set search_path = public, extensions as $$
  select t.id, t.name, t.league, (t.passcode_hash is not null), t.logo_url
  from teams t where t.season_id = p_season order by t.name;
$$;

drop function if exists admin_season_teams(uuid, text);
create or replace function admin_season_teams(p_token uuid, p_season text)
returns table (id text, name text, league text, has_login boolean,
               game_count bigint, player_count bigint, logo_url text)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select t.id, t.name, t.league, (t.passcode_hash is not null),
           (select count(*) from games g
             where g.home_team = t.id or g.away_team = t.id),
           (select count(*) from players p where p.team_id = t.id),
           t.logo_url
    from teams t
    where t.season_id = p_season
    order by t.league, t.name;
end; $$;

-- ---------------------------------------------------------------- writes
-- Set or clear a team's logo. Passing null clears it, which falls the team
-- back to whatever data.js has for it.
create or replace function admin_set_team_logo(
  p_token uuid, p_team_id text, p_url text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  update teams set logo_url = nullif(trim(coalesce(p_url,'')), '') where id = p_team_id;
  if not found then raise exception 'no team with id %', p_team_id; end if;
end; $$;

-- Rename a team without touching anything else. Useful when a typed name has
-- a typo: the id stays, so games and rosters are unaffected.
create or replace function admin_rename_team(
  p_token uuid, p_team_id text, p_name text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if length(trim(coalesce(p_name,''))) < 2 then raise exception 'team name required'; end if;
  update teams set name = trim(p_name) where id = p_team_id;
  if not found then raise exception 'no team with id %', p_team_id; end if;
end; $$;

-- ---------------------------------------------------------------- grants
revoke all on function public_teams(text) from public, anon;
revoke all on function admin_season_teams(uuid, text) from public, anon;
revoke all on function admin_set_team_logo(uuid, text, text) from public, anon;
revoke all on function admin_rename_team(uuid, text, text) from public, anon;

grant execute on function public_teams(text) to anon;
grant execute on function admin_season_teams(uuid, text) to anon;
grant execute on function admin_set_team_logo(uuid, text, text) to anon;
grant execute on function admin_rename_team(uuid, text, text) to anon;

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------- check
-- Which teams in the live season have a logo of their own yet.
select t.season_id,
       t.name,
       case when t.logo_url is null then 'falls back to data.js' else 'uploaded' end as logo,
       case when t.passcode_hash is null then 'NO PASSCODE' else 'set' end as passcode
from teams t
join seasons s on s.id = t.season_id and s.is_current
order by t.league, t.name;
