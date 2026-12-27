-- ============================================================================
-- "Clear the player base" now clears everything that came with those players
--
-- Run AFTER checkout_07_waiver_signatures.sql. Safe to run again.
--
-- WHAT WAS WRONG
-- admin_clear_players deleted the players and nothing else. Waivers,
-- registrations and attendance went with them on their foreign keys, but
-- registration_groups and waiver_signatures did not, because a group is not a
-- child of a player: players.group_id is ON DELETE SET NULL.
--
-- So wiping the season left the Groups tab full of groups with nobody in them,
-- and the unmatched waiver lists full of signatures pointing at deleted people.
--
-- It now clears the season's registration groups and waiver signatures too,
-- and reports what it removed rather than just a player count.
--
-- PAID GROUPS ARE STILL DELETED. That is correct for a season reset and
-- dangerous for a live season, so the count comes back in the result and the
-- admin names it in the confirmation before anything is touched. The record of
-- the money itself lives in Stripe either way, which is the copy that matters
-- if anyone ever asks.
-- ============================================================================

-- Return type changes, so the old one has to go first.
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
  -- NULL-safe: p_confirm <> 'CLEAR' is NULL when p_confirm is null, and a NULL
  -- condition skips the THEN branch, which would have let a null through.
  if p_confirm is distinct from 'CLEAR' then
    raise exception 'confirmation phrase did not match';
  end if;
  if p_season is null then raise exception 'season required'; end if;

  select count(*) into n_players from players where season_id = p_season;
  select count(*) into n_groups  from registration_groups where season_id = p_season;
  select count(*) into n_paid    from registration_groups
   where season_id = p_season and status = 'paid';
  select count(*) into n_sigs    from waiver_signatures where season_id = p_season;

  -- Signatures first: they reference players, and we want them gone rather
  -- than left behind pointing at nothing.
  delete from waiver_signatures where season_id = p_season;

  -- Players next. Waivers, registrations and attendance follow on cascade.
  delete from players where season_id = p_season;

  -- Groups last, now that nothing points at them.
  delete from registration_groups where season_id = p_season;

  return jsonb_build_object(
    'season',       p_season,
    'players',      n_players,
    'groups',       n_groups,
    'paid_groups',  n_paid,
    'signatures',   n_sigs
  );
end; $$;

revoke all on function admin_clear_players(uuid, text, text) from public, anon, authenticated;
grant execute on function admin_clear_players(uuid, text, text) to anon;

notify pgrst, 'reload schema';


-- ---------------------------------------------------------------------------
-- Orphans left behind by the old version. Run this once to tidy up what has
-- already happened; after this the function keeps it clean on its own.
--
-- Groups in the live softball season with no players left in them.
-- ---------------------------------------------------------------------------
-- select g.id, g.payer_name, g.size, g.status, g.total_cents/100.0 as total
-- from registration_groups g
-- join seasons s on s.id = g.season_id and s.is_current and s.sport = 'softball'
-- where not exists (select 1 from players p where p.group_id = g.id);

-- delete from registration_groups g
--  using seasons s
--  where s.id = g.season_id and s.is_current and s.sport = 'softball'
--    and not exists (select 1 from players p where p.group_id = g.id);
