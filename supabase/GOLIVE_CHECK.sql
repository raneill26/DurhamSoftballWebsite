-- ============================================================================
-- Go-live preflight
--
-- Read-only. Changes nothing, safe to run as often as you like. Paste the
-- whole file into the Supabase SQL editor and read the one table it returns.
--
--   section Schema  one row per thing the site needs. MISSING names the file
--                   to run. Run those in file-name order and check again.
--   section Data    the state of the live season. Anything with text in the
--                   "action" column still wants doing before you cut over.
--
-- This is deliberately ONE statement. It used to be two, and the Supabase
-- editor only shows the result of the last one, so the schema checklist was
-- being thrown away silently and only the data report appeared.
--
-- If it stops with "relation ... does not exist", that table's migration has
-- not been run yet. Run the golive files in file-name order and come back.
-- ============================================================================

with expected(sort_order, area, kind, thing, run_this) as (values
  -- core
  (10,'Core',        'table',  'seasons',                      'schema.sql'),
  (11,'Core',        'table',  'teams',                        'schema.sql'),
  (12,'Core',        'table',  'games',                        'schema.sql'),
  (13,'Core',        'table',  'players',                      'schema.sql'),
  (14,'Core',        'func',   'is_admin',                     'schema.sql'),
  (15,'Core',        'func',   'admin_login',                  'schema.sql'),
  (16,'Core',        'func',   'admin_set_score',              'schema.sql'),

  -- registration and payment
  (20,'Checkout',    'table',  'pricing_tiers',                'checkout_01_schema.sql'),
  (21,'Checkout',    'table',  'registration_groups',          'checkout_01_schema.sql'),
  (22,'Checkout',    'func',   'register_group',               'checkout_02_register.sql'),
  (23,'Checkout',    'func',   'group_for_checkout',           'checkout_02_register.sql'),
  (24,'Checkout',    'func',   'mark_group_paid',              'checkout_02_register.sql'),
  (25,'Checkout',    'func',   'public_tiers',                 'checkout_04_public_tiers.sql'),
  (26,'Waivers',     'func',   'sign_waiver_open',             'checkout_05_open_waiver.sql'),
  (27,'Waivers',     'table',  'waiver_signatures',            'checkout_07_waiver_signatures.sql'),
  (28,'Waivers',     'func',   'admin_unmatched_waivers',      'checkout_07_waiver_signatures.sql'),
  (29,'Checkout',    'func',   'admin_clear_players',          'checkout_08_clear.sql'),

  -- go-live run
  (30,'Groups',      'func',   'admin_assign_group',           'golive_01_group_assign.sql'),
  (31,'Schedule',    'column', 'seasons.schedule_published',   'golive_02_publish_schedule.sql'),
  (32,'Schedule',    'func',   'admin_set_schedule_published', 'golive_02_publish_schedule.sql'),
  (33,'Seasons',     'func',   'admin_season_records',         'golive_04_season_records.sql'),
  (34,'Waivers',     'column', 'waiver_signatures.sub_team_id','golive_05_sub_team.sql'),
  (35,'Waivers',     'func',   'admin_substitutes',            'golive_05_sub_team.sql'),
  (36,'Attendance',  'column', 'attendance.game_uuid',         'SECURITY_P2_attendance_sessions.sql'),
  (37,'Champions',   'column', 'champions.sort_order',         'golive_08_champions.sql'),
  (38,'Champions',   'func',   'admin_set_champion_order',     'golive_08_champions.sql'),
  (39,'Partners',    'column', 'organizations.profile',        'golive_09_org_profile.sql'),

  -- playoffs
  (40,'Playoffs',    'table',  'playoff_brackets',             'golive_10_playoffs.sql'),
  (41,'Playoffs',    'table',  'playoff_seeds',                'golive_10_playoffs.sql'),
  (42,'Playoffs',    'column', 'games.stage',                  'golive_10_playoffs.sql'),
  (43,'Playoffs',    'column', 'games.bracket_id',             'golive_10_playoffs.sql'),
  (44,'Playoffs',    'func',   'list_playoffs',                'golive_10_playoffs.sql'),
  (45,'Playoffs',    'func',   'admin_build_playoffs',         'golive_11_playoff_admin.sql'),
  (46,'Playoffs',    'func',   'admin_generate_playoff_round', 'golive_11_playoff_admin.sql'),
  (47,'Playoffs',    'func',   'admin_set_playoff_seed',       'golive_11_playoff_admin.sql'),
  (48,'Playoffs',    'func',   'admin_reschedule_playoff_round','golive_12_playoff_schedule.sql'),
  (49,'Playoffs',    'func',   'admin_reschedule_playoff_game','golive_12_playoff_schedule.sql'),

  -- hardening
  (50,'Security',    'table',  'auth_attempts',                'SECURITY_P3_hardening.sql'),
  (51,'Security',    'func',   'auth_throttle_check',          'SECURITY_P3_hardening.sql'),
  (52,'Waivers',     'table',  'waiver_versions',              'SECURITY_P1_registration.sql'),
  (53,'Attendance',  'func',   'team_login',                   'SECURITY_P2_attendance_sessions.sql')
),

