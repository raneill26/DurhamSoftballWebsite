-- Why are two seasons live? Read-only.

-- 1. Every season with its sport. Two rows with is_current = true are only
--    OK if they are different sports.
select id, label, sport, is_current, starts_on,
       (select count(*) from teams t where t.season_id = seasons.id) as teams,
       (select count(*) from teams t where t.season_id = seasons.id
         and t.passcode_hash is not null) as with_passcode
from seasons
order by is_current desc, sport, id;

-- 2. Does the one-live-season-per-sport index actually exist? If this returns
--    no rows, sport_separation.sql did not finish, and nothing is stopping
--    two seasons in the same sport from being live at once.
select indexname, indexdef
from pg_indexes
where schemaname = 'public' and tablename = 'seasons';

-- 3. What each site will actually resolve to. One row per sport, or a missing
--    row meaning that sport has no live season and the site falls back to
--    whatever CURRENT_SEASON says in config.js.
select 'softball' as sport, * from current_season('softball')
union all
select 'wiffle', * from current_season('wiffle');

-- 4. Any sport with more than one live season. Expect no rows. If a row
--    appears, current_season() picks one arbitrarily, so the public site
--    could change which season it shows between page loads.
select sport, count(*) as live_seasons
from seasons
where is_current
group by sport
having count(*) > 1;
