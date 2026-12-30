-- ============================================================================
-- Playoffs, part 1: schema and read paths
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Part 2 is golive_11_playoff_admin.sql. Run this one first.
--
-- WHAT THE RULE BOOK ASKS FOR
-- The bracket set is not fixed. It depends on how many teams are in the
-- league and how many weeks are left for playoffs:
--
--   12 teams            Championship 1-8, Consolation 9-12
--   14 teams, 2 weeks   Championship 1-8, Consolation 9-12, 13 v 14 one game
--   14 teams, 1 week    four four-team brackets: 1-4, 5-8, 9-12, 13-14
--   20 teams, 2 weeks   Championship  A1-A6 + B1-B2
--                       Consolation   A7-A10 + B3-B6, its finalists go up to
--                                     the A League next season
--                       Extra         B7-B10
--
-- So a bracket is a record, not a column value. A season has as many as it
-- needs, each with a name, a size and a display order, and the admin can add
-- or rename one without a migration. The presets above are generated on the
-- Playoffs tab; everything they produce is editable afterwards.
--
-- Promotion and relegation are not automated. This records who played whom
-- and who won. Which league a team starts in next season stays a decision
-- made on the Seasons tab.
--
-- WHY THE GAME COLUMNS LIVE ON games
-- A playoff game is still a game: same teams, date, venue, score entry and
-- attendance. A separate table would force every read path to learn about
-- two kinds of fixture. Instead a game carries a stage, and everything that
-- counts toward the standings filters on it.
-- ============================================================================

-- ---------------------------------------------------------------- brackets
create table if not exists playoff_brackets (
  id         uuid primary key default gen_random_uuid(),
  season_id  text    not null references seasons(id) on delete cascade,
  name       text    not null,
  size       integer not null check (size in (2,4,8,16)),
  sort_order integer not null default 0,
  note       text,
  created_at timestamptz not null default now(),
  unique (season_id, name)
);

alter table playoff_brackets enable row level security;

-- Who is in a bracket and at what seed. Kept apart from games because
-- seeding is settled once for the whole tournament and then drives every
-- round, and because a team holds a seed whether or not its first game has
-- been generated yet.
create table if not exists playoff_seeds (
  bracket_id uuid    not null references playoff_brackets(id) on delete cascade,
  seed       integer not null check (seed between 1 and 16),
  team_id    text    not null references teams(id) on delete cascade,
  primary key (bracket_id, seed),
  unique (bracket_id, team_id)
);

alter table playoff_seeds enable row level security;

-- A team belongs to one bracket per season. That spans two tables, so it is
-- a trigger rather than a constraint.
create or replace function playoff_seed_one_bracket()
returns trigger language plpgsql set search_path = public, extensions as $$
declare v_season text; v_clash text;
begin
  select season_id into v_season from playoff_brackets where id = new.bracket_id;
  select b.name into v_clash
    from playoff_seeds s
    join playoff_brackets b on b.id = s.bracket_id
   where b.season_id = v_season
     and s.team_id = new.team_id
     and s.bracket_id <> new.bracket_id
   limit 1;
  if v_clash is not null then
    raise exception 'that team is already seeded in the % bracket', v_clash
      using errcode = '23505';
  end if;
  return new;
end; $$;

drop trigger if exists playoff_seed_one_bracket_t on playoff_seeds;
create trigger playoff_seed_one_bracket_t
  before insert or update on playoff_seeds
  for each row execute function playoff_seed_one_bracket();

-- ---------------------------------------------------------------- game cols
alter table games add column if not exists stage text not null default 'regular';
alter table games add column if not exists bracket_id uuid references playoff_brackets(id) on delete cascade;
alter table games add column if not exists round integer;
alter table games add column if not exists round_label text;
alter table games add column if not exists slot integer;
alter table games add column if not exists home_seed integer;
alter table games add column if not exists away_seed integer;