checked as (
  select e.*,
    case e.kind
      when 'table' then exists (
        select 1 from information_schema.tables t
         where t.table_schema='public' and t.table_name=e.thing)
      when 'func' then exists (
        select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
         where n.nspname='public' and p.proname=e.thing)
      when 'column' then exists (
        select 1 from information_schema.columns c
         where c.table_schema='public'
           and c.table_name  = split_part(e.thing,'.',1)
           and c.column_name = split_part(e.thing,'.',2))
    end as ok
  from expected e
),

-- A season is live PER SPORT. seasons_one_live_idx allows one live softball
-- season and one live wiffle season at once, which is the point of
-- sport_separation.sql, so every lookup below has to name the sport. Reading
-- `where is_current` alone returns both and fails with "more than one row
-- returned by a subquery used as an expression".
live as (
  select id, label, schedule_published
  from seasons
  where is_current and sport = 'softball'
  limit 1
),

d as (
  select
    (select count(*) from teams  where season_id = (select id from live)) as teams,
    (select count(*) from games  where season_id = (select id from live)) as games,
    (select count(*) from pricing_tiers)                                  as tiers,
    (select count(*) from organizations)                                  as orgs,
    (select count(*) filter (where coalesce(profile,'') <> '')
       from organizations)                                                as orgs_full,
    (select count(*) from playoff_brackets
      where season_id = (select id from live))                            as brackets,
    (select count(*) from registration_groups)                            as groups,
    (select count(*) from waivers where season_id = (select id from live)) as signed
)

select section, item, result, action from (

  -- ---------------------------------------------------------------- schema
  select 0 as grp,
         case when c.ok then 2 else 1 end as ord,
         c.sort_order,
         'Schema'::text                      as section,
         (c.area || ' - ' || c.thing)::text  as item,
         case when c.ok then 'ok' else 'MISSING' end::text   as result,
         case when c.ok then '' else c.run_this end::text    as action
  from checked c

  -- ------------------------------------------------------------------ data
  union all select 1, 0, 1, 'Data', 'live softball season',
    coalesce((select label from live), 'NONE SET'),
    case when (select id from live) is null
         then 'admin - Seasons tab, make one live' else '' end

  union all select 1, 0, 2, 'Data', 'all seasons flagged live',
    coalesce((select string_agg(sport || ': ' || label, ',  ' order by sport)
                from seasons where is_current), 'none'),
    ''

  union all select 1, 0, 3, 'Data', 'schedule published',
    coalesce((select case when schedule_published then 'yes' else 'NO' end
                from live), 'n/a'),
    case when coalesce((select schedule_published from live), false)
         then '' else 'admin - Schedule tab, Publish. Until then the public sees nothing' end

  union all select 1, 0, 4, 'Data', 'teams in live season',
    (select teams::text from d),
    case when (select teams from d) = 0 then 'admin - Seasons tab, add teams' else '' end

  union all select 1, 0, 5, 'Data', 'games in live season',
    (select games::text from d),
    case when (select games from d) = 0 then 'admin - Schedule tab, generate' else '' end

  union all select 1, 0, 6, 'Data', 'pricing tiers',
    (select tiers::text from d),
    case when (select tiers from d) = 0 then 'checkout_01_schema.sql' else '' end

  union all select 1, 0, 7, 'Data', 'partners with a long profile',
    (select orgs_full::text || ' of ' || orgs::text from d),
    case when (select orgs_full from d) < (select orgs from d)
         then 'org_profiles.sql, or write them on the Partners tab' else '' end

  union all select 1, 0, 8, 'Data', 'playoff brackets this season',
    (select brackets::text from d),
    case when (select brackets from d) > 0
         then 'practice brackets show publicly - delete on the Playoffs tab' else '' end

  union all select 1, 0, 9, 'Data', 'registration groups present',
    (select groups::text from d),
    case when (select groups from d) > 0
         then 'if these are tests: admin - Registration, Clear the player base' else '' end

  union all select 1, 0, 10, 'Data', 'active waiver version',
    coalesce((select version from waiver_versions
               where sport = 'softball' and is_active limit 1), 'NONE ACTIVE'),
    case when not exists (select 1 from waiver_versions
                           where sport = 'softball' and is_active)
         then 'golive_03_waiver_year.sql' else '' end

  union all select 1, 0, 11, 'Data', 'waivers signed this season',
    (select signed::text from d),
    case when (select signed from d) > 0
         then 'if these are tests: admin - Registration, Clear the player base' else '' end

) x
order by grp, ord, sort_order;
