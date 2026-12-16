-- P0 SECURITY FIX. Run this before the site is reachable on a real domain.
-- Paste-safe: short comments, no banner lines, no trailing diagnostics that
-- could roll the whole thing back.
--
-- Fixes, in order:
--   1. DS-01 Critical. NULL passcode bypassed both logins.
--   2. All existing admin and team sessions are deleted, because a token
--      minted through the bypass stays valid until it expires.
--   3. NULL-unsafe destructive confirmations.
--   4. DS-02. Revoke from `authenticated` as well, and enable RLS on the two
--      tables that lacked it.
--   5. DS-03. Remove anonymous write access to the photos bucket.
--
-- WHY THE LOGIN BUG WORKED
--   if v_hash is null or not (crypt(p_passcode, v_hash) = v_hash)
-- With p_passcode = NULL, crypt() returns NULL, NULL = hash is NULL, NOT NULL
-- is NULL, and `false or NULL` is NULL. PL/pgSQL only runs THEN when the
-- condition is TRUE, so a NULL condition skipped the rejection entirely and
-- fell through to session creation. `is distinct from` is NULL-safe and never
-- returns NULL, so it cannot be skipped the same way.


-- 1a. Team login.
create or replace function team_login(p_team_id text, p_passcode text)
returns table (token uuid, team_id text, team_name text, expires_at timestamptz)
language plpgsql security definer set search_path = public, extensions as $$
#variable_conflict use_column
declare v_hash text; v_name text; v_token uuid; v_exp timestamptz;
begin
  -- Reject NULL explicitly, then compare NULL-safely.
  if p_passcode is null or length(p_passcode) = 0 then
    raise exception 'invalid passcode' using errcode = '28000';
  end if;

  select t.passcode_hash, t.name into v_hash, v_name from teams t where t.id = p_team_id;

  if v_hash is null
     or crypt(p_passcode, v_hash) is distinct from v_hash then
    raise exception 'invalid passcode' using errcode = '28000';
  end if;

  delete from team_sessions s where s.expires_at < now();
  insert into team_sessions (team_id) values (p_team_id)
    returning team_sessions.token, team_sessions.expires_at into v_token, v_exp;

  return query select v_token, p_team_id, v_name, v_exp;
end; $$;


-- 1b. Admin login.
create or replace function admin_login(p_passcode text)
returns table (token uuid, expires_at timestamptz)
language plpgsql security definer set search_path = public, extensions as $$
#variable_conflict use_column
declare v_hash text; v_token uuid; v_exp timestamptz;
begin
  if p_passcode is null or length(p_passcode) = 0 then
    raise exception 'invalid passcode' using errcode = '28000';
  end if;

  select a.passcode_hash into v_hash from admin_settings a where a.id;

  if v_hash is null
     or crypt(p_passcode, v_hash) is distinct from v_hash then
    raise exception 'invalid passcode' using errcode = '28000';
  end if;

  delete from admin_sessions s where s.expires_at < now();
  insert into admin_sessions default values
    returning admin_sessions.token, admin_sessions.expires_at into v_token, v_exp;

  return query select v_token, v_exp;
end; $$;


