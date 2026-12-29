-- ============================================================================
-- Draft and publish for the schedule
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Run AFTER golive_01_group_assign.sql.
--
-- WHY
-- Building a schedule is not an atomic act. Weeks get added, games get moved,
-- a whole round gets regenerated because the times came out wrong. Until now
-- every one of those intermediate states was live, so players watched the
-- schedule churn and some of them planned around a fixture that was about to
-- be deleted.
--
-- A season's schedule is now a draft until it is published. Unpublished means
-- the public sees the "schedule coming soon" state that already existed, while
-- the admin sees and edits everything as normal.
--
-- Standings go quiet too, which is correct rather than incidental: standings
-- are computed from games, and a table built from a draft schedule is wrong in
-- a way nobody can see.
--
-- DEFAULTS
-- The column defaults to false, so a season rolled over from now on starts as
-- a draft, which is the safe direction. Existing seasons are backfilled to
-- true, so nothing that is live today disappears the moment this runs. If you
-- want 2027 Spring hidden while you work on it, unpublish it from the admin.
-- ============================================================================

alter table seasons add column if not exists schedule_published boolean not null default false;

-- Backfill: anything that exists right now keeps behaving as it does today.
-- Only runs the first time, because afterwards there is nothing left at the
-- default that was not deliberately set.
do $$
begin
  if not exists (select 1 from seasons where schedule_published) then
    update seasons set schedule_published = true where schedule_published is false;
    raise notice 'Backfilled all existing seasons to published.';
  end if;
end $$;


-- ---------------------------------------------------------------- the toggle
create or replace function admin_set_schedule_published(
  p_token uuid, p_season text, p_published boolean)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare v_n integer;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_season is null then raise exception 'season required'; end if;

  update seasons set schedule_published = coalesce(p_published, false)
   where id = p_season;
  if not found then raise exception 'no season with id %', p_season; end if;

  select count(*) into v_n from games where season_id = p_season;

  -- Publishing an empty schedule is almost certainly a mis-click. Refuse it
  -- rather than swapping "coming soon" for a blank page.
  if coalesce(p_published,false) and v_n = 0 then
    update seasons set schedule_published = false where id = p_season;
    raise exception 'that season has no games yet, so there is nothing to publish';
  end if;

  return coalesce(p_published, false);
end; $$;


-- ------------------------------------------------- reads respect the flag
-- One function for both audiences. An admin token lifts the curtain; without
-- one, an unpublished season returns no rows and the public pages fall into
-- the "coming soon" state they already have.
--
-- p_token is last and defaults to null, so every existing caller that passes
-- only p_season keeps working untouched.
drop function if exists list_games(text);
create or replace function list_games(p_season text, p_token uuid default null)
returns table (id uuid, legacy_id integer, season_id text, game_date date,
               game_time time, home_team text, away_team text, venue text,
               home_score integer, away_score integer, league text, status text)
language plpgsql stable security definer set search_path = public, extensions as $$
begin
  if not exists (
    select 1 from seasons s
     where s.id = p_season
       and (s.schedule_published or is_admin(p_token))
  ) then
    return;   -- draft, and the caller is not an admin
  end if;

  return query
    select g.id, g.legacy_id, g.season_id, g.game_date, g.game_time,
           g.home_team, g.away_team, g.venue,
           g.home_score, g.away_score, g.league, g.status
    from games g
    where g.season_id = p_season
    order by g.game_date, g.game_time;
end; $$;


-- The flag travels with the season, so the admin can show its state and the
-- public pages can tell "no schedule yet" from "schedule being finalised".
drop function if exists current_season(text);
create or replace function current_season(p_sport text default 'softball')
returns table (id text, label text, starts_on date, sport text,
               schedule_published boolean)
language sql stable security definer set search_path = public, extensions as $$
  select s.id, s.label, s.starts_on, s.sport, s.schedule_published
  from seasons s
  where s.is_current and s.sport = p_sport
  limit 1;
$$;

drop function if exists list_seasons(text);
create or replace function list_seasons(p_sport text default null)
returns table (id text, label text, starts_on date, is_current boolean,
               sport text, team_count bigint, schedule_published boolean,
               game_count bigint)
language sql stable security definer set search_path = public, extensions as $$
  select s.id, s.label, s.starts_on, s.is_current, s.sport,
         (select count(*) from teams t where t.season_id = s.id),
         s.schedule_published,
         (select count(*) from games g where g.season_id = s.id)
  from seasons s
  where p_sport is null or s.sport = p_sport
  order by s.starts_on desc nulls last, s.id desc;
$$;


-- ------------------------------------------------------------------ grants
revoke all on function admin_set_schedule_published(uuid, text, boolean)
  from public, anon, authenticated;
revoke all on function list_games(text, uuid) from public, anon, authenticated;
revoke all on function current_season(text) from public, anon, authenticated;
revoke all on function list_seasons(text) from public, anon, authenticated;

grant execute on function admin_set_schedule_published(uuid, text, boolean) to anon;
grant execute on function list_games(text, uuid) to anon;
grant execute on function current_season(text) to anon;
grant execute on function list_seasons(text) to anon;

notify pgrst, 'reload schema';


-- ============================================================================
-- Checks. Run separately, after the above commits.
-- ============================================================================
-- 1. State of every season:
--      select id, label, is_current, schedule_published,
--             (select count(*) from games g where g.season_id = s.id) as games
--      from seasons s order by starts_on desc nulls last;
--
-- 2. Prove the curtain works. As the public, with no token:
--      select count(*) from list_games(
--        (select id from seasons where is_current and sport='softball'));
--    Publish and unpublish from the admin Schedule tab and run it again. It
--    should read 0 while unpublished and the real count while published.
--
-- 3. Publishing an empty season is refused:
--      select admin_set_schedule_published('<token>', '<season with no games>', true);
--    Expect: "that season has no games yet, so there is nothing to publish".
