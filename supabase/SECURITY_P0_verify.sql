-- Verification for SECURITY_P0.sql. Read-only. Run AFTER the fix.
-- Kept separate so a mistake here cannot roll back the fix.

-- 1. The NULL bypass. Both should raise 'invalid passcode', not return a row.
--    Run each on its own and expect an ERROR, not a result set.
--    select * from admin_login(null);
--    select * from team_login('alp416', null);

-- 2. No sessions should survive the cleanup until someone signs in again.
select 'admin_sessions' as table_name, count(*) as live_sessions from admin_sessions
union all
select 'team_sessions', count(*) from team_sessions;

-- 3. The two tables that lacked RLS. Both must read true.
select tablename, rowsecurity
from pg_tables
where schemaname = 'public' and tablename in ('organizations','site_settings')
order by tablename;

-- 4. SQL-editor-only functions must NOT be callable by the browser roles.
--    Every row here must be false, false.
select p.proname,
       has_function_privilege('anon', p.oid, 'execute')          as anon_execute,
       has_function_privilege('authenticated', p.oid, 'execute') as authenticated_execute
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('set_admin_passcode','set_team_passcode','list_players',
                    'is_admin','session_team')
order by p.proname;

-- 5. No application table should be directly writable by either API role.
--    Expect zero rows.
select c.relname as table_name, r.rolname as role_name
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
cross join (select rolname from pg_roles where rolname in ('anon','authenticated')) r
where n.nspname = 'public' and c.relkind = 'r'
  and (has_table_privilege(r.rolname, c.oid, 'insert')
    or has_table_privilege(r.rolname, c.oid, 'update')
    or has_table_privilege(r.rolname, c.oid, 'delete'))
order by 1, 2;

-- 6. Storage: only the public read policy should remain on the photos bucket.
--    Expect exactly one row, the SELECT policy.
select policyname, cmd
from pg_policies
where schemaname = 'storage' and tablename = 'objects'
order by policyname;

-- 7. Anything still callable by `authenticated` is a leftover. Expect zero
--    rows: the browser uses the anon key, never an authenticated JWT.
select p.proname, pg_get_function_identity_arguments(p.oid) as args
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and has_function_privilege('authenticated', p.oid, 'execute')
order by 1, 2;
