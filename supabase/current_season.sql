-- ============================================================================
-- Live season, read from the database
--
-- CURRENT_SEASON in assets/js/config.js was the only thing telling the site
-- which season it was in, so making a season live in the admin had no effect
-- on the public site until someone edited that file and pushed. This exposes
-- the flag the Seasons tab already sets, so the admin becomes the source of
-- truth and config.js is only a fallback for when the database is unreachable.
--
-- Run this once in the Supabase SQL editor. Safe to run more than once.
-- ============================================================================

create or replace function current_season()
returns table (id text, label text, starts_on date)
language sql security definer set search_path = public, extensions as $$
  select s.id, s.label, s.starts_on
  from seasons s
  where s.is_current
  -- Nothing enforces one-live-season at the table level, so if two rows ever
  -- end up flagged the newest wins and the site stays deterministic rather
  -- than picking whichever row Postgres happened to return first.
  order by s.starts_on desc nulls last, s.id desc
  limit 1;
$$;

revoke all on function current_season() from public, anon;
grant execute on function current_season() to anon;

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------- check
-- Expect exactly one row: the season the admin has marked Live.
select * from current_season();

-- If this returns more than one row, two seasons are flagged live. The
-- function copes, but the Seasons tab will look wrong, so fix it with:
--   update seasons set is_current = false where id <> '<the one you want>';
select id, label, is_current from seasons where is_current;
