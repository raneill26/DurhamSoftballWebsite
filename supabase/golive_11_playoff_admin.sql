-- ============================================================================
-- Playoffs, part 2: seeding, bracket building and round generation
--
-- Run after golive_10_playoffs.sql. Safe to run again.
--
-- Nothing in here decides anything on its own. admin_build_playoffs lays out
-- the brackets the rule book calls for and seeds them from the final
-- standings; every seed, game, date and time it produces can then be changed
-- by hand on the Playoffs tab. It refuses to run if playoff games already
-- have scores, so a rebuild cannot quietly erase a result.
-- ============================================================================

-- ---------------------------------------------------------------- standings
-- Final regular-season order within a league, on record alone: a tie is half
-- a win, rainouts and unplayed games are ignored, playoff games never count.
--
-- THIS DOES NOT APPLY THE RULE BOOK'S TIE-BREAKERS, and is only a fallback
-- for building a bracket straight from the SQL console. The real order comes
-- from the Playoffs tab, which sends the ranking it worked out.
--
-- The tie-breakers are head-to-head among the tied teams, then wins against
-- the top 4 and top 8 teams outside the tie, then head-to-head runs scored,
-- then run differential, with a partly-split group starting again from the
-- top. Expressing that in SQL would mean a second copy of a rule set that
-- has to agree with the one the standings table already uses, and the two
-- would drift. So there is one implementation, in assets/js/data.js, where
-- it is covered by tests, and this is the crude stand-in. admin_build_playoffs
-- says so in its result when it has to fall back to it.
drop function if exists season_standings_rank(text);
create or replace function season_standings_rank(p_season text)
returns table (team_id text, league text, rnk integer)
language sql stable security definer set search_path = public, extensions as $$
  with played as (
    select g.home_team, g.away_team, g.home_score, g.away_score
    from games g
    where g.season_id = p_season
      and g.stage = 'regular'
      and g.status <> 'rainout'
      and g.home_score is not null
      and g.away_score is not null
  ),
  sides as (
    select home_team as tid, home_score as sf, away_score as sa from played
    union all
    select away_team,        away_score,       home_score      from played
  ),
  agg as (
    select t.id as tid, t.league,
           count(s.tid)                                              as gp,
           count(*) filter (where s.sf > s.sa)                       as w,
           count(*) filter (where s.sf = s.sa)                       as d,
           coalesce(sum(s.sf),0)                                     as rs,
           coalesce(sum(s.sa),0)                                     as ra
    from teams t
    left join sides s on s.tid = t.id
    where t.season_id = p_season
    group by t.id, t.league
  )
  select tid, league,
         (row_number() over (
            partition by league
            order by case when gp = 0 then 0
                          else (w + d / 2.0) / gp end desc,
                     (rs - ra) desc, rs desc, tid
          ))::integer
  from agg;
$$;

-- ---------------------------------------------------------------- brackets
drop function if exists admin_save_bracket(uuid, text, uuid, text, integer, integer, text);
create or replace function admin_save_bracket(
  p_token uuid, p_season text, p_id uuid, p_name text,
  p_size integer, p_order integer, p_note text default null)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if coalesce(trim(p_name),'') = '' then
    raise exception 'the bracket needs a name';
  end if;
  if p_size not in (2,4,8,16) then
    raise exception 'a bracket holds 2, 4, 8 or 16 teams, not %', p_size;
  end if;

  if p_id is null then
    insert into playoff_brackets (season_id, name, size, sort_order, note)
    values (p_season, trim(p_name), p_size, coalesce(p_order,0), nullif(trim(coalesce(p_note,'')),''))
    returning id into v_id;
  else
    -- Shrinking a bracket would orphan seeds and games, so say so plainly.
    if exists (select 1 from playoff_seeds where bracket_id = p_id and seed > p_size) then
      raise exception 'some seeds are higher than %, remove them before shrinking the bracket', p_size;
    end if;
    update playoff_brackets
       set name = trim(p_name), size = p_size,
           sort_order = coalesce(p_order, sort_order),
           note = nullif(trim(coalesce(p_note,'')),'')
     where id = p_id
    returning id into v_id;
    if v_id is null then raise exception 'no such bracket'; end if;
  end if;
  return v_id;
end; $$;

