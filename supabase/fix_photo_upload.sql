-- ============================================================================
-- Let the admin upload photos again, without reopening the whole hole
--
-- Run once in the Supabase SQL editor. Safe to run again.
--
-- WHAT WENT WRONG
-- SECURITY_P0.sql dropped the "anon upload photos" and "anon update photos"
-- policies on storage.objects. That was aimed at DS-03, which was a real
-- finding. But the admin page uploads straight to Storage from the browser
-- using the public anon key, so dropping those policies stopped every upload:
-- the Photos tab, champion check photos, and team logos.
--
-- WHAT THIS RESTORES, AND WHAT IT DOES NOT
-- INSERT comes back. UPDATE and DELETE do not.
--
-- That split matters. The dangerous half of DS-03 was UPDATE: anyone could
-- overwrite an existing object key that the site already linked to, so a photo
-- on your home page could be swapped for something else while the URL stayed
-- the same. Nobody can do that now, with or without the anon key.
--
-- What is still open: someone who reads the anon key out of the published
-- JavaScript can add new files to the photos bucket. They cannot replace or
-- delete anything, and they cannot make the site display what they upload,
-- because a photo only appears once an admin saves it through admin_save_photo,
-- which checks is_admin(). The realistic damage is junk files and storage cost.
--
-- The two limits below cut that down: images only, 10 MB each. They are
-- enforced by Storage itself, before any policy runs.
--
-- THE PROPER FIX, for later
-- Uploads should carry a credential that is not public. That means either a
-- Supabase Auth login for the admin (storage then requires an authenticated
-- JWT) or an Edge Function holding the service_role key that checks the admin
-- session token and uploads on the caller's behalf. Both are real work and
-- neither should land the day before a domain cutover.
-- ============================================================================

-- ------------------------------------------------- 1. bucket level limits
-- Enforced by Storage before RLS, so these apply to anyone, admin included.
update storage.buckets
   set file_size_limit   = 10485760,   -- 10 MB
       allowed_mime_types = array['image/jpeg','image/png','image/webp','image/gif']
 where id = 'photos';

-- ------------------------------------------------- 2. insert only
drop policy if exists "anon insert photos" on storage.objects;

create policy "anon insert photos"
  on storage.objects
  for insert
  to anon
  with check (bucket_id = 'photos');

-- Deliberately NOT recreated:
--   "anon update photos"  overwriting a key the site already links to
--   any anon delete policy
-- If an upload ever fails with a 409 or a policy error on an existing key,
-- that is this working as intended. Upload under a new name.

-- ------------------------------------------------- 3. confirm
-- Public read should still be there from storage_photos.sql. If the photos
-- bucket is missing from this list, run storage_photos.sql first.
select b.id            as bucket,
       b.public        as public_read,
       b.file_size_limit,
       b.allowed_mime_types
from storage.buckets b
where b.id = 'photos';

-- Every policy now on the photos bucket, and what it allows.
select policyname, cmd, roles
from pg_policies
where schemaname = 'storage' and tablename = 'objects'
order by cmd, policyname;
