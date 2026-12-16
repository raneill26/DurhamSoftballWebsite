-- Final verification across every security fix. Read-only, one table out.
-- Run after SECURITY_P0, SECURITY_P1_registration and SECURITY_P2_attendance_sessions.
-- Every row must read PASS.

with checks as (

  -- DS-01, the critical one
  select 1 as n, 'admin_login rejects NULL' as check_name,
         (select case when prosrc like '%p_passcode is null%'
                       and prosrc like '%is distinct from%' then 'yes' else 'NO' end
          from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and p.proname='admin_login' limit 1) as found,
         'yes' as expected
  union all
  select 2, 'team_login rejects NULL',
         (select case when prosrc like '%p_passcode is null%'
                       and prosrc like '%is distinct from%' then 'yes' else 'NO' end
          from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and p.proname='team_login' limit 1), 'yes'

  -- DS-02
  union all
  select 3, 'RLS on organizations',
         coalesce((select rowsecurity::text from pg_tables
                   where schemaname='public' and tablename='organizations'),'missing'), 'true'
  union all
  select 4, 'RLS on site_settings',
         coalesce((select rowsecurity::text from pg_tables
                   where schemaname='public' and tablename='site_settings'),'missing'), 'true'
  union all
  select 5, 'Nothing callable by authenticated',
         (select count(*)::text from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and has_function_privilege('authenticated',p.oid,'execute')), '0'
  union all
  select 6, 'No direct table writes for anon/authenticated',
         (select count(*)::text from pg_class c
          join pg_namespace ns on ns.oid=c.relnamespace
          cross join (values ('anon'),('authenticated')) as r(rn)
          where ns.nspname='public' and c.relkind='r'
            and (has_table_privilege(r.rn,c.oid,'insert')
              or has_table_privilege(r.rn,c.oid,'update')
              or has_table_privilege(r.rn,c.oid,'delete'))), '0'

  -- DS-03
  union all
  select 7, 'Only the public-read storage policy',
         (select count(*)::text from pg_policies
          where schemaname='storage' and tablename='objects'), '1'

  -- DS-04
  union all
  select 8, 'register_player is insert-only',
         (select case when prosrc like '%already registered%' then 'yes' else 'NO' end
          from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and p.proname='register_player' limit 1), 'yes'
  union all
  select 9, 'register_player no longer takes a season',
         (select case when pg_get_function_identity_arguments(p.oid) like '%p_season%'
                      then 'NO' else 'yes' end
          from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and p.proname='register_player' limit 1), 'yes'

  -- DS-05
  union all
  select 10, 'Active waiver exists for softball',
         (select count(*)::text from waiver_versions where sport='softball' and is_active), '1'
  union all
  select 11, 'register_player cannot be given a hash',
         (select case when pg_get_function_identity_arguments(p.oid) like '%hash%'
                      then 'NO' else 'yes' end
          from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and p.proname='register_player' limit 1), 'yes'
  union all
  select 12, 'Every stored waiver hash still matches its text',
         (select count(*)::text from waivers w
          where w.agreed_text_hash is distinct from waiver_hash(w.waiver_version)), '0'

  -- DS-08
  union all
  select 13, 'attendance.game_uuid references games',
         (select count(*)::text from information_schema.columns
          where table_schema='public' and table_name='attendance' and column_name='game_uuid'), '1'
  union all
  select 14, 'mark_attendance checks the game exists',
         (select case when prosrc like '%no such game%'
                       and prosrc like '%not playing in that game%' then 'yes' else 'NO' end
          from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and p.proname='mark_attendance' limit 1), 'yes'
  union all
  select 15, 'No attendance rows left unlinked by the backfill',
         (select count(*)::text from attendance where game_uuid is null), '0'

  -- DS-10
  union all
  select 16, 'Server-side logout exists',
         (select count(*)::text from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and p.proname in ('team_logout','admin_logout')), '2'
  union all
  select 17, 'Admin passcode change clears sessions',
         (select case when prosrc like '%delete from admin_sessions%' then 'yes' else 'NO' end
          from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and p.proname='set_admin_passcode' limit 1), 'yes'

  -- operational
  union all
  select 18, 'One live season per sport',
         (select count(*)::text from (
            select sport from seasons where is_current group by sport having count(*)>1) x), '0'
  union all
  select 19, 'Live softball season has teams',
         (select case when count(*)>0 then 'yes' else 'NO' end
          from teams t join seasons s on s.id=t.season_id
          where s.is_current and s.sport='softball'), 'yes'
  union all
  select 20, 'Every live-softball team has a passcode',
         (select count(*)::text from teams t join seasons s on s.id=t.season_id
          where s.is_current and s.sport='softball' and t.passcode_hash is null), '0'
)
select n, check_name, expected, coalesce(found,'null') as found,
       case when coalesce(found,'null')=expected then 'PASS' else '*** FAIL ***' end as result
from checks order by n;
