-- ============================================================================
-- Partners get three separate pieces of text, and the old site is cut loose
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Run AFTER golive_08_champions.sql.
--
-- WHY
-- There were two fields doing three jobs. `cause` is the one-liner under a
-- name, `blurb` was being used both as the homepage summary AND as the entire
-- charity page, which is why a partner page reads as two short sentences
-- where the old site had several paragraphs.
--
--   cause    one line, under the name:  "School supplies for classrooms"
--   blurb    homepage and card summary, a sentence or two
--   profile  NEW. the full write-up on the partner's own page, as long as
--            the charity wants, blank lines separating paragraphs
--
-- legacy_url also stops being published. It points at the old WordPress site,
-- which this site is replacing, so a visitor following it lands on the thing
-- we are turning off. The column stays, because it is a record of where the
-- content came from, but nothing reads it any more.
-- ============================================================================

alter table organizations add column if not exists profile text;

-- Seed profile from blurb for anyone who has one, so no partner page is
-- suddenly emptier than it was. Only where profile is not already set, so
-- re-running never overwrites real writing.
update organizations
   set profile = blurb
 where profile is null and blurb is not null and length(trim(blurb)) > 0;


-- ---------------------------------------------------------------- reads
-- profile is returned, legacy_url is not. Dropping it from the shape is the
-- point: a field nothing can read is a link nobody can accidentally ship.
--
-- DROP first, because the returned columns change and CREATE OR REPLACE
-- cannot alter a function's return type. Nothing depends on this function in
-- the database, only the site, which is deployed separately.
drop function if exists list_organizations(text);

create or replace function list_organizations(p_season text default null)
returns table (id text, name text, short_name text, cause text, blurb text,
               profile text, logo_url text, website text, status text, league text)
language sql stable security definer set search_path = public, extensions as $$
  select o.id, o.name, o.short_name, o.cause, o.blurb, o.profile,
         o.logo_url, o.website, o.status,
         (select t.league from teams t
           where (t.org_id = o.id or t.id = o.id)
             and t.season_id = coalesce(p_season,
                 (select s.id from seasons s
                   where s.is_current and s.sport = 'softball' limit 1))
           limit 1)
  from organizations o
  order by o.sort_order, o.name;
$$;


-- ---------------------------------------------------------------- writes
drop function if exists admin_save_org(uuid, text, text, text, text, text, text, text, text, text, text, text);

create or replace function admin_save_org(
  p_token uuid, p_id text, p_name text, p_short text, p_cause text, p_blurb text,
  p_profile text, p_logo text, p_website text, p_status text,
  p_season text default null, p_league text default null)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare v_season text; v_id text; v_team text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;

  v_id := lower(regexp_replace(trim(p_id), '[^a-zA-Z0-9]+', '', 'g'));
  if length(v_id) < 2 then raise exception 'id must be at least 2 letters or digits'; end if;
  if length(trim(coalesce(p_name,''))) < 2 then raise exception 'name required'; end if;
  if p_status not in ('active','inactive','former') then raise exception 'bad status'; end if;
  if p_status = 'active' and p_league is null then
    raise exception 'an active partner needs a league';
  end if;
  if p_league is not null and p_league not in ('A','B') then
    raise exception 'league must be A or B';
  end if;

  insert into organizations (id, name, short_name, cause, blurb, profile,
                             logo_url, website, status)
  values (v_id, trim(p_name), nullif(trim(coalesce(p_short,'')),''),
          nullif(trim(coalesce(p_cause,'')),''),
          nullif(trim(coalesce(p_blurb,'')),''),
          nullif(trim(coalesce(p_profile,'')),''),
          nullif(trim(coalesce(p_logo,'')),''),
          nullif(trim(coalesce(p_website,'')),''),
          p_status)
  on conflict (id) do update set
    name=excluded.name, short_name=excluded.short_name, cause=excluded.cause,
    blurb=excluded.blurb, profile=excluded.profile, logo_url=excluded.logo_url,
    website=excluded.website, status=excluded.status;

  v_season := coalesce(p_season, (select s.id from seasons s
                                   where s.is_current and s.sport = 'softball' limit 1));

  if v_season is not null then
    select t.id into v_team from teams t
     where t.season_id = v_season and (t.org_id = v_id or t.id = v_id) limit 1;

    if p_league is null then
      if v_team is not null then delete from teams where id = v_team; end if;
    elsif v_team is not null then
      update teams set name = trim(p_name), league = p_league, org_id = v_id
       where id = v_team;
    else
      insert into teams (id, name, league, season_id, org_id)
      values (v_id, trim(p_name), p_league, v_season, v_id)
      on conflict (id) do update set name=excluded.name, league=excluded.league,
                                     season_id=excluded.season_id, org_id=excluded.org_id;
    end if;
  end if;

  return v_id;
end; $$;


revoke all on function list_organizations(text) from public, anon, authenticated;
revoke all on function admin_save_org(uuid, text, text, text, text, text, text, text, text, text, text, text)
  from public, anon, authenticated;

grant execute on function list_organizations(text) to anon;
grant execute on function admin_save_org(uuid, text, text, text, text, text, text, text, text, text, text, text) to anon;

notify pgrst, 'reload schema';


-- ============================================================================
-- Checks. Run separately.
-- ============================================================================
-- 1. The three fields, and how much is in each:
--      select id, name,
--             length(cause)   as cause_len,
--             length(blurb)   as blurb_len,
--             length(profile) as profile_len
--      from organizations order by sort_order, name;
--
-- 2. legacy_url is no longer published. This returns no column called
--    legacy_url, which is the point:
--      select * from list_organizations() limit 1;
--
-- 3. The column itself is still there if you ever want to see where a
--    write-up came from:
--      select id, legacy_url from organizations where legacy_url is not null;
