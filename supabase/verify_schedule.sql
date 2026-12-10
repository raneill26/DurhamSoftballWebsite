-- ============================================================================
-- Schedule sanity checks for the live season. Read-only, nothing is changed.
--
-- Run after generating a schedule. Kept separate from the migration on
-- purpose: the SQL editor runs a script as one transaction, so an error in a
-- check query would roll back whatever the migration had just created.
--
-- Run the blocks one at a time, or all four together and read the result
-- tabs in order.
-- ============================================================================

-- ---------------------------------------------------------------- 1
-- Team counts per league. Both must be even, or the generator will refuse.
select t.league,
       count(*) as teams,
       case when count(*) % 2 = 1 then 'ODD, fix this' else 'ok' end as status
from teams t
join seasons s on s.id = t.season_id and s.is_current
group by t.league
order by t.league;


-- ---------------------------------------------------------------- 2
-- THE IMPORTANT ONE. Every team should play exactly once on every day its
-- league plays. Any row returned is a bye (0) or a double-booking (2+).
--
-- Expect NO ROWS.
with live as (
  select id from seasons where is_current
),
day_league as (                       -- the days each league actually plays
  select distinct g.game_date, g.league
  from games g
  join live l on l.id = g.season_id
),
expected as (                         -- every team, on every day its league plays
  select d.game_date, d.league, t.id as team_id
  from day_league d
  join live l on true
  join teams t on t.season_id = l.id and t.league = d.league
),
actual as (                           -- games each team actually has that day
  select g.game_date, g.league, x.team_id, count(*) as games_that_day
  from games g
  join live l on l.id = g.season_id
  cross join lateral (values (g.home_team), (g.away_team)) as x(team_id)
  group by g.game_date, g.league, x.team_id
)
select e.game_date,
       e.league,
       e.team_id,
       coalesce(a.games_that_day, 0) as games_that_day,
       case when coalesce(a.games_that_day, 0) = 0 then 'BYE' else 'DOUBLE BOOKED' end as problem
from expected e
left join actual a
  on  a.game_date = e.game_date
  and a.league    = e.league
  and a.team_id   = e.team_id
where coalesce(a.games_that_day, 0) <> 1
order by e.game_date, e.league, e.team_id;


-- ---------------------------------------------------------------- 3
-- Home and away split. These should be equal, or one apart when the number
-- of weeks is odd.
select t.league,
       t.name,
       count(*) filter (where g.home_team = t.id) as home,
       count(*) filter (where g.away_team = t.id) as away,
       -- count(g.id), not count(*): the left join leaves one null row for a
       -- team with no games, which count(*) would report as 1.
       count(g.id) as total
from teams t
join seasons s on s.id = t.season_id and s.is_current
left join games g
  on g.season_id = t.season_id
 and (g.home_team = t.id or g.away_team = t.id)
group by t.league, t.name, t.id
order by t.league, t.name;


-- ---------------------------------------------------------------- 4
-- Two teams should never be scheduled at the same time on the same day,
-- and no pairing should repeat before a full round robin is used up.
--
-- Expect NO ROWS from the first, and a count of 1 from the second until the
-- season runs past n-1 weeks.
select g.game_date, g.game_time, count(*) as games_in_that_slot
from games g
join seasons s on s.id = g.season_id and s.is_current
group by g.game_date, g.game_time
having count(*) > 1
order by g.game_date, g.game_time;

select g.league,
       least(g.home_team, g.away_team)    as team_a,
       greatest(g.home_team, g.away_team) as team_b,
       count(*) as times_they_meet
from games g
join seasons s on s.id = g.season_id and s.is_current
group by g.league, least(g.home_team, g.away_team), greatest(g.home_team, g.away_team)
having count(*) > 1
order by count(*) desc, 2, 3;
