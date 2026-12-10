-- ============================================================================
-- Fix: seasons could not be made live, and photos never surfaced
-- Run this once in the Supabase SQL editor. Safe to run more than once.
--
-- BUG 1  "UPDATE must have a WHERE clause" when creating a live season, and
--        the Make Live button doing nothing.
--        Supabase turns on the safe-update guard for the API roles, which
--        rejects any UPDATE with no WHERE clause. SECURITY DEFINER changes the
--        privileges a function runs with, not the role it runs as, so the guard
--        still applies inside our functions. Two of them cleared the old
--        current-season flag with a bare "update seasons set is_current=false".
--        That is legal SQL, which is why it works in the SQL editor and fails
--        through the REST API. Both now carry a WHERE clause.
--
-- BUG 2  Photos not appearing after setting a placement in the admin.
--        Neither list function returned the placement column, so the admin's
--        placement dropdown always redisplayed as "gallery" no matter what a
--        photo was actually set to, and saving the row wrote that stale value
--        back. A photo moved to "home" reverted to "gallery" on the next save.
--        Both list functions now return placement, and saving a photo writes
--        the placement in the same call instead of a second one that could
--        half-apply.
-- ============================================================================

-- ---------------------------------------------------------------- bug 1
create or replace function admin_new_season(
  p_token uuid, p_id text, p_label text, p_starts date,
  p_copy_teams boolean default true, p_make_current boolean default true)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare v_prev text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_id is null or length(trim(p_id)) = 0 then raise exception 'season id required'; end if;

  select id into v_prev from seasons where is_current limit 1;

  insert into seasons (id, label, starts_on, is_current)
  values (trim(p_id), p_label, p_starts, false)
  on conflict (id) do update set label = excluded.label, starts_on = excluded.starts_on;

  if p_copy_teams and v_prev is not null then
    insert into teams (id, name, league, season_id)
    select t.id || '-' || trim(p_id), t.name, t.league, trim(p_id)
    from teams t where t.season_id = v_prev
    on conflict (id) do nothing;
  end if;

  if p_make_current then
    -- The WHERE clause is required by the safe-update guard, and it also means
    -- we only touch the row that is actually flagged.
    update seasons set is_current = false where is_current is true;
    update seasons set is_current = true  where id = trim(p_id);
  end if;

  return trim(p_id);
end; $$;

create or replace function admin_set_current_season(p_token uuid, p_id text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if not exists (select 1 from seasons where id = p_id) then
    raise exception 'no season with id %', p_id;
  end if;
  update seasons set is_current = false where is_current is true;
  update seasons set is_current = true  where id = p_id;
end; $$;

-- ---------------------------------------------------------------- bug 2
-- Adding a column to a RETURNS TABLE changes the return type, which
-- "create or replace" cannot do, so these have to be dropped first.
drop function if exists list_photos(text);
create or replace function list_photos(p_season text default null)
returns table (id uuid, url text, caption text, season_id text,
               sort_order integer, is_wide boolean, placement text)
language sql security definer set search_path = public, extensions as $$
  select p.id, p.url, p.caption, p.season_id, p.sort_order, p.is_wide,
         coalesce(p.placement, 'gallery')
  from photos p
  where p_season is null or p.season_id = p_season
  order by p.sort_order, p.created_at desc;
$$;

drop function if exists list_photos_by_placement(text);
create or replace function list_photos_by_placement(p_placement text)
returns table (id uuid, url text, caption text, season_id text,
               sort_order integer, is_wide boolean, placement text)
language sql security definer set search_path = public, extensions as $$
  select p.id, p.url, p.caption, p.season_id, p.sort_order, p.is_wide,
         coalesce(p.placement, 'gallery')
  from photos p
  where coalesce(p.placement, 'gallery') = p_placement
  order by p.sort_order, p.created_at desc;
$$;

-- Save the placement in the same call as the rest of the row. Passing null
-- leaves the existing placement alone, so an older client cannot wipe it.
drop function if exists admin_save_photo(uuid, uuid, text, text, text, integer, boolean);
create or replace function admin_save_photo(
  p_token uuid, p_id uuid, p_url text, p_caption text, p_season text,
  p_sort integer default 0, p_wide boolean default false,
  p_placement text default null)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;

  if p_placement is not null
     and p_placement not in ('gallery','home','hero','champions') then
    raise exception 'unknown placement: %', p_placement;
  end if;

  if p_id is null then
    insert into photos (url, caption, season_id, sort_order, is_wide, placement)
    values (p_url, p_caption, p_season, p_sort, p_wide,
            coalesce(p_placement, 'gallery'))
    returning id into v_id;
  else
    update photos
       set url        = p_url,
           caption    = p_caption,
           season_id  = p_season,
           sort_order = p_sort,
           is_wide    = p_wide,
           placement  = coalesce(p_placement, placement, 'gallery')
     where id = p_id
    returning id into v_id;
  end if;

  if v_id is null then raise exception 'no photo with id %', p_id; end if;
  return v_id;
end; $$;

-- ---------------------------------------------------------------- grants
-- Postgres grants EXECUTE to PUBLIC by default, so revoke before granting.
revoke all on function list_photos(text) from public, anon;
revoke all on function list_photos_by_placement(text) from public, anon;
revoke all on function admin_save_photo(uuid, uuid, text, text, text, integer, boolean, text) from public, anon;
revoke all on function admin_new_season(uuid, text, text, date, boolean, boolean) from public, anon;
revoke all on function admin_set_current_season(uuid, text) from public, anon;

grant execute on function list_photos(text) to anon;
grant execute on function list_photos_by_placement(text) to anon;
grant execute on function admin_save_photo(uuid, uuid, text, text, text, integer, boolean, text) to anon;
grant execute on function admin_new_season(uuid, text, text, date, boolean, boolean) to anon;
grant execute on function admin_set_current_season(uuid, text) to anon;

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------- check
select 'seasons' as what, id, label, is_current from seasons order by is_current desc, id;
select 'photos' as what, coalesce(placement,'gallery') as placement, count(*)
from photos group by 1, 2 order by 3 desc;
