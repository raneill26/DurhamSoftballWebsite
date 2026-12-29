-- ============================================================================
-- Fix: attendance cannot be saved
--
-- Run once in the Supabase SQL editor. Safe to run again.
--
-- THE ERROR
--   there is no unique or exclusion constraint matching the ON CONFLICT
--   specification
--
-- THE CAUSE
-- SECURITY_P2 created the uniqueness as a PARTIAL index:
--
--   create unique index attendance_game_uuid_player_idx
--     on attendance (game_uuid, player_id) where game_uuid is not null;
--
-- and mark_attendance says:
--
--   on conflict (game_uuid, player_id)
--
-- Postgres will only infer a partial index for ON CONFLICT when the statement
-- repeats the index's WHERE predicate. Without it there is, as far as the
-- planner is concerned, no matching index at all, so the insert is rejected
-- before it ever touches a row.
--
-- The predicate was correct when it was written: game_uuid was being
-- backfilled and could be null on old rows. The insert just never learned to
-- say so.
--
-- THE FIX
-- Repeat the predicate on the conflict target. Nothing else changes, and all
-- the existing authorisation checks are preserved exactly.
-- ============================================================================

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

  -- The game must exist.
  select g.season_id, g.home_team, g.away_team
    into v_season, v_home, v_away
  from games g where g.id = p_game;
  if v_season is null then raise exception 'no such game' using errcode = '42501'; end if;

  -- The captain's team must actually be playing in it.
  if v_team <> v_home and v_team <> v_away then
    raise exception 'your team is not playing in that game' using errcode = '42501';
  end if;

  -- The player must be on that team, and in the same season as the game.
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
  -- The WHERE is what makes the partial index usable for inference. Remove it
  -- and this fails again with "no unique or exclusion constraint matching".
  on conflict (game_uuid, player_id) where game_uuid is not null
  do update set status = excluded.status, noted_by = excluded.noted_by, updated_at = now();
end; $$;

revoke all on function mark_attendance(uuid, uuid, uuid, text) from public, anon, authenticated;
grant execute on function mark_attendance(uuid, uuid, uuid, text) to anon;

notify pgrst, 'reload schema';


-- ============================================================================
-- Checks. Run separately.
-- ============================================================================
-- 1. The index really is partial, which is why the predicate is needed:
--      select indexname, indexdef from pg_indexes
--      where tablename = 'attendance';
--
-- 2. After marking somebody IN on the team page:
--      select a.status, a.noted_by, a.updated_at, p.full_name
--      from attendance a join players p on p.id = a.player_id
--      order by a.updated_at desc limit 5;
--
-- 3. Marking the same player again must UPDATE, not duplicate:
--      select game_uuid, player_id, count(*)
--      from attendance where game_uuid is not null
--      group by 1,2 having count(*) > 1;
--    Expect no rows.