-- Added separately so re-running cannot fail on a constraint already there.
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'games_stage_chk') then
    alter table games add constraint games_stage_chk
      check (stage in ('regular','playoff'));
  end if;
  -- A playoff game must say which bracket it is in; a regular one must not.
  if not exists (select 1 from pg_constraint where conname = 'games_stage_bracket_chk') then
    alter table games add constraint games_stage_bracket_chk
      check ((stage = 'playoff' and bracket_id is not null)
          or (stage = 'regular' and bracket_id is null));
  end if;
end $$;

-- Playoff games cross the A/B line, so league is left null on them.
alter table games alter column league drop not null;

create index if not exists games_playoff_idx
  on games (season_id, stage, bracket_id, round, slot);

-- ---------------------------------------------------------------- reads
-- list_games gains the playoff columns. Everything that builds standings
-- filters on stage, so the column has to travel with the row.
drop function if exists list_games(text, uuid);
create or replace function list_games(p_season text, p_token uuid default null)
returns table (id uuid, legacy_id integer, season_id text, game_date date,
               game_time time, home_team text, away_team text, venue text,
               home_score integer, away_score integer, league text, status text,
               stage text, bracket_id uuid, bracket_name text,
               round integer, round_label text, slot integer,
               home_seed integer, away_seed integer)
language plpgsql stable security definer set search_path = public, extensions as $$
begin
  if not exists (
    select 1 from seasons s
     where s.id = p_season
       and (s.schedule_published or is_admin(p_token))
  ) then
    return;   -- draft, and the caller is not an admin
  end if;

  return query
    select g.id, g.legacy_id, g.season_id, g.game_date, g.game_time,
           g.home_team, g.away_team, g.venue,
           g.home_score, g.away_score, g.league, g.status,
           g.stage, g.bracket_id, b.name,
           g.round, g.round_label, g.slot, g.home_seed, g.away_seed
    from games g
    left join playoff_brackets b on b.id = g.bracket_id
    where g.season_id = p_season
    order by g.game_date, g.game_time;
end; $$;

-- The bracket view: every bracket in the season, with its seeds and its
-- games, both team names already resolved. One call feeds the whole tab.
drop function if exists list_playoffs(text, uuid);
create or replace function list_playoffs(p_season text, p_token uuid default null)
returns table (bracket_id uuid, bracket_name text, bracket_size integer,
               bracket_order integer, bracket_note text,
               seeds jsonb, games jsonb)
language plpgsql stable security definer set search_path = public, extensions as $$
begin
  if not exists (
    select 1 from seasons s
     where s.id = p_season
       and (s.schedule_published or is_admin(p_token))
  ) then
    return;
  end if;

  return query
    select b.id, b.name, b.size, b.sort_order, b.note,
      coalesce((
        select jsonb_agg(jsonb_build_object(
                 'seed', s.seed, 'team_id', s.team_id,
                 'name', t.name, 'league', t.league)
               order by s.seed)
        from playoff_seeds s
        join teams t on t.id = s.team_id
        where s.bracket_id = b.id
      ), '[]'::jsonb),
      coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', g.id, 'round', g.round, 'round_label', g.round_label,
                 'slot', g.slot, 'game_date', g.game_date, 'game_time', g.game_time,
                 'venue', g.venue, 'status', g.status,
                 'home_team', g.home_team, 'home_name', ht.name,
                 'home_seed', g.home_seed, 'home_score', g.home_score,
                 'away_team', g.away_team, 'away_name', at.name,
                 'away_seed', g.away_seed, 'away_score', g.away_score)
               order by g.round, g.slot, g.game_time)
        from games g
        join teams ht on ht.id = g.home_team
        join teams at on at.id = g.away_team
        where g.bracket_id = b.id and g.stage = 'playoff'
      ), '[]'::jsonb)
    from playoff_brackets b
    where b.season_id = p_season
    order by b.sort_order, b.name;
end; $$;

-- ---------------------------------------------------------------- grants
revoke all on function list_games(text, uuid)    from public, anon, authenticated;
revoke all on function list_playoffs(text, uuid) from public, anon, authenticated;
grant execute on function list_games(text, uuid)    to anon;
grant execute on function list_playoffs(text, uuid) to anon;

-- Both new tables have RLS on and no policy, like every other table here.
-- They are reached only through the security-definer functions above, so
-- there is deliberately no grant on the tables themselves.