drop function if exists admin_delete_bracket(uuid, uuid);
create or replace function admin_delete_bracket(p_token uuid, p_id uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_games integer; v_seeds integer; v_name text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  select name into v_name from playoff_brackets where id = p_id;
  if v_name is null then raise exception 'no such bracket'; end if;
  select count(*) into v_games from games where bracket_id = p_id;
  select count(*) into v_seeds from playoff_seeds where bracket_id = p_id;
  delete from playoff_brackets where id = p_id;   -- cascades seeds and games
  return jsonb_build_object('bracket', v_name, 'games', v_games, 'seeds', v_seeds);
end; $$;

-- ---------------------------------------------------------------- seeding
-- One seed. Passing a null team clears that seed.
drop function if exists admin_set_playoff_seed(uuid, uuid, integer, text);
create or replace function admin_set_playoff_seed(
  p_token uuid, p_bracket uuid, p_seed integer, p_team text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare v_size integer; v_season text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  select size, season_id into v_size, v_season
    from playoff_brackets where id = p_bracket;
  if v_size is null then raise exception 'no such bracket'; end if;
  if p_seed < 1 or p_seed > v_size then
    raise exception 'seed % is outside this bracket, which holds %', p_seed, v_size;
  end if;

  if p_team is null then
    delete from playoff_seeds where bracket_id = p_bracket and seed = p_seed;
    return;
  end if;

  if not exists (select 1 from teams where id = p_team and season_id = v_season) then
    raise exception 'that team is not in this season';
  end if;

  -- A team can only hold one seed in the bracket, so move it rather than
  -- letting the unique index reject the write.
  delete from playoff_seeds where bracket_id = p_bracket and team_id = p_team;
  insert into playoff_seeds (bracket_id, seed, team_id)
  values (p_bracket, p_seed, p_team)
  on conflict (bracket_id, seed) do update set team_id = excluded.team_id;
end; $$;

-- ---------------------------------------------------------------- build
-- Lay out the brackets the rule book calls for and seed them from the final
-- standings.
--
--   split league (both A and B have teams), 2 weeks
--     Championship  top 6 of A, then top 2 of B
--     then whatever is left, A first in order and B after, carved into
--     brackets of 8, then 4, then 2
--
--   single league, 2 weeks   8, then 8 / 4 / 2 until the teams run out
--   single league, 1 week    4s until the teams run out, a 2 at the end
--
-- Teams left over in a group too small or too odd to make a bracket are
-- reported back rather than quietly dropped.
--
-- p_order_a and p_order_b are each league's teams already in seeding order,
-- tie-breakers applied, as worked out by the Playoffs tab. Leaving them null
-- falls back to ordering on record alone, which cannot separate tied teams;
-- the result says so when that happens.
drop function if exists admin_build_playoffs(uuid, text, integer);
drop function if exists admin_build_playoffs(uuid, text, integer, text[], text[]);
create or replace function admin_build_playoffs(
  p_token uuid, p_season text, p_weeks integer default 2,
  p_order_a text[] default null, p_order_b text[] default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_pool   text[] := '{}';
  v_rest   text[] := '{}';
  v_nA     integer;
  v_nB     integer;
  v_sizes  integer[] := '{}';
  -- Two sets, because the rule book names them differently depending on how
  -- many there are: three brackets reads "Consolation", four reads "First
  -- Consolation". Either way these are only starting names, editable after.
  v_names  text[];
  v_n3     text[] := array['Championship','Consolation','Second Consolation','Third Consolation'];
  v_n4     text[] := array['Championship','First Consolation','Second Consolation','Third Consolation'];
  v_max    integer;
  v_take   integer;
  v_left   integer;
  v_i      integer;
  v_at     integer := 1;
  v_ord_a  text[];
  v_ord_b  text[];
  v_ranked boolean := false;
  v_bid    uuid;
  v_out    jsonb := '[]'::jsonb;
  v_scored integer;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_weeks not in (1,2) then raise exception 'playoffs run over 1 or 2 weeks'; end if;

  -- Never wipe a tournament that has already been played.
  select count(*) into v_scored
    from games g join playoff_brackets b on b.id = g.bracket_id
   where b.season_id = p_season and g.home_score is not null;
  if v_scored > 0 then
    raise exception 'this season already has % played playoff game(s). Delete them first if you really want to rebuild', v_scored;
  end if;

  delete from playoff_brackets where season_id = p_season;

  select count(*) filter (where league = 'A'), count(*) filter (where league = 'B')
    into v_nA, v_nB
    from teams where season_id = p_season;

  if v_nA + v_nB = 0 then raise exception 'this season has no teams'; end if;

  -- Use the ranking the Playoffs tab sent. Only fall back to ordering on
  -- record alone when it sent none, and say so in the result.
  if p_order_a is null and p_order_b is null then
    v_ranked := true;
    select array_agg(team_id order by rnk) into v_ord_a
      from season_standings_rank(p_season) where league = 'A';
    select array_agg(team_id order by rnk) into v_ord_b
      from season_standings_rank(p_season) where league = 'B';
    v_ranked := false;
  else
    v_ord_a := coalesce(p_order_a, '{}');
    v_ord_b := coalesce(p_order_b, '{}');
    v_ranked := true;
    -- A list that does not name every team in its league would seed some
    -- teams and silently drop others, so refuse rather than half-build.
    if (select count(*) from teams where season_id = p_season and league = 'A')
       <> coalesce(array_length(v_ord_a,1),0)
    or (select count(*) from teams where season_id = p_season and league = 'B')
       <> coalesce(array_length(v_ord_b,1),0) then
      raise exception 'the seeding order sent does not cover every team in the season';
    end if;
  end if;

  v_ord_a := coalesce(v_ord_a, '{}');
  v_ord_b := coalesce(v_ord_b, '{}');

  if v_nA > 0 and v_nB > 0 and p_weeks = 2 and v_nA >= 6 and v_nB >= 2 then
    -- Split league. The championship is the top 6 of A and the top 2 of B.
    v_pool := v_ord_a[1:6] || v_ord_b[1:2];
    -- Everyone else: the rest of A in order, then the rest of B in order.
    v_rest := v_ord_a[7:] || v_ord_b[3:];
    v_sizes := array[8];
    v_max   := 8;
  else
    -- One league, or too small to split the usual way. Straight rank order.
    v_rest := v_ord_a || v_ord_b;
    v_max := case when p_weeks = 2 then 8 else 4 end;
  end if;

  -- Carve the remainder into the largest brackets that fit.
  v_left := coalesce(array_length(v_rest,1),0);
  while v_left > 0 loop
    v_take := null;
    foreach v_i in array array[16,8,4,2] loop
      if v_i <= v_max and v_i <= v_left then v_take := v_i; exit; end if;
    end loop;
    exit when v_take is null;        -- 1 or 3 teams left: nothing clean to build
    v_sizes := v_sizes || v_take;
    v_left  := v_left - v_take;
  end loop;

  v_names := case when coalesce(array_length(v_sizes,1),0) >= 4 then v_n4 else v_n3 end;

  -- Create each bracket and seed it from the pools, in order.
  for v_i in 1 .. coalesce(array_length(v_sizes,1),0) loop
    insert into playoff_brackets (season_id, name, size, sort_order, note)
    values (p_season,
            coalesce(v_names[v_i], 'Bracket ' || v_i),
            v_sizes[v_i],
            v_i,
            case when v_i = 2 and v_nA > 0 and v_nB > 0
                 then 'Both finalists play in the A League next season'
                 else null end)
    returning id into v_bid;

    declare v_s integer; v_team text;
    begin
      for v_s in 1 .. v_sizes[v_i] loop
        if v_i = 1 and array_length(v_pool,1) is not null then
          v_team := v_pool[v_s];
        else
          v_team := v_rest[v_at];
          v_at := v_at + 1;
        end if;
        if v_team is not null then
          insert into playoff_seeds (bracket_id, seed, team_id)
          values (v_bid, v_s, v_team);
        end if;
      end loop;
    end;

    v_out := v_out || jsonb_build_object(
      'bracket', coalesce(v_names[v_i], 'Bracket ' || v_i), 'size', v_sizes[v_i]);
  end loop;

  return jsonb_build_object(
    'brackets', v_out,
    'teams', v_nA + v_nB,
    'unseeded', greatest(v_left, 0),
    'tiebreakers', v_ranked,
    'note', concat_ws(' ',
      case when v_left > 0
           then v_left || ' team(s) did not fit a bracket and were left out.'
           end,
      case when not v_ranked
           then 'Seeded on record alone: no tie-breaker order was supplied, '
             || 'so any teams level on percentage may be in the wrong order.'
           end));
end; $$;

-- ---------------------------------------------------------------- rounds
-- The order seeds are laid down the first round, so that the bracket halves
-- come out right. Built by doubling: start with [1], and at each size every
-- seed s gains its opposite, size + 1 - s, beside it.
--
--   2   1 2
--   4   1 4  2 3
--   8   1 8  4 5  2 7  3 6
--  16   1 16  8 9  4 13  5 12  2 15  7 10  3 14  6 11
--
-- Reading it two at a time gives the first round, and adjacent games then
-- feed the next round. Pairing 1v8 with 2v7 instead, which is what this
-- replaces, would have sent the top two seeds into the same semifinal: in
-- 2026 that would have been Bull City against Housing in the last four
-- rather than the final.
drop function if exists bracket_seed_order(integer);
create or replace function bracket_seed_order(p_size integer)
returns integer[] language plpgsql immutable set search_path = public, extensions as $$
declare v_ord integer[] := array[1]; v_new integer[]; v_m integer := 1; v_s integer;
begin
  while v_m < p_size loop
    v_m := v_m * 2;
    v_new := '{}';
    foreach v_s in array v_ord loop
      v_new := v_new || v_s || (v_m + 1 - v_s);
    end loop;
    v_ord := v_new;
  end loop;
  return v_ord;
end; $$;
revoke all on function bracket_seed_order(integer) from public, anon, authenticated;

-- Generate one round of a bracket.
--
-- Round 1 pairs the seeds the usual way: 1 v 8, 2 v 7, 3 v 6, 4 v 5, so the
-- top seed meets the bottom one. Later rounds pair the winners of the
-- previous round in slot order, which is what makes a bracket a bracket.
-- Re-running a round replaces it, and refuses if that round has been played.
drop function if exists admin_generate_playoff_round(uuid, uuid, integer, date, time, integer);
create or replace function admin_generate_playoff_round(
  p_token uuid, p_bracket uuid, p_round integer,
  p_date date, p_first_time time default '09:00', p_minutes integer default 55)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_size   integer; v_season text; v_venue text;
  v_rounds integer; v_pairs integer; v_label text;
  v_i integer; v_home text; v_away text; v_hs integer; v_as integer;
  v_made integer := 0; v_played integer;
  v_ord integer[];
  r record;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  select size, season_id into v_size, v_season from playoff_brackets where id = p_bracket;
  if v_size is null then raise exception 'no such bracket'; end if;

  -- Rounds in the bracket. Written out rather than derived with a logarithm,
  -- which on 8 can land a hair under 3 in floating point.
  v_rounds := case v_size when 2 then 1 when 4 then 2
                          when 8 then 3 when 16 then 4 end;
  if p_round < 1 or p_round > v_rounds then
    raise exception 'this bracket has % round(s)', v_rounds;
  end if;
  v_pairs := v_size / (2 ^ p_round)::integer;       -- 8: 4, then 2, then 1

  select count(*) into v_played
    from games where bracket_id = p_bracket and round = p_round and home_score is not null;
  if v_played > 0 then
    raise exception 'round % already has % played game(s)', p_round, v_played;
  end if;
  delete from games where bracket_id = p_bracket and round = p_round;

  -- Final, Semifinal, Quarterfinal, counting back from the last round.
  v_label := case v_rounds - p_round
               when 0 then 'Final' when 1 then 'Semifinal'
               when 2 then 'Quarterfinal' else 'Round ' || p_round end;

  select coalesce(max(venue),'Pineywood Park') into v_venue
    from games where season_id = v_season;

  for v_i in 1 .. v_pairs loop
    if p_round = 1 then
      -- Seeds in bracket order, read two at a time.
      v_ord := bracket_seed_order(v_size);
      v_hs := v_ord[v_i * 2 - 1]; v_as := v_ord[v_i * 2];
      select team_id into v_home from playoff_seeds where bracket_id = p_bracket and seed = v_hs;
      select team_id into v_away from playoff_seeds where bracket_id = p_bracket and seed = v_as;
    else
      -- winners of the two feeding slots, in order
      v_home := null; v_away := null; v_hs := null; v_as := null;
      for r in
        select g.home_team, g.away_team, g.home_score, g.away_score,
               g.home_seed, g.away_seed, g.slot
        from games g
        where g.bracket_id = p_bracket and g.round = p_round - 1
          and g.slot in (v_i * 2 - 1, v_i * 2)
        order by g.slot
      loop
        if r.home_score is null or r.away_score is null then
          raise exception 'round % slot % has no result yet', p_round - 1, r.slot;
        end if;
        if r.home_score = r.away_score then
          raise exception 'round % slot % is tied, a playoff game needs a winner', p_round - 1, r.slot;
        end if;
        if v_home is null then
          if r.home_score > r.away_score then v_home := r.home_team; v_hs := r.home_seed;
          else v_home := r.away_team; v_hs := r.away_seed; end if;
        else
          if r.home_score > r.away_score then v_away := r.home_team; v_as := r.home_seed;
          else v_away := r.away_team; v_as := r.away_seed; end if;
        end if;
      end loop;
    end if;

    continue when v_home is null or v_away is null;   -- seat not filled yet

    insert into games (season_id, game_date, game_time, home_team, away_team,
                       league, venue, status, stage, bracket_id,
                       round, round_label, slot, home_seed, away_seed)
    values (v_season, p_date, p_first_time,
            v_home, v_away, null, v_venue, 'scheduled', 'playoff', p_bracket,
            p_round, v_label, v_i, v_hs, v_as);
    v_made := v_made + 1;
  end loop;

  -- Times go on afterwards, because the order of play is not the order of
  -- the bracket. The best matchup closes the round, so a day builds towards
  -- the top seeds rather than opening with them: with eight teams that puts
  -- 4 v 5 first and 1 v 8 last. Slot still decides who plays whom, so the
  -- bracket drawing is unaffected.
  with ranked as (
    select g.id,
           row_number() over (
             order by least(coalesce(g.home_seed, 99), coalesce(g.away_seed, 99)) desc,
                      g.slot
           ) - 1 as k
    from games g
    where g.bracket_id = p_bracket and g.round = p_round and g.stage = 'playoff'
  )
  update games g
     set game_time = p_first_time + (r.k * p_minutes || ' minutes')::interval
    from ranked r
   where r.id = g.id;

  return jsonb_build_object('round', p_round, 'label', v_label,
                            'created', v_made, 'expected', v_pairs);
end; $$;

-- One game by hand, for anything the generator cannot know: a replayed
-- rainout, a bracket that does not pair the usual way, a third-place game.
drop function if exists admin_add_playoff_game(uuid, uuid, integer, text, integer, date, time, text, text);
create or replace function admin_add_playoff_game(
  p_token uuid, p_bracket uuid, p_round integer, p_label text, p_slot integer,
  p_date date, p_time time, p_home text, p_away text)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare v_season text; v_venue text; v_id uuid; v_hs integer; v_as integer;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  select season_id into v_season from playoff_brackets where id = p_bracket;
  if v_season is null then raise exception 'no such bracket'; end if;
  if p_home = p_away then raise exception 'a team cannot play itself'; end if;
  if not exists (select 1 from teams where id = p_home and season_id = v_season)
  or not exists (select 1 from teams where id = p_away and season_id = v_season) then
    raise exception 'both teams must be in this season';
  end if;

  select seed into v_hs from playoff_seeds where bracket_id = p_bracket and team_id = p_home;
  select seed into v_as from playoff_seeds where bracket_id = p_bracket and team_id = p_away;
  select coalesce(max(venue),'Pineywood Park') into v_venue from games where season_id = v_season;

  insert into games (season_id, game_date, game_time, home_team, away_team,
                     league, venue, status, stage, bracket_id,
                     round, round_label, slot, home_seed, away_seed)
  values (v_season, p_date, p_time, p_home, p_away, null, v_venue, 'scheduled',
          'playoff', p_bracket, coalesce(p_round,1),
          nullif(trim(coalesce(p_label,'')),''),
          coalesce(p_slot, (select coalesce(max(slot),0) + 1 from games
                             where bracket_id = p_bracket and round = coalesce(p_round,1))),
          v_hs, v_as)
  returning id into v_id;
  return v_id;
end; $$;

-- ---------------------------------------------------------------- grants
do $$
declare f text;
begin
  foreach f in array array[
    'admin_save_bracket(uuid, text, uuid, text, integer, integer, text)',
    'admin_delete_bracket(uuid, uuid)',
    'admin_set_playoff_seed(uuid, uuid, integer, text)',
    'admin_build_playoffs(uuid, text, integer, text[], text[])',
    'admin_generate_playoff_round(uuid, uuid, integer, date, time, integer)',
    'admin_add_playoff_game(uuid, uuid, integer, text, integer, date, time, text, text)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to anon', f);
  end loop;
end $$;

-- season_standings_rank is read by admin_build_playoffs only, through the
-- definer chain, so it stays unreachable from the client.
revoke all on function season_standings_rank(text) from public, anon, authenticated;
