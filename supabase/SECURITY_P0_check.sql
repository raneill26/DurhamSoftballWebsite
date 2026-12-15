-- One query, one table, PASS or FAIL per check.
-- The Supabase editor only shows the last statement's result, so the separate
-- checks in SECURITY_P0_verify.sql ran invisibly. This rolls them into one.
-- Read-only. Run after SECURITY_P0.sql and the passcode rotation.

with checks as (

  select 1 as n, 'No admin sessions survive' as check_name,
         (select count(*) from admin_sessions)::text as found,
         '0' as expected

  union all
  select 2, 'No team sessions survive',
         (select count(*) from team_sessions)::text, '0'

  union all
  select 3, 'RLS on organizations',
         coalesce((select rowsecurity::text from pg_tables
                   where schemaname='public' and tablename='organizations'), 'missing'),
         'true'

  union all
  select 4, 'RLS on site_settings',
         coalesce((select rowsecurity::text from pg_tables
                   where schemaname='public' and tablename='site_settings'), 'missing'),
         'true'

  -- The SQL-editor-only helpers must not be reachable from a browser.
  union all
  select 5, 'SQL-only functions hidden from anon',
         (select count(*)::text from pg_proc p
          join pg_namespace ns on ns.oid = p.pronamespace
          where ns.nspname='public'
            and p.proname in ('set_admin_passcode','set_team_passcode',
                              'list_players','is_admin','session_team')
            and has_function_privilege('anon', p.oid, 'execute')),
         '0'

  union all
  select 6, 'Nothing callable by authenticated',
         (select count(*)::text from pg_proc p
          join pg_namespace ns on ns.oid = p.pronamespace
          where ns.nspname='public'
            and has_function_privilege('authenticated', p.oid, 'execute')),
         '0'

  -- Direct table writes from either API role would bypass every check inside
  -- the SECURITY DEFINER functions.
  union all
  select 7, 'No direct table writes for anon/authenticated',
         (select count(*)::text
          from pg_class c
          join pg_namespace ns on ns.oid = c.relnamespace
          cross join (values ('anon'),('authenticated')) as r(role_name)
          where ns.nspname='public' and c.relkind='r'
            and (has_table_privilege(r.role_name, c.oid, 'insert')
              or has_table_privilege(r.role_name, c.oid, 'update')
              or has_table_privilege(r.role_name, c.oid, 'delete'))),
         '0'

  union all
  select 8, 'Only the public-read storage policy remains',
         (select count(*)::text from pg_policies
          where schemaname='storage' and tablename='objects'),
         '1'

  -- A login function that can still be reached with NULL is the critical bug.
  -- This inspects the source rather than calling it, so nothing is created.
  union all
  select 9, 'admin_login rejects NULL explicitly',
         (select case when prosrc like '%p_passcode is null%'
                       and prosrc like '%is distinct from%'
                      then 'yes' else 'NO' end
          from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and p.proname='admin_login' limit 1),
         'yes'

  union all
  select 10, 'team_login rejects NULL explicitly',
         (select case when prosrc like '%p_passcode is null%'
                       and prosrc like '%is distinct from%'
                      then 'yes' else 'NO' end
          from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
          where ns.nspname='public' and p.proname='team_login' limit 1),
         'yes'

  union all
  select 11, 'Every team has a passcode',
         (select count(*)::text from teams t
          join seasons s on s.id=t.season_id and s.is_current
          where t.passcode_hash is null),
         '0'
)

select n,
       check_name,
       expected,
       coalesce(found, 'null') as found,
       case when coalesce(found,'null') = expected then 'PASS' else '*** FAIL ***' end as result
from checks
order by n;
