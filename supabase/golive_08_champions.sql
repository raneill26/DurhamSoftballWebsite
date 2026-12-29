-- ============================================================================
-- Champions: their own photo upload, and an order that puts newest on top
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Run AFTER golive_07_attendance_legacy_id.sql.
--
-- WHAT CHANGES
--
--   1. sort_order, where HIGHER floats to the TOP. Put the season number in
--      it and the list orders itself forever: season 17 above season 16,
--      with no renumbering when a new one is added. Ascending order would
--      mean editing every row each season, which is the kind of maintenance
--      nobody does twice.
--
--   2. list_champions returns it and sorts by it.
--
-- WHAT DOES NOT NEED CHANGING, AND WHY
-- champions.photo_url is already a plain URL on the champion's own row. It is
-- not a photos-table row and has never had a season tag, so a champion photo
-- already survives every rollover untouched. The only reason the Photos tab
-- was involved was that the admin form offered nowhere to upload, so the
-- photo had to be put somewhere else first and the URL copied across. That is
-- a page problem, fixed in admin.html, not a schema one.
-- ============================================================================

alter table champions add column if not exists sort_order integer;

-- Nulls sort last so anything added before this still appears, just beneath
-- the rows that have been given a number.
create index if not exists champions_sort_idx
  on champions (sort_order desc nulls last);


drop function if exists list_champions();
create or replace function list_champions()
returns table (id uuid, label text, league text, team_name text,
               photo_url text, caption text, sort_order integer)
language sql stable security definer set search_path = public, extensions as $$
  select c.id, c.label, c.league, c.team_name, c.photo_url, c.caption, c.sort_order
  from champions c
  -- Higher number first. Falls back to the label so two rows sharing a number,
  -- or two with none, still come out in a stable, sensible order.
  order by c.sort_order desc nulls last, c.label desc;
$$;


drop function if exists admin_save_champion(uuid, uuid, text, text, text, text, text);
create or replace function admin_save_champion(
  p_token uuid, p_id uuid, p_label text, p_league text,
  p_team text, p_photo text, p_caption text, p_sort integer default null)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if length(trim(coalesce(p_label,''))) < 2 then
    raise exception 'give the season a label, for example "Summer 2026"';
  end if;
  if p_league is not null and trim(p_league) <> '' and p_league not in ('A','B') then
    raise exception 'league must be A or B, or left blank';
  end if;

  if p_id is null then
    insert into champions (label, league, team_name, photo_url, caption, sort_order)
    values (trim(p_label), nullif(trim(coalesce(p_league,'')),''),
            nullif(trim(coalesce(p_team,'')),''),
            nullif(trim(coalesce(p_photo,'')),''),
            nullif(trim(coalesce(p_caption,'')),''), p_sort)
    returning id into v_id;
  else
    update champions
       set label      = trim(p_label),
           league     = nullif(trim(coalesce(p_league,'')),''),
           team_name  = nullif(trim(coalesce(p_team,'')),''),
           photo_url  = nullif(trim(coalesce(p_photo,'')),''),
           caption    = nullif(trim(coalesce(p_caption,'')),''),
           sort_order = p_sort
     where id = p_id
    returning id into v_id;
    if v_id is null then raise exception 'no such champion'; end if;
  end if;

  return v_id;
end; $$;


-- Just the order, for nudging a row up or down without reposting the rest.
create or replace function admin_set_champion_order(
  p_token uuid, p_id uuid, p_sort integer)
returns boolean language plpgsql security definer
set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  update champions set sort_order = p_sort where id = p_id;
  if not found then raise exception 'no such champion'; end if;
  return true;
end; $$;


revoke all on function list_champions() from public, anon, authenticated;
revoke all on function admin_save_champion(uuid, uuid, text, text, text, text, text, integer)
  from public, anon, authenticated;
revoke all on function admin_set_champion_order(uuid, uuid, integer)
  from public, anon, authenticated;

grant execute on function list_champions() to anon;
grant execute on function admin_save_champion(uuid, uuid, text, text, text, text, text, integer) to anon;
grant execute on function admin_set_champion_order(uuid, uuid, integer) to anon;

notify pgrst, 'reload schema';


-- ============================================================================
-- Checks. Run separately.
-- ============================================================================
-- 1. Order is highest first, unnumbered rows last:
--      select sort_order, label, team_name from list_champions();
--
-- 2. Give the existing rows their season numbers, for example:
--      update champions set sort_order = 16 where label = '2026 Summer';
--      update champions set sort_order = 15 where label = '2026 Spring';
--    Then re-run check 1. Season 16 should sit above season 15.
--
-- 3. Champion photos are independent of the photo library, so this returns
--    nothing even though the champions still show their photos:
--      select c.label, c.photo_url from champions c
--      where exists (select 1 from photos p where p.url = c.photo_url);