-- 1c. Passcode setters must refuse NULL, empty and trivially short values,
--     or a blank passcode leaves an account effectively open.
create or replace function set_team_passcode(p_team_id text, p_passcode text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_passcode is null or length(trim(p_passcode)) < 8 then
    raise exception 'passcode must be at least 8 characters';
  end if;
  update teams set passcode_hash = crypt(p_passcode, gen_salt('bf', 10)) where id = p_team_id;
  if not found then raise exception 'no team with id %', p_team_id; end if;
end; $$;

create or replace function set_admin_passcode(p_passcode text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_passcode is null or length(trim(p_passcode)) < 12 then
    raise exception 'admin passcode must be at least 12 characters';
  end if;
  update admin_settings set passcode_hash = crypt(p_passcode, gen_salt('bf', 10)) where id;
end; $$;

create or replace function admin_set_team_passcode(p_token uuid, p_team_id text, p_passcode text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_passcode is null or length(trim(p_passcode)) < 8 then
    raise exception 'passcode must be at least 8 characters';
  end if;
  update teams set passcode_hash = crypt(p_passcode, gen_salt('bf', 10)) where id = p_team_id;
  if not found then raise exception 'no team with id %', p_team_id; end if;
end; $$;


-- 2. Kill every existing session. Any token minted through the bypass is
--    valid until expiry and the application has no way to revoke it, so the
--    only safe move is to clear both tables. Everyone signs in again.
delete from admin_sessions;
delete from team_sessions;


-- 3. Destructive confirmations were NULL-unsafe the same way the login was:
--    `p_confirm <> 'CLEAR'` is NULL when p_confirm is NULL, so the guard was
--    skipped and the delete ran.
create or replace function admin_clear_players(p_token uuid, p_season text, p_confirm text)
returns integer language plpgsql security definer set search_path = public, extensions as $$
declare n integer;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_confirm is distinct from 'CLEAR' then
    raise exception 'confirmation phrase did not match';
  end if;
  select count(*) into n from players where season_id = p_season;
  delete from players where season_id = p_season;
  return n;
end; $$;

create or replace function admin_remove_season_team(
  p_token uuid, p_team_id text, p_force boolean default false)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare v_games bigint; v_played bigint;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;

  select count(*), count(*) filter (where home_score is not null)
    into v_games, v_played
  from games where home_team = p_team_id or away_team = p_team_id;

  -- coalesce so a NULL p_force is treated as "not forced", never as forced.
  if v_games > 0 and not coalesce(p_force, false) then
    raise exception 'that team has % games, which would be deleted too', v_games;
  end if;
  if v_played > 0 then
    raise exception 'that team has % games with a recorded score, delete those first', v_played;
  end if;

  delete from teams where id = p_team_id;
  if not found then raise exception 'no team with id %', p_team_id; end if;
end; $$;

create or replace function admin_delete_season(
  p_token uuid, p_id text, p_confirm text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare v_live boolean;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_confirm is distinct from p_id then
    raise exception 'confirmation did not match the season id';
  end if;
  select is_current into v_live from seasons where id = p_id;
  if v_live is null then raise exception 'no season with id %', p_id; end if;
  if v_live then
    raise exception 'that season is live, make another season live first';
  end if;
  delete from seasons where id = p_id;
end; $$;


-- 4a. RLS on the two tables that never had it. No policies, so all access
--     continues to go through the SECURITY DEFINER functions.
alter table organizations  enable row level security;
alter table site_settings  enable row level security;


-- 4b. Revoking from `public, anon` left Supabase's direct grants to
--     `authenticated` in place. Strip DML from every application table for
--     both API roles.
do $$
declare t text;
begin
  foreach t in array array[
    'teams','players','waivers','registrations','attendance','team_sessions',
    'admin_sessions','admin_settings','seasons','games','photos','champions',
    'organizations','site_settings'
  ] loop
    if to_regclass('public.'||t) is not null then
      execute format('revoke all on table public.%I from anon, authenticated', t);
    end if;
  end loop;
end $$;


-- 4c. Same for functions. Revoke EXECUTE from every public-schema function,
--     then grant back only the ones the browser legitimately calls. Anything
--     not on this list becomes SQL-editor-only, which is what the comments in
--     schema.sql always claimed.
do $$
declare r record;
begin
  for r in
    select p.oid::regprocedure as sig
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
  loop
    execute format('revoke all on function %s from public, anon, authenticated', r.sig);
  end loop;
end $$;

do $$
declare r record;
begin
  for r in
    select p.oid::regprocedure as sig, p.proname
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in (
        -- public reads
        'public_teams','list_games','list_photos','list_photos_by_placement',
        'list_champions','list_seasons','list_organizations','current_season',
        'get_settings',
        -- captain and player flows
        'team_login','team_roster','set_roster_order','mark_attendance',
        'register_player',
        -- admin flows, each gated on is_admin() inside
        'admin_login','admin_registrations','admin_set_paid','admin_assign_team',
        'admin_list_players','admin_save_player','admin_delete_player',
        'admin_merge_players','admin_set_waiver','admin_clear_players',
        'admin_save_game','admin_delete_game','admin_set_score',
        'admin_generate_schedule','admin_save_photo','admin_delete_photo',
        'admin_set_photo_placement','admin_save_champion','admin_delete_champion',
        'admin_new_season','admin_set_current_season','admin_season_teams',
        'admin_available_orgs','admin_add_season_team','admin_add_team',
        'admin_set_team_league','admin_remove_season_team','admin_season_impact',
        'admin_delete_season','admin_save_org','admin_delete_org',
        'admin_set_setting','admin_set_team_passcode','admin_set_team_logo',
        'admin_rename_team','admin_update_player'
      )
  loop
    execute format('grant execute on function %s to anon', r.sig);
  end loop;
end $$;

-- Future objects default to private rather than inheriting Supabase's grants.
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated;


-- 5. DS-03. Anonymous INSERT and UPDATE on the photos bucket meant anyone
--    could upload, and worse, overwrite an existing object key that the site
--    already references. Public READ stays; writes stop.
drop policy if exists "anon upload photos" on storage.objects;
drop policy if exists "anon update photos" on storage.objects;

notify pgrst, 'reload schema';
