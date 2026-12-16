-- ============================================================================
-- Restore two EXECUTE grants that SECURITY_P0.sql dropped by mistake
--
-- Run once in the Supabase SQL editor. Safe to run again.
--
-- WHAT WENT WRONG
-- SECURITY_P0.sql revoked EXECUTE on every function in the public schema and
-- then granted it back to an explicit allowlist. Two names in that allowlist
-- were wrong, so two working functions stayed revoked:
--
--   admin_set_setting     written as 'admin_set_settings', plural. This is the
--                         one that broke saving the registration message.
--   admin_update_player   left off the list entirely. Editing a player on the
--                         Rosters tab would have failed the same way.
--
-- Nothing was exposed by this. The failure mode was the safe direction: a
-- function nobody could call rather than one anybody could.
--
-- The grant is not a security hole. Every admin_ function checks is_admin()
-- against a session token before it does anything, so EXECUTE only buys the
-- caller the right to be told "not signed in".
-- ============================================================================

-- Grant by name rather than by typed signature, so a later change to the
-- argument list cannot silently miss.
do $$
declare r record;
begin
  for r in
    select p.oid::regprocedure as sig
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('admin_set_setting', 'admin_update_player')
  loop
    execute format('grant execute on function %s to anon', r.sig);
  end loop;
end $$;

notify pgrst, 'reload schema';


-- ---------------------------------------------------------------------------
-- Audit. Every function the website actually calls, and whether anon can
-- execute it. Read the output: 'MISSING GRANT' on any row means that feature
-- is broken in the admin right now. 'not in database' means the migration that
-- creates it has not been run yet.
--
-- This is a plain select, so it cannot roll the grants above back.
-- ---------------------------------------------------------------------------
with called(fn) as (
  values
    -- public reads
    ('public_teams'),('list_games'),('list_photos'),('list_photos_by_placement'),
    ('list_champions'),('list_seasons'),('list_organizations'),('current_season'),
    ('get_settings'),('public_waiver'),
    -- captain and player flows
    ('team_login'),('team_logout'),('team_roster'),('set_roster_order'),
    ('mark_attendance'),('register_player'),
    -- admin session
    ('admin_login'),('admin_logout'),
    -- admin registration and rosters
    ('admin_registrations'),('admin_set_paid'),('admin_assign_team'),
    ('admin_list_players'),('admin_save_player'),('admin_update_player'),
    ('admin_delete_player'),('admin_merge_players'),('admin_clear_players'),
    ('admin_set_waiver'),
    -- admin schedule and results
    ('admin_save_game'),('admin_delete_game'),('admin_set_score'),
    ('admin_generate_schedule'),
    -- admin photos and champions
    ('admin_save_photo'),('admin_delete_photo'),('admin_set_photo_placement'),
    ('admin_save_champion'),('admin_delete_champion'),
    -- admin seasons and teams
    ('admin_new_season'),('admin_set_current_season'),('admin_season_teams'),
    ('admin_available_orgs'),('admin_add_season_team'),('admin_add_team'),
    ('admin_set_team_league'),('admin_remove_season_team'),('admin_season_impact'),
    ('admin_delete_season'),('admin_rename_team'),
    -- admin partners and logos
    ('admin_save_org'),('admin_delete_org'),('admin_set_org_logo'),
    ('admin_set_team_logo'),
    -- admin settings and passcodes
    ('admin_set_setting'),('admin_set_team_passcode')
)
select c.fn,
       case
         when p.oid is null then 'not in database'
         when has_function_privilege('anon', p.oid, 'execute') then 'ok'
         else 'MISSING GRANT'
       end as status
from called c
left join pg_proc p
       on p.proname = c.fn
      and p.pronamespace = 'public'::regnamespace
order by case
           when p.oid is null then 1
           when has_function_privilege('anon', p.oid, 'execute') then 2
           else 0
         end,
         c.fn;
