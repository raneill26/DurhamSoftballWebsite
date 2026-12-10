-- ============================================================================
-- Fix: the generated schedule gave byes, and double-booked teams
--
-- Run once in the Supabase SQL editor. Safe to run again.
--
-- THE BUG
-- The old pairing rule was a one-line attempt at the circle method:
--
--     b.n = ((total - 1) - ((a.n + v_week) % (total - 1))) % total
--
-- It is right for week 0 and wrong for every week after. With 10 teams:
--
--     week 0:  5 games, no byes, nobody doubled        <- fine
--     week 1:  5 games, team 4 idle, team 8 plays twice
--     week 2:  5 games, team 8 idle, team 7 plays twice
--     week 3:  5 games, team 3 idle, team 6 plays twice
--
-- The game count looked right, which is why it passed a glance. It was not
-- just byes: a team was being booked for two games in the same afternoon.
--
-- THE FIX
-- A proper circle method. The last team is fixed and the other n-1 rotate one
-- place each round. Over n-1 rounds every team plays every other exactly once,
-- and nobody ever sits out or appears twice.
--
-- Home and away is then assigned greedily: of the two teams in a pairing, the
-- one with fewer home games so far gets the home slot. Over a season that
-- lands every team on an identical home count, or within one of it when the
-- number of weeks is odd.
--
-- SLOT ORDER
-- Each week's fixtures from both leagues are collected first, shuffled, and
-- only then given times. Writing league by league meant A League always took
-- the morning and B League always the afternoon.
--
-- ODD TEAM COUNTS
-- With an odd number of teams a bye is unavoidable, so rather than silently
-- producing one, this refuses and says which league to fix. The check runs
-- BEFORE anything is deleted, so a refused run changes nothing.
-- ============================================================================

create or replace function admin_generate_schedule(
  p_token uuid, p_season text, p_first_date date, p_weeks integer,
  p_first_time time default '09:10', p_slot_minutes integer default 55)
