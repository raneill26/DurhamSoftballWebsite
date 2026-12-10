-- ============================================================================
-- Season team management, and deleting a season
--
-- Run once in the Supabase SQL editor. Safe to run again.
--
-- WHY: a season created without "copy teams" has no teams at all, so nothing
-- can be scheduled and the Schedule tab shows no grids. Until now the only way
-- to populate a season was to recreate it with copy-teams ticked. These
-- functions let the Seasons tab pick teams from the charities already in the
-- organizations table, move a team between A and B, drop one, and delete a
-- whole season.
-- ============================================================================

-- ---------------------------------------------------------------- read
-- Teams in a season, with enough detail for the admin to see what is wired up.
create or replace function admin_season_teams(p_token uuid, p_season text)
returns table (id text, name text, league text, has_login boolean,
               game_count bigint, player_count bigint)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select t.id, t.name, t.league, (t.passcode_hash is not null),
           (select count(*) from games g
             where g.home_team = t.id or g.away_team = t.id),
           (select count(*) from players p where p.team_id = t.id)
    from teams t
    where t.season_id = p_season
    order by t.league, t.name;
end; $$;

-- Charities that could be added to a season but are not in it yet. Driven by
-- the organizations table so the Partners tab stays the single source of truth
-- for who exists.
create or replace function admin_available_orgs(p_token uuid, p_season text)
returns table (id text, name text, status text, suggested_id text)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select o.id, o.name, o.status, (o.id || '-' || p_season)
    from organizations o
    where not exists (
      -- already in this season, under either the plain id or the suffixed one
      select 1 from teams t
      where t.season_id = p_season
        and (t.id = o.id or t.id = o.id || '-' || p_season)
    )
    order by case o.status when 'active' then 0 when 'inactive' then 1 else 2 end,
             o.name;
end; $$;

-- ---------------------------------------------------------------- write
-- Add one charity to a season as a team. The id gets the season appended so
-- the same charity can field a team in many seasons without colliding, which
-- is the same shape admin_new_season's copy produces.
create or replace function admin_add_season_team(
  p_token uuid, p_season text, p_org_id text, p_league text)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare v_name text; v_id text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_league not in ('A','B') then raise exception 'league must be A or B'; end if;
  if not exists (select 1 from seasons where id = p_season) then
    raise exception 'no season with id %', p_season;
  end if;

  select name into v_name from organizations where id = p_org_id;
  if v_name is null then raise exception 'no organization with id %', p_org_id; end if;

  v_id := p_org_id || '-' || p_season;

  insert into teams (id, name, league, season_id)
  values (v_id, v_name, p_league, p_season)
  on conflict (id) do update set name = excluded.name, league = excluded.league;

  return v_id;
end; $$;

-- Move a team between the A and B leagues.
create or replace function admin_set_team_league(p_token uuid, p_team_id text, p_league text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_league not in ('A','B') then raise exception 'league must be A or B'; end if;
  update teams set league = p_league where id = p_team_id;
  if not found then raise exception 'no team with id %', p_team_id; end if;
  -- Games carry their own league column for the public schedule, so keep it
  -- in step rather than leaving a game filed under the old league.
  update games set league = p_league
   where home_team = p_team_id or away_team = p_team_id;
end; $$;

-- Remove a team from a season. Deleting a team cascades to its games, so this
-- refuses when games exist unless the caller says to take them too. Scores are
-- never silently destroyed: a team with a played game has to be forced.
create or replace function admin_remove_season_team(
  p_token uuid, p_team_id text, p_force boolean default false)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare v_games bigint; v_played bigint;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;

  select count(*), count(*) filter (where home_score is not null)
    into v_games, v_played
  from games where home_team = p_team_id or away_team = p_team_id;

  if v_games > 0 and not p_force then
    raise exception 'that team has % games, which would be deleted too', v_games;
  end if;
  if v_played > 0 then
    raise exception 'that team has % games with a recorded score, delete those first', v_played;
  end if;

  delete from teams where id = p_team_id;
  if not found then raise exception 'no team with id %', p_team_id; end if;
end; $$;

-- ---------------------------------------------------------------- delete
-- What a season delete would take with it. Shown to the owner BEFORE deleting,
-- because the cascade reaches further than people expect.
create or replace function admin_season_impact(p_token uuid, p_id text)
returns table (teams bigint, games bigint, played bigint,
               players bigint, waivers bigint, registrations bigint,
               is_current boolean)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select (select count(*) from teams where season_id = p_id),
           (select count(*) from games where season_id = p_id),
           (select count(*) from games where season_id = p_id and home_score is not null),
           (select count(*) from players where season_id = p_id),
           (select count(*) from waivers where season_id = p_id),
           (select count(*) from registrations where season_id = p_id),
           coalesce((select s.is_current from seasons s where s.id = p_id), false);
end; $$;

-- Delete a season and everything hanging off it. Teams, games, players,
-- waivers and registrations all cascade. Photos and champions do not: their
-- season_id is set to null so the pictures and the honours board survive.
create or replace function admin_delete_season(
  p_token uuid, p_id text, p_confirm text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare v_live boolean;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;

  -- Typing the season id is the confirmation. A stray click cannot do this.
  if p_confirm is distinct from p_id then
    raise exception 'confirmation did not match the season id';
  end if;

  select is_current into v_live from seasons where id = p_id;
  if v_live is null then raise exception 'no season with id %', p_id; end if;
  if v_live then
    raise exception 'that season is live, make another season live first';
  end if;

  delete from seasons where id = p_id;
end; $$;

-- ---------------------------------------------------------------- grants
revoke all on function admin_season_teams(uuid, text) from public, anon;
revoke all on function admin_available_orgs(uuid, text) from public, anon;
revoke all on function admin_add_season_team(uuid, text, text, text) from public, anon;
revoke all on function admin_set_team_league(uuid, text, text) from public, anon;
revoke all on function admin_remove_season_team(uuid, text, boolean) from public, anon;
revoke all on function admin_season_impact(uuid, text) from public, anon;
revoke all on function admin_delete_season(uuid, text, text) from public, anon;

grant execute on function admin_season_teams(uuid, text) to anon;
grant execute on function admin_available_orgs(uuid, text) to anon;
grant execute on function admin_add_season_team(uuid, text, text, text) to anon;
grant execute on function admin_set_team_league(uuid, text, text) to anon;
grant execute on function admin_remove_season_team(uuid, text, boolean) to anon;
grant execute on function admin_season_impact(uuid, text) to anon;
grant execute on function admin_delete_season(uuid, text, text) to anon;

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------- check
-- Which seasons exist and how many teams each has. A season showing 0 teams is
-- the one that cannot be scheduled.
select s.id, s.label, s.is_current,
       (select count(*) from teams t where t.season_id = s.id) as team_count
from seasons s order by s.is_current desc, s.starts_on desc nulls last, s.id desc;

-- How many charities are available to add. If this is 0, seed the
-- organizations table first with supabase/seed_orgs.sql.
select count(*) as organizations from organizations;
