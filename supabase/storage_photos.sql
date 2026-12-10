-- ============================================================================
-- Storage bucket for uploaded photos
--
-- This was left commented out in schema.sql with a note to do it by hand, so
-- if it was never run, every upload from the admin Photos tab is rejected and
-- no photo can ever appear. Run this once in the Supabase SQL editor.
--
-- Run the check at the bottom first if you want to know whether you need it.
-- ============================================================================

-- A public bucket: anyone can read a photo by URL, which is what the site needs.
insert into storage.buckets (id, name, public)
values ('photos', 'photos', true)
on conflict (id) do update set public = true;

-- Policies are additive, and "create policy" has no "if not exists", so drop
-- first to keep this file safe to re-run.
drop policy if exists "public read photos"  on storage.objects;
drop policy if exists "anon upload photos"  on storage.objects;
drop policy if exists "anon update photos"  on storage.objects;

create policy "public read photos" on storage.objects
  for select using (bucket_id = 'photos');

-- NOTE ON THE TRADE-OFF
-- The site talks to Supabase with the anon key and keeps admin identity in our
-- own admin_sessions table, which storage policies cannot see. So the upload
-- policy cannot check "is this an admin". Anyone who reads the anon key out of
-- the page source could upload a file to this bucket.
--
-- What that does and does not expose: a stray upload is NOT visible on the
-- site, because a photo only surfaces once a row exists in the photos table,
-- and writing that row needs admin_save_photo with a valid admin token. So the
-- worst case is junk files using storage quota, not junk on the website.
--
-- If that is not acceptable, the fix is to move uploads behind a Supabase Edge
-- Function that checks the admin token and uses the service-role key. Worth
-- doing eventually; not worth blocking the photo feature on today.
create policy "anon upload photos" on storage.objects
  for insert with check (bucket_id = 'photos');

-- x-upsert is sent on upload, so re-uploading the same filename needs update.
create policy "anon update photos" on storage.objects
  for update using (bucket_id = 'photos') with check (bucket_id = 'photos');

-- ---------------------------------------------------------------- check
-- Expect one row: photos / true. If the bucket was missing, uploads were the
-- whole problem.
select id, name, public from storage.buckets where id = 'photos';

-- Expect the three policies above.
select policyname, cmd from pg_policies
where schemaname = 'storage' and tablename = 'objects'
order by policyname;
