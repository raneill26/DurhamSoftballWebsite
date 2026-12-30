-- ============================================================================
-- Playoffs, part 3: rescheduling a round without redrawing it
--
-- Run after golive_11_playoff_admin.sql. Safe to run again.
--
-- WHY THIS EXISTS
-- Generating a round and scheduling it were the same action, so the only way
-- to put a date on a bracket was to regenerate it, and regenerating refuses
-- once a game has been played. That left no way to date a tournament that
-- had already happened, which is exactly the common case when results are
-- being entered after the fact.
--
-- admin_save_game cannot stand in for this. It sets league to the home
-- team's league, and a playoff game deliberately carries no league because
-- it crosses the A/B line; it also rewrites the scores from its own
-- defaults, so calling it to move a date would quietly blank a result.
-- This touches the date and the time and nothing else.
-- ============================================================================

drop function if exists admin_reschedule_playoff_round(uuid, uuid, integer, date, time, integer);
create or replace function admin_reschedule_playoff_round(
  p_token uuid, p_bracket uuid, p_round integer,
  p_date date, p_first_time time default '09:10', p_minutes integer default 55)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_n integer := 0; r record;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_date is null then raise exception 'pick a date'; end if;
  if not exists (select 1 from playoff_brackets where id = p_bracket) then
    raise exception 'no such bracket';
  end if;

  -- Same order of play the generator uses: worst matchup first, best last,
  -- so the round builds towards the top seeds. Played games are moved too,
  -- because a result does not stop a date being corrected, and nothing here
  -- can touch a score.
  for r in
    select g.id,
           row_number() over (
             order by least(coalesce(g.home_seed, 99), coalesce(g.away_seed, 99)) desc,
                      g.slot
           ) - 1 as k
    from games g
    where g.bracket_id = p_bracket and g.round = p_round and g.stage = 'playoff'
  loop
    update games
       set game_date = p_date,
           game_time = p_first_time + (r.k * p_minutes || ' minutes')::interval
     where id = r.id;
    v_n := v_n + 1;
  end loop;

  return jsonb_build_object('round', p_round, 'moved', v_n, 'date', p_date);
end; $$;

-- One game. The round-level version above spaces games evenly, which is how
-- a slate is first laid out, but real games drift: a round can run two games
-- at times that are nothing like 55 minutes apart. This moves a single game
-- and leaves the rest of the round where it is.
drop function if exists admin_reschedule_playoff_game(uuid, uuid, date, time);
create or replace function admin_reschedule_playoff_game(
  p_token uuid, p_game uuid, p_date date, p_time time)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_stage text; v_date date; v_time time;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  select stage, game_date, game_time into v_stage, v_date, v_time
    from games where id = p_game;
  if v_stage is null then raise exception 'no such game'; end if;
  if v_stage <> 'playoff' then
    raise exception 'that is not a tournament game';
  end if;

  -- Either may be left out, so a time can be corrected without restating the
  -- date and the other way round.
  update games
     set game_date = coalesce(p_date, v_date),
         game_time = coalesce(p_time, v_time)
   where id = p_game;

  return jsonb_build_object('date', coalesce(p_date, v_date),
                            'time', coalesce(p_time, v_time));
end; $$;

revoke all on function admin_reschedule_playoff_round(uuid, uuid, integer, date, time, integer)
  from public, anon, authenticated;
grant execute on function admin_reschedule_playoff_round(uuid, uuid, integer, date, time, integer)
  to anon;
revoke all on function admin_reschedule_playoff_game(uuid, uuid, date, time)
  from public, anon, authenticated;
grant execute on function admin_reschedule_playoff_game(uuid, uuid, date, time) to anon;
