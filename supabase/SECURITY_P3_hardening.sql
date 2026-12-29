-- ============================================================================
-- SECURITY P3: login throttling, season id slugging, dead grant cleanup
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Run AFTER checkout_08_clear.sql.
--
-- Three findings from the December sweep:
--
--   P3-1  No throttling on admin_login or team_login. This is DS-07 from the
--         original report, deferred at the time, still open. The anon key is
--         public by design, so anyone can call admin_login as fast as the API
--         will answer, forever, with no lockout and no record.
--
--   P3-2  Season ids are not slugified. Organization ids and team names both
--         strip to [a-zA-Z0-9]; season ids take trim(p_id) as typed. Team ids
--         are built as <slug>-<season id>, so a quote in a season id ends up
--         inside HTML attributes that the admin builds without escaping.
--
--   P3-3  Three functions are granted to anon that nothing calls any more.
--         Unused reachable code is attack surface that nobody is watching.
-- ============================================================================


-- ===========================================================================
-- P3-1. Login throttling
-- ===========================================================================
-- Per IP, not per account. Per account would let anybody lock the league's
-- admin out of their own site by failing eight times on purpose, which trades
-- a brute force problem for a denial of service one.

create table if not exists auth_attempts (
  id        bigserial primary key,
  kind      text not null check (kind in ('admin','team')),
  ip        inet,
  team_id   text,
  ok        boolean not null,
  at        timestamptz not null default now()
);

create index if not exists auth_attempts_lookup
  on auth_attempts (kind, ip, at desc);

alter table auth_attempts enable row level security;

-- Caller's IP, from the proxy header rather than anything the body claims.
create or replace function request_ip()
returns inet language plpgsql stable security definer
set search_path = public, extensions as $$
declare v_raw text; v_ip inet;
begin
  begin
    v_raw := trim(split_part(
      coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1));
  exception when others then return null; end;
  begin v_ip := nullif(v_raw,'')::inet; exception when others then return null; end;
  return v_ip;
end; $$;

-- Window and ceiling. Eight tries per quarter hour is generous for somebody
-- typing a passcode and useless for a script.
create or replace function auth_throttle_check(p_kind text)
returns void language plpgsql security definer
set search_path = public, extensions as $$
declare v_ip inet; v_fails integer;
begin
  v_ip := request_ip();

  -- No IP means we cannot throttle this caller. Fail open rather than locking
  -- out every real person if the header ever stops arriving. The attempt is
  -- still recorded, so the pattern is visible afterwards.
  if v_ip is null then return; end if;

  select count(*) into v_fails
    from auth_attempts a
   where a.kind = p_kind
     and a.ip = v_ip
     and not a.ok
     and a.at > now() - interval '15 minutes';

  if v_fails >= 8 then
    raise exception 'too many attempts, wait 15 minutes'
      using errcode = '28000';
  end if;
end; $$;

create or replace function auth_attempt_log(p_kind text, p_ok boolean, p_team text)
returns void language plpgsql security definer
set search_path = public, extensions as $$
begin
  insert into auth_attempts (kind, ip, team_id, ok)
  values (p_kind, request_ip(), p_team, p_ok);

  -- Keep the table from growing forever. Cheap because of the index, and it
  -- only runs on a login, which is rare.
  delete from auth_attempts where at < now() - interval '7 days';
end; $$;


-- ---- admin_login, throttled -----------------------------------------------
create or replace function admin_login(p_passcode text)
returns table (token uuid, expires_at timestamptz)
language plpgsql security definer set search_path = public, extensions as $$
#variable_conflict use_column
declare v_hash text; v_token uuid; v_exp timestamptz;
begin
  -- Before anything else, including before touching the hash.
  perform auth_throttle_check('admin');

  if p_passcode is null or length(p_passcode) = 0 then
    perform auth_attempt_log('admin', false, null);
    raise exception 'invalid passcode' using errcode = '28000';
  end if;

  select a.passcode_hash into v_hash from admin_settings a where a.id;

  if v_hash is null
     or crypt(p_passcode, v_hash) is distinct from v_hash then
    perform auth_attempt_log('admin', false, null);
    raise exception 'invalid passcode' using errcode = '28000';
  end if;

  perform auth_attempt_log('admin', true, null);

  delete from admin_sessions s where s.expires_at < now();
  insert into admin_sessions default values
    returning admin_sessions.token, admin_sessions.expires_at into v_token, v_exp;

  return query select v_token, v_exp;
end; $$;


-- ---- team_login, throttled ------------------------------------------------
create or replace function team_login(p_team_id text, p_passcode text)
returns table (token uuid, team_id text, team_name text, expires_at timestamptz)
language plpgsql security definer set search_path = public, extensions as $$
#variable_conflict use_column
declare v_hash text; v_name text; v_token uuid; v_exp timestamptz;
begin
  perform auth_throttle_check('team');

  if p_passcode is null or length(p_passcode) = 0 then
    perform auth_attempt_log('team', false, p_team_id);
    raise exception 'invalid passcode' using errcode = '28000';
  end if;

  select t.passcode_hash, t.name into v_hash, v_name from teams t where t.id = p_team_id;

  if v_hash is null
     or crypt(p_passcode, v_hash) is distinct from v_hash then
    perform auth_attempt_log('team', false, p_team_id);
    raise exception 'invalid passcode' using errcode = '28000';
  end if;

  perform auth_attempt_log('team', true, p_team_id);

  delete from team_sessions s where s.expires_at < now();
  insert into team_sessions (team_id) values (p_team_id)
    returning team_sessions.token, team_sessions.expires_at into v_token, v_exp;

  return query select v_token, p_team_id, v_name, v_exp;