returns integer language plpgsql security definer set search_path = public, extensions as $$
declare
  v_made  integer := 0;
  v_week  integer;
  v_date  date;
  v_slot  integer;
  v_ids   text[];
  v_n     integer;   -- teams in this league
  v_m     integer;   -- rotation size, n - 1
  v_r     integer;   -- round within the round robin
  v_i     integer;   -- pair index inside the round
  v_pa    integer;   -- rotation position of side A
  v_pb    integer;   -- rotation position of side B
  v_ta    text;
  v_tb    text;
  v_home  text;
  v_away  text;
  v_ha    integer;
  v_hb    integer;
  -- home games booked so far, keyed by team id. Carried across weeks and
  -- leagues, which is what keeps the home/away split even.
  v_hc    jsonb := '{}'::jsonb;
  -- one week's fixtures, held back so both leagues can be shuffled together
  v_wh    text[];    -- home team per fixture
  v_wa    text[];    -- away team per fixture
  v_wl    text[];    -- league per fixture
  v_k     integer;
  v_j     integer;
  v_tmp   text;
  rec     record;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_weeks is null or p_weeks < 1 then raise exception 'weeks must be at least 1'; end if;
  if p_first_date is null then raise exception 'a first game day is required'; end if;

  -- Validate every league before touching the existing slate.
  if not exists (select 1 from teams where season_id = p_season) then
    raise exception 'that season has no teams yet';
  end if;

  for rec in
    select league, count(*) as n from teams where season_id = p_season group by league order by league
  loop
    if rec.n < 2 then
      raise exception '% League has only % team(s), so there is nobody to play.', rec.league, rec.n;
    end if;
    if rec.n % 2 = 1 then
      raise exception
        '% League has % teams. An odd number means one team sits out every week. Add or remove a team so the league has an even count, then generate again.',
        rec.league, rec.n;
    end if;
  end loop;

  delete from games where season_id = p_season and status = 'scheduled';

  for v_week in 0 .. p_weeks - 1 loop
    v_date := p_first_date + (v_week * 7);
    v_wh := '{}'; v_wa := '{}'; v_wl := '{}';

    -- Build the whole week first, both leagues, WITHOUT assigning times. The
    -- old version wrote each league straight out, which handed A League every
    -- early slot and pushed B League to the end of the day. Times are dealt
    -- out after the shuffle below.
    for rec in
      select distinct league from teams where season_id = p_season order by league
    loop
      select array_agg(id order by name) into v_ids
      from teams where season_id = p_season and league = rec.league;

      v_n := array_length(v_ids, 1);
      v_m := v_n - 1;
      v_r := v_week % v_m;          -- the round robin repeats once it is used up

      -- i = 0 is the fixed team against whoever is at rotation slot r.
      -- i >= 1 walks outwards from that slot in both directions.
      for v_i in 0 .. (v_n / 2) - 1 loop
        if v_i = 0 then
          v_ta := v_ids[v_n];
          v_tb := v_ids[(v_r % v_m) + 1];
        else
          v_pa := (v_r + v_i) % v_m;
          -- Postgres % keeps the sign of the left operand, so add v_m first.
          v_pb := ((v_r - v_i) % v_m + v_m) % v_m;
          v_ta := v_ids[v_pa + 1];
          v_tb := v_ids[v_pb + 1];
        end if;

        v_ha := coalesce((v_hc ->> v_ta)::integer, 0);
        v_hb := coalesce((v_hc ->> v_tb)::integer, 0);

        if v_ha < v_hb then
          v_home := v_ta; v_away := v_tb;
        elsif v_hb < v_ha then
          v_home := v_tb; v_away := v_ta;
        elsif (v_r + v_i) % 2 = 0 then      -- tie: alternate so it does not drift
          v_home := v_ta; v_away := v_tb;
        else
          v_home := v_tb; v_away := v_ta;
        end if;

        v_hc := jsonb_set(v_hc, array[v_home],
                          to_jsonb(coalesce((v_hc ->> v_home)::integer, 0) + 1));

        v_wh := array_append(v_wh, v_home);
        v_wa := array_append(v_wa, v_away);
        v_wl := array_append(v_wl, rec.league);
      end loop;
    end loop;

    -- Fisher-Yates over the week's fixtures, so A and B League games are
    -- interleaved through the afternoon instead of block-scheduled.
    for v_k in reverse array_length(v_wh, 1) .. 2 loop
      v_j := 1 + floor(random() * v_k)::integer;
      if v_j <> v_k then
        v_tmp := v_wh[v_k]; v_wh[v_k] := v_wh[v_j]; v_wh[v_j] := v_tmp;
        v_tmp := v_wa[v_k]; v_wa[v_k] := v_wa[v_j]; v_wa[v_j] := v_tmp;
        v_tmp := v_wl[v_k]; v_wl[v_k] := v_wl[v_j]; v_wl[v_j] := v_tmp;
      end if;
    end loop;

    -- Deal out the time slots in the shuffled order.
    v_slot := 0;
    for v_k in 1 .. array_length(v_wh, 1) loop
      insert into games (season_id, game_date, game_time, home_team, away_team, league)
      values (p_season, v_date,
              p_first_time + (v_slot * p_slot_minutes || ' minutes')::interval,
              v_wh[v_k], v_wa[v_k], v_wl[v_k]);
      v_slot := v_slot + 1;
      v_made := v_made + 1;
    end loop;
  end loop;

  return v_made;
end; $$;

revoke all on function admin_generate_schedule(uuid, text, date, integer, time, integer) from public, anon;
grant execute on function admin_generate_schedule(uuid, text, date, integer, time, integer) to anon;

notify pgrst, 'reload schema';

-- Verification queries live in supabase/verify_schedule.sql, deliberately
-- kept out of this file. The SQL editor runs a script as one transaction, so
-- a mistake in a read-only check would roll the function back with it.
