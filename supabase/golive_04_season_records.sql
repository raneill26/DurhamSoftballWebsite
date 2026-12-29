-- ============================================================================
-- Keep the player base as a record, and make Clear hard to do by accident
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Run AFTER golive_03_waiver_year.sql.
--
-- FIRST, THE THING THAT ALREADY WORKS
-- Players are already tied to a season. Every insert sets season_id, both
-- admin reads filter on it, and rolling a season over copies teams but never
-- players. So making a new season live already gives an empty player base
-- while last season's players stay exactly where they are.
--
-- Nothing here changes that. It was never the problem.
--
-- WHAT THIS CHANGES
-- "Clear the player base" existed because the season scoping was not obvious,
-- so wiping looked like the way to start fresh. It is not: it deletes the
-- players, their waivers, their registrations, their groups and their
-- attendance, permanently, for a season you may want to look at in two years.
--
--   1. admin_season_records() gives the admin a read-only history, so the
--      records being kept are visible rather than theoretical.
--
--   2. admin_clear_players now wants the SEASON ID typed, not the word CLEAR.
--      Typing CLEAR is muscle memory. Typing 2027-spring is a decision, and
--      it cannot be made about the wrong season by accident.
-- ============================================================================


-- ------------------------------------------------- 1. the history, read only
create or replace function admin_season_records(p_token uuid)
returns table (season_id text, label text, is_current boolean,
               starts_on date, players bigint, waivers bigint,
               groups bigint, paid_groups bigint, revenue_cents bigint)
language plpgsql stable security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select s.id, s.label, s.is_current, s.starts_on,
           (select count(*) from players p where p.season_id = s.id),
           (select count(*) from waivers w where w.season_id = s.id),
           (select count(*) from registration_groups g where g.season_id = s.id),
           (select count(*) from registration_groups g
             where g.season_id = s.id and g.status = 'paid'),
           (select coalesce(sum(g.total_cents),0) from registration_groups g
             where g.season_id = s.id and g.status = 'paid')
    from seasons s
    where s.sport = 'softball'
    order by s.starts_on desc nulls last, s.id desc;
end; $$;


-- ------------------------------------- 2. clearing now names what it destroys
-- Same work as before, but the confirmation is the season id. The old phrase
-- was the same on every season, so the muscle memory that typed it for a test
-- season would type it just as readily for a live one.
drop function if exists admin_clear_players(uuid, text, text);

create or replace function admin_clear_players(p_token uuid, p_season text, p_confirm text)
returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare
  n_players integer;
  n_groups  integer;
  n_paid    integer;
  n_sigs    integer;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_season is null then raise exception 'season required'; end if;

  -- NULL-safe, and it must match the season being cleared exactly.
  if p_confirm is distinct from p_season then
    raise exception 'type the season id (%) to confirm', p_season;
  end if;

  select count(*) into n_players from players where season_id = p_season;
  select count(*) into n_groups  from registration_groups where season_id = p_season;
  select count(*) into n_paid    from registration_groups
   where season_id = p_season and status = 'paid';
  select count(*) into n_sigs    from waiver_signatures where season_id = p_season;

  delete from waiver_signatures where season_id = p_season;
  delete from players where season_id = p_season;      -- cascades waivers etc
  delete from registration_groups where season_id = p_season;

  return jsonb_build_object(
    'season',      p_season,
    'players',     n_players,
    'groups',      n_groups,
    'paid_groups', n_paid,
    'signatures',  n_sigs
  );
end; $$;


revoke all on function admin_season_records(uuid) from public, anon, authenticated;
revoke all on function admin_clear_players(uuid, text, text) from public, anon, authenticated;

grant execute on function admin_season_records(uuid) to anon;
grant execute on function admin_clear_players(uuid, text, text) to anon;

notify pgrst, 'reload schema';


-- ============================================================================
-- Checks. Run separately.
-- ============================================================================
-- 1. The records that are being kept:
--      select * from admin_season_records('<your admin token>');
--
-- 2. Prove a new season starts empty without deleting anything. Create a
--    season on the Seasons tab, make it live, then:
--      select season_id, count(*) from players group by season_id;
--    The new season is absent, every old one still has its players.
--
-- 3. The confirmation really is the season id:
--      select admin_clear_players('<token>', '2027-spring', 'CLEAR');
--    Expect: "type the season id (2027-spring) to confirm".
