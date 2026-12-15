-- P2 SECURITY FIX: attendance binding (DS-08) and session revocation (DS-10).
-- Paste-safe. Run in the Supabase SQL editor. Safe to run again.
--
-- DS-08, what was wrong
--   attendance.game_id was a plain integer with no foreign key, holding
--   games.legacy_id, which is nullable and not unique. mark_attendance checked
--   only that the player was on the captain's team. So a captain could write
--   attendance against a game that does not exist, a game their team is not
--   playing in, a past season, or the other sport. noted_by was free text from
--   the caller, so authorship could be forged.
--
-- DS-10, what was wrong
--   Logging out only cleared sessionStorage in the browser. A copied token kept
--   working until it expired, and changing a passcode did not invalidate
--   sessions already issued under the old one.


-- 1. Attendance keyed on the real game.
alter table attendance add column if not exists game_uuid uuid references games(id) on delete cascade;

-- Backfill from the legacy integer where it maps to exactly one game. Rows
-- that are ambiguous or orphaned are deliberately left for inspection rather
-- than guessed at.
update attendance a
   set game_uuid = g.id
  from games g
 where a.game_uuid is null
   and g.legacy_id = a.game_id
   and (select count(*) from games g2 where g2.legacy_id = a.game_id) = 1;

create unique index if not exists attendance_game_uuid_player_idx
  on attendance (game_uuid, player_id) where game_uuid is not null;
create index if not exists attendance_game_uuid_team_idx
  on attendance (game_uuid, team_id);


-- 2. Attendance now takes the game's UUID and proves the captain belongs there.
drop function if exists mark_attendance(uuid, integer, uuid, text, text);

create or replace function mark_attendance(
  p_token uuid, p_game uuid, p_player_id uuid, p_status text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare v_team text; v_season text; v_home text; v_away text; v_pseason text;
begin
  v_team := session_team(p_token);
  if v_team is null then raise exception 'session expired' using errcode = '28000'; end if;

  if p_status is null or p_status not in ('in','out','maybe') then
    raise exception 'invalid status';
  end if;

  -- The game must exist. A nonexistent id used to be accepted silently.
  select g.season_id, g.home_team, g.away_team
    into v_season, v_home, v_away
  from games g where g.id = p_game;
  if v_season is null then raise exception 'no such game' using errcode = '42501'; end if;

  -- The captain's team must actually be playing in it.
  if v_team <> v_home and v_team <> v_away then
    raise exception 'your team is not playing in that game' using errcode = '42501';
  end if;

  -- The player must be on that team, and in the same season as the game, so a
  -- past season's player cannot be marked into a current fixture.
  select p.season_id into v_pseason
  from players p where p.id = p_player_id and p.team_id = v_team;
  if v_pseason is null then
    raise exception 'player not on this team' using errcode = '42501';
  end if;
  if v_pseason is distinct from v_season then
    raise exception 'that player is not in this game''s season' using errcode = '42501';
  end if;

  -- noted_by is derived from the session, never taken from the caller.
  insert into attendance (game_uuid, game_id, team_id, player_id, status, noted_by)
  values (p_game,
          (select legacy_id from games where id = p_game),
          v_team, p_player_id, p_status, v_team)
  on conflict (game_uuid, player_id)
  do update set status = excluded.status, noted_by = excluded.noted_by, updated_at = now();
end; $$;


-- 3. The roster view takes the UUID too, and refuses a game the team is not in.
drop function if exists team_roster(uuid, integer);

create or replace function team_roster(p_token uuid, p_game uuid)
returns table (player_id uuid, full_name text, status text, waiver_signed boolean, roster_order integer)
language plpgsql security definer set search_path = public, extensions as $$
#variable_conflict use_column
declare v_team text; v_home text; v_away text;
begin
  v_team := session_team(p_token);
  if v_team is null then raise exception 'session expired' using errcode = '28000'; end if;

  select g.home_team, g.away_team into v_home, v_away from games g where g.id = p_game;
  if v_home is null then raise exception 'no such game' using errcode = '42501'; end if;
  if v_team <> v_home and v_team <> v_away then
    raise exception 'your team is not playing in that game' using errcode = '42501';
  end if;

  return query
    select p.id, p.full_name,
           coalesce(a.status, 'maybe'),
           exists (select 1 from waivers w where w.player_id = p.id and w.season_id = p.season_id),
           p.roster_order
    from players p
    left join attendance a on a.player_id = p.id and a.game_uuid = p_game
    where p.team_id = v_team
    order by p.roster_order nulls last, p.full_name;
end; $$;


-- 4. DS-10. Real logout, server side.
create or replace function team_logout(p_token uuid)
returns void language sql security definer set search_path = public, extensions as $$
  delete from team_sessions where token = p_token;
$$;

create or replace function admin_logout(p_token uuid)
returns void language sql security definer set search_path = public, extensions as $$
  delete from admin_sessions where token = p_token;
$$;


-- 5. Changing a passcode now ends the sessions it issued. Without this a
--    stolen token outlived the rotation meant to stop it.
create or replace function set_team_passcode(p_team_id text, p_passcode text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_passcode is null or length(trim(p_passcode)) < 8 then
    raise exception 'passcode must be at least 8 characters';
  end if;
  update teams set passcode_hash = crypt(p_passcode, gen_salt('bf', 10)) where id = p_team_id;
  if not found then raise exception 'no team with id %', p_team_id; end if;
  delete from team_sessions where team_id = p_team_id;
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
  delete from team_sessions where team_id = p_team_id;
end; $$;

create or replace function set_admin_passcode(p_passcode text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if p_passcode is null or length(trim(p_passcode)) < 12 then
    raise exception 'admin passcode must be at least 12 characters';
  end if;
  update admin_settings set passcode_hash = crypt(p_passcode, gen_salt('bf', 10)) where id;
  -- Every admin session was issued under the old passcode. End them all.
  delete from admin_sessions;
end; $$;


-- 6. Grants.
revoke all on function mark_attendance(uuid, uuid, uuid, text) from public, anon, authenticated;
revoke all on function team_roster(uuid, uuid)                 from public, anon, authenticated;
revoke all on function team_logout(uuid)                       from public, anon, authenticated;
revoke all on function admin_logout(uuid)                      from public, anon, authenticated;

grant execute on function mark_attendance(uuid, uuid, uuid, text) to anon;
grant execute on function team_roster(uuid, uuid)                 to anon;
grant execute on function team_logout(uuid)                       to anon;
grant execute on function admin_logout(uuid)                      to anon;

notify pgrst, 'reload schema';
