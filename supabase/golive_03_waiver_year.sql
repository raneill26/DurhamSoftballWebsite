-- ============================================================================
-- A waiver intro that does not name a year
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Run AFTER golive_02_publish_schedule.sql.
--
-- THE PROBLEM
-- The active waiver, 2026-v2, opens with:
--
--   "Players that participate in any 2026 season of Durham Softball are
--    required to complete this waiver. Everyone must complete this waiver
--    for 2026, even if you played in 2025."
--
-- The live season is 2027 Spring. Every player signing today is agreeing to a
-- document that says it covers 2026. That is not a cosmetic staleness like a
-- page heading: it is the operative text of a liability release, and the year
-- is the first thing anyone disputing it would point at.
--
-- WHAT THIS DOES
-- Creates 2027-v1 with a year-neutral intro and makes it active. The six
-- clauses are copied byte for byte from the row that is live right now,
-- rather than retyped, so nothing in the substance can drift. Only the intro
-- paragraph changes.
--
-- WHAT IT DOES NOT DO
-- Nothing already signed is touched. Each waivers row stores the version it
-- was signed under and the hash of that exact text, so previous signatures
-- keep proving what they always proved. That is the whole reason the hash is
-- stored rather than recomputed.
--
-- A NOTE ON THE CHANGE ITSELF
-- This is a legal document and I am not a lawyer. The new wording keeps the
-- original meaning and only removes the hard-coded years. If the league has
-- ever had this text reviewed, the reviewer should see the new intro before
-- anyone signs it. Everything substantive is unchanged.
-- ============================================================================

-- Refuse to run if the expected source version is not there, rather than
-- quietly creating a waiver with no clauses in it.
do $$
begin
  if not exists (select 1 from waiver_versions where version = '2026-v2') then
    raise exception 'waiver 2026-v2 not found; check what is active before running this';
  end if;
end $$;

insert into waiver_versions (version, sport, intro, clauses, is_active)
select
  '2027-v1',
  w.sport,
  'Players that participate in any season of Durham Softball are required to complete this '
  || 'waiver. Everyone must complete it once per season, even if you played last season. To '
  || 'participate in any way with Durham Softball league, the undersigned must acknowledge '
  || 'and agree to these terms.',
  w.clauses,          -- copied, not retyped
  false               -- activated below, after it exists
from waiver_versions w
where w.version = '2026-v2'
on conflict (version) do update
  set intro = excluded.intro,
      clauses = excluded.clauses,
      sport = excluded.sport;

-- Swap which one is active. Two statements rather than one, because the
-- partial unique index allows only one active version per sport and would
-- reject an overlap mid-update.
update waiver_versions set is_active = false
 where sport = (select sport from waiver_versions where version = '2027-v1')
   and is_active;

update waiver_versions set is_active = true where version = '2027-v1';

notify pgrst, 'reload schema';


-- ============================================================================
-- Checks. Run separately.
-- ============================================================================
-- 1. One active version, and it is the new one:
--      select version, sport, is_active, cardinality(clauses) as clauses
--      from waiver_versions order by version;
--    Expect 2027-v1 active with the same clause count as 2026-v2.
--
-- 2. The clauses really are identical, only the intro moved:
--      select (a.clauses = b.clauses) as clauses_identical,
--             (a.intro = b.intro)     as intro_identical
--      from waiver_versions a, waiver_versions b
--      where a.version = '2026-v2' and b.version = '2027-v1';
--    Expect true, false.
--
-- 3. Signatures already on file are untouched and still verify:
--      select w.waiver_version, count(*),
--             bool_and(w.agreed_text_hash = waiver_hash(w.waiver_version)) as still_valid
--      from waivers w group by w.waiver_version;
--    Every row should read still_valid = true. A false means that version's
--    text was edited after signing, which breaks the evidence.
--
-- 4. The page renders the new text:
--      select * from public_waiver('softball');
