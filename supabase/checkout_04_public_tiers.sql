-- ============================================================================
-- Public pricing table
--
-- Run AFTER checkout_01_schema.sql. Safe to run again.
--
-- The register page shows every tier and highlights the one the group is
-- currently in, so nobody has to guess what adding one more player does to
-- the price. That needs the whole list, not just the matching row, which is
-- all group_quote returns.
--
-- Safe to expose: these are the prices the league publishes anyway. It is
-- price_for_size that stays internal, because the browser is never the thing
-- that decides what a group is charged.
-- ============================================================================

create or replace function public_tiers(p_sport text default 'softball')
returns table (min_players integer, max_players integer,
               price_cents integer, label text)
language sql stable security definer set search_path = public, extensions as $$
  select t.min_players, t.max_players, t.price_cents, t.label
  from pricing_tiers t
  join seasons s on s.id = t.season_id
  where s.is_current and s.sport = coalesce(p_sport, 'softball')
  order by t.min_players;
$$;

revoke all on function public_tiers(text) from public, anon, authenticated;
grant execute on function public_tiers(text) to anon;

notify pgrst, 'reload schema';