end; $$;


-- ===========================================================================
-- P3-2. Season ids get slugged, like every other id
-- ===========================================================================
-- Allows a-z, 0-9 and the hyphen, because real ids look like 2027-spring.
-- Everything else goes, including the quotes that make the admin's unescaped
-- attribute building exploitable.
create or replace function slug_season_id(p_id text)
returns text language sql immutable set search_path = public, extensions as $$
  select trim(both '-' from
           regexp_replace(lower(trim(coalesce(p_id,''))), '[^a-z0-9]+', '-', 'g'));
$$;

create or replace function admin_new_season(
  p_token uuid, p_id text, p_label text, p_starts date,
  p_copy_teams boolean default true, p_make_current boolean default true,
  p_sport text default 'softball')
returns text language plpgsql security definer set search_path = public, extensions as $$
declare v_prev text; v_id text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;

  v_id := slug_season_id(p_id);
  if length(v_id) < 2 then
    raise exception 'season id needs at least 2 letters or digits';
  end if;

  if p_sport is null or p_sport not in ('softball','wiffle') then
    raise exception 'sport must be softball or wiffle';
  end if;

  select s.id into v_prev from seasons s
   where s.is_current and s.sport = p_sport limit 1;

  insert into seasons (id, label, starts_on, is_current, sport)
  values (v_id, p_label, p_starts, false, p_sport)
  on conflict (id) do update set label = excluded.label,
                                 starts_on = excluded.starts_on,
                                 sport = excluded.sport;

  if p_copy_teams and v_prev is not null then
    insert into teams (id, name, league, season_id, org_id)
    select t.id || '-' || v_id, t.name, t.league, v_id, t.org_id
    from teams t where t.season_id = v_prev
    on conflict (id) do nothing;
  end if;

  if p_make_current then
    -- Never a bare UPDATE: Supabase's safe-update guard rejects one.
    update seasons set is_current = false
     where is_current is true and sport = p_sport;
    update seasons set is_current = true where id = v_id;
  end if;

  return v_id;
end; $$;


-- ===========================================================================
-- P3-3. Revoke what nothing calls
-- ===========================================================================
-- admin_waiver_only  superseded by admin_unmatched_waivers in checkout_07
-- admin_waiver_evidence  never wired into any page
-- register_player  superseded by register_group; a solo signup is a group of 1
--
-- All three check is_admin or validate input, so none is a known hole. They
-- are removed from reach because unused code does not get re-read when the
-- rules around it change, which is how holes appear later.

do $$
declare r record;
begin
  for r in
    select p.oid::regprocedure as sig
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('admin_waiver_only','admin_waiver_evidence','register_player')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', r.sig);
  end loop;
end $$;

-- The throttle helpers are internal. A browser that could call
-- auth_attempt_log would be able to flood its own IP's history, or worse,
-- write a successful-looking attempt.
revoke all on function request_ip() from public, anon, authenticated;
revoke all on function auth_throttle_check(text) from public, anon, authenticated;
revoke all on function auth_attempt_log(text, boolean, text) from public, anon, authenticated;
revoke all on function slug_season_id(text) from public, anon, authenticated;

revoke all on function admin_login(text) from public, anon, authenticated;
revoke all on function team_login(text, text) from public, anon, authenticated;
revoke all on function admin_new_season(uuid, text, text, date, boolean, boolean, text)
  from public, anon, authenticated;

grant execute on function admin_login(text) to anon;
grant execute on function team_login(text, text) to anon;
grant execute on function admin_new_season(uuid, text, text, date, boolean, boolean, text) to anon;

notify pgrst, 'reload schema';


-- ===========================================================================
-- Checks. Run these separately, after the above has committed.
-- ===========================================================================
-- 1. Throttle is wired in:
--      select count(*) from auth_attempts;              -- table exists, 0 rows
--
-- 2. Prove it works. Call admin_login with a wrong passcode nine times from
--    the site's login box. The ninth should say "too many attempts".
--
-- 3. Existing season ids survive unchanged:
--      select id, slug_season_id(id) as slugged, id = slug_season_id(id) as unchanged
--      from seasons order by id;
--    Every row should read true. If one does not, that season was created
--    before this and keeps its old id; nothing breaks, but note it.
--
-- 4. The three revoked functions are out of reach:
--      select p.proname, has_function_privilege('anon', p.oid, 'execute') as anon_can_call
--      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--      where n.nspname='public'
--        and p.proname in ('admin_waiver_only','admin_waiver_evidence','register_player');
--    All should read false.
