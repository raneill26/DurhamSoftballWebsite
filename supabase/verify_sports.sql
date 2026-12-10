-- ============================================================================
-- Checks for the softball / wiffle separation. Read-only.
-- Run after sport_separation.sql.
-- ============================================================================

-- 1. Every season is tagged, and each sport has at most one live season.
select sport,
       count(*)                                   as seasons,
       count(*) filter (where is_current)         as live,
       case when count(*) filter (where is_current) > 1
            then 'MORE THAN ONE LIVE' else 'ok' end as status
from seasons
group by sport
order by sport;

-- 2. The two sites now resolve to different seasons.
--    Expect one row each, with different ids.
select 'softball' as asked_for, * from current_season('softball')
union all
select 'wiffle'   as asked_for, * from current_season('wiffle');

-- 3. What each admin's Seasons tab will show. Neither list should contain
--    the other sport.
select 'softball tab' as tab, id, label, is_current, sport, team_count
from list_seasons('softball')
union all
select 'wiffle tab', id, label, is_current, sport, team_count
from list_seasons('wiffle')
order by tab, id;

-- 4. Where the data actually sits. Teams, games and players follow season_id,
--    so this is the real separation.
select s.sport,
       s.id as season,
       (select count(*) from teams t  where t.season_id  = s.id) as teams,
       (select count(*) from games g  where g.season_id  = s.id) as games,
       (select count(*) from players p where p.season_id = s.id) as players
from seasons s
order by s.sport, s.id;

-- 5. Nothing should be stranded: a team, game or player pointing at a season
--    that no longer exists. Expect NO ROWS.
select 'team' as kind, t.id::text as ref, t.season_id
from teams t left join seasons s on s.id = t.season_id where s.id is null
union all
select 'game', g.id::text, g.season_id
from games g left join seasons s on s.id = g.season_id where s.id is null
union all
select 'player', p.id::text, p.season_id
from players p left join seasons s on s.id = p.season_id where s.id is null;
