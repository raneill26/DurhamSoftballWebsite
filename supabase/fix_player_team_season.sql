-- ============================================================================
-- Find (and fix) players assigned to a team from the wrong season
--
-- Run the SELECT first and read it. Only run the UPDATE if the SELECT shows
-- rows you recognise.
--
-- WHAT WENT WRONG
-- The admin Sign-ups tab built its Team dropdown from the hardcoded list in
-- assets/js/data.js rather than from the live season. After the rollover to
-- 2027-spring the real team is 'alp416-2027-spring', but the dropdown still
-- offered 'alp416', which is 2026-summer's team.
--
-- The foreign key did not catch it, because 'alp416' is a real row in teams,
-- just one belonging to another season. So assigning looked like it worked
-- and the player quietly never appeared on any roster.
-- ============================================================================

-- ---------------------------------------------------- 1. look
-- Every player whose team belongs to a different season than the player does.
select p.full_name,
       p.email,
       p.season_id                      as player_season,
       p.team_id                        as assigned_to,
       t.season_id                      as team_season,
       coalesce(correct.id, '(no match in player season)') as should_be
from players p
join teams t on t.id = p.team_id
left join teams correct
       on correct.season_id = p.season_id
      and (correct.org_id = t.org_id and t.org_id is not null)
where t.season_id is distinct from p.season_id
order by p.full_name;


-- ---------------------------------------------------- 2. fix
-- Repoints each mismatched player at the SAME charity's team in their own
-- season, matched through org_id rather than by chopping strings. A player
-- whose charity has no team in their season is set to unassigned rather than
-- left pointing at the wrong one.
--
-- Requires org_logos.sql to have been run, since that is what added org_id.
-- UNCOMMENT TO RUN.

-- update players p
--    set team_id = (
--      select c.id from teams c
--       where c.season_id = p.season_id
--         and c.org_id = (select t.org_id from teams t where t.id = p.team_id)
--       limit 1
--    )
--  where p.team_id is not null
--    and exists (
--      select 1 from teams t
--       where t.id = p.team_id
--         and t.season_id is distinct from p.season_id
--    )
-- returning p.full_name, p.team_id;


-- ---------------------------------------------------- 3. confirm
-- Expect 0 after the fix.
select count(*) as players_on_a_wrong_season_team
from players p
join teams t on t.id = p.team_id
where t.season_id is distinct from p.season_id;
