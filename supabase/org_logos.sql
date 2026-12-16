-- ============================================================================
-- One logo per partner, used everywhere
--
-- Run once in the Supabase SQL editor. Safe to run again.
--
-- WHY
-- A crest could live in three places and they disagreed:
--   1. the TEAMS array in assets/js/data.js  (hardcoded, needs a code push)
--   2. organizations.logo_url                (what the Partners page shows)
--   3. teams.logo_url                        (what Seasons -> Teams shows)
-- So the Partners page could show a charity's real logo while Seasons -> Teams
-- showed a grey letter tile for the same charity, and uploading in one place
-- did nothing to the other.
--
-- Worse, nothing actually tied a team to its partner. The link was guessed by
-- string-matching the id, which breaks the moment a season rollover renames
-- 'aps' to 'aps-2027-spring'. list_organizations had the same bug, so a rolled
-- over season showed every partner as "not playing".
--
-- WHAT THIS DOES
-- Adds teams.org_id, a real foreign key to the partner, and backfills it. The
-- logo then resolves in one fixed order, server side, so every page agrees:
--
--     teams.logo_url          a season-only override, rarely needed
--     organizations.logo_url  the partner's logo, what you upload
--     (null)                  the page falls back to its built-in crest
--
-- Requires: schema.sql, season_teams.sql, team_logos.sql, sport_separation.sql
-- and seed_orgs.sql to have been run already.
-- ============================================================================

-- ------------------------------------------------- 1. link teams to partners
alter table teams add column if not exists org_id text
  references organizations(id) on delete set null;

create index if not exists teams_org_id_idx on teams(org_id);

-- Backfill. A team id is either the partner id outright ('aps') or the partner
-- id with one or more season suffixes appended ('aps-2027-spring'). Match on
-- the LONGEST partner id that is a prefix, so a short id can never steal a
-- team that belongs to a longer one.
update teams t
   set org_id = o.id
  from organizations o
 where t.org_id is null
   and (t.id = o.id or t.id like o.id || '-%')
   and o.id = (
     select o2.id from organizations o2
      where t.id = o2.id or t.id like o2.id || '-%'
      order by length(o2.id) desc
      limit 1
   );

-- Teams left with a null org_id are the free-typed ones (wiffle colours), which
-- is correct: they have no charity behind them and keep their own logo.

-- ------------------------------------------------- 2. keep the link on writes

-- Adding a charity to a season.
create or replace function admin_add_season_team(
  p_token uuid, p_season text, p_org_id text, p_league text)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare v_name text; v_id text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_league not in ('A','B') then raise exception 'league must be A or B'; end if;
  if not exists (select 1 from seasons where id = p_season) then
    raise exception 'no season with id %', p_season;
  end if;

  select name into v_name from organizations where id = p_org_id;
  if v_name is null then raise exception 'no organization with id %', p_org_id; end if;

  v_id := p_org_id || '-' || p_season;

  insert into teams (id, name, league, season_id, org_id)
  values (v_id, v_name, p_league, p_season, p_org_id)
  on conflict (id) do update set name = excluded.name,
                                 league = excluded.league,
                                 org_id = excluded.org_id;

  return v_id;
end; $$;

-- Rolling a season over. The copied team keeps its partner, so the new season
-- inherits every logo instead of starting blank.
drop function if exists admin_new_season(uuid, text, text, date, boolean, boolean, text);
create or replace function admin_new_season(
  p_token uuid, p_id text, p_label text, p_starts date,
  p_copy_teams boolean default true, p_make_current boolean default true,
  p_sport text default 'softball')
returns text language plpgsql security definer set search_path = public, extensions as $$
declare v_prev text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_id is null or length(trim(p_id)) = 0 then raise exception 'season id required'; end if;
  if p_sport is null or p_sport not in ('softball','wiffle') then
    raise exception 'sport must be softball or wiffle';
  end if;

  select s.id into v_prev from seasons s
   where s.is_current and s.sport = p_sport limit 1;

  insert into seasons (id, label, starts_on, is_current, sport)
  values (trim(p_id), p_label, p_starts, false, p_sport)
  on conflict (id) do update set label = excluded.label,
                                 starts_on = excluded.starts_on,
                                 sport = excluded.sport;

  if p_copy_teams and v_prev is not null then
    insert into teams (id, name, league, season_id, org_id)
    select t.id || '-' || trim(p_id), t.name, t.league, trim(p_id), t.org_id
    from teams t where t.season_id = v_prev
    on conflict (id) do nothing;
  end if;

  if p_make_current then
    -- Never a bare UPDATE: Supabase's safe-update guard rejects one, and that
    -- is what made "Make live" fail silently.
    update seasons set is_current = false
     where is_current is true and sport = p_sport;
    update seasons set is_current = true where id = trim(p_id);
  end if;

  return trim(p_id);
end; $$;

-- Saving a partner from the Partners tab.
create or replace function admin_save_org(
  p_token uuid, p_id text, p_name text, p_short text, p_cause text, p_blurb text,
  p_logo text, p_website text, p_legacy text, p_status text,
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
  if p_league is not null and p_league not in ('A','B') then raise exception 'league must be A or B'; end if;

  insert into organizations (id, name, short_name, cause, blurb, logo_url, website, legacy_url, status)
  values (v_id, trim(p_name), nullif(trim(coalesce(p_short,'')),''), p_cause, p_blurb,
          nullif(trim(coalesce(p_logo,'')),''), nullif(trim(coalesce(p_website,'')),''),
          nullif(trim(coalesce(p_legacy,'')),''), p_status)
  on conflict (id) do update set
    name=excluded.name, short_name=excluded.short_name, cause=excluded.cause,
    blurb=excluded.blurb, logo_url=excluded.logo_url, website=excluded.website,
    legacy_url=excluded.legacy_url, status=excluded.status;

  v_season := coalesce(p_season, (select s.id from seasons s
                                   where s.is_current and s.sport = 'softball' limit 1));

  if v_season is not null then
    -- A rolled-over season holds this partner under a suffixed id, so find the
    -- existing row by org_id rather than assuming the id is the bare one.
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

-- Upload a partner's logo. This is the one write that changes a crest
-- everywhere: the Partners page, the charity page, the schedule, the
-- standings, and the team list under Seasons.
create or replace function admin_set_org_logo(
  p_token uuid, p_org_id text, p_url text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  update organizations set logo_url = nullif(trim(coalesce(p_url,'')), '')
   where id = p_org_id;
  if not found then raise exception 'no organization with id %', p_org_id; end if;
end; $$;

-- ------------------------------------------------- 3. reads resolve the logo

-- Public team list. logo_url is already resolved, so no page has to know the
-- precedence rules or carry a hardcoded path.
drop function if exists public_teams(text);
create or replace function public_teams(p_season text)
returns table (id text, name text, league text, has_login boolean,
               logo_url text, org_id text)
language sql security definer set search_path = public, extensions as $$
  select t.id, t.name, t.league, (t.passcode_hash is not null),
         coalesce(t.logo_url, o.logo_url),
         t.org_id
  from teams t
  left join organizations o on o.id = t.org_id
  where t.season_id = p_season
  order by t.name;
$$;

-- Admin team list. Returns the resolved logo AND both sources, so the Seasons
-- tab can say where a crest came from instead of just showing it.
drop function if exists admin_season_teams(uuid, text);
create or replace function admin_season_teams(p_token uuid, p_season text)
returns table (id text, name text, league text, has_login boolean,
               game_count bigint, player_count bigint, logo_url text,
               own_logo_url text, org_logo_url text, org_id text, org_name text)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select t.id, t.name, t.league, (t.passcode_hash is not null),
           (select count(*) from games g
             where g.home_team = t.id or g.away_team = t.id),
           (select count(*) from players p where p.team_id = t.id),
           coalesce(t.logo_url, o.logo_url),
           t.logo_url,
           o.logo_url,
           t.org_id,
           o.name
    from teams t
    left join organizations o on o.id = t.org_id
    where t.season_id = p_season
    order by t.league, t.name;
end; $$;

-- Partner list. The league lookup now goes through org_id, so a partner whose
-- team id gained a season suffix still reads as playing this season.
create or replace function list_organizations(p_season text default null)
returns table (id text, name text, short_name text, cause text, blurb text,
               logo_url text, website text, legacy_url text, status text, league text)
language sql security definer set search_path = public, extensions as $$
  select o.id, o.name, o.short_name, o.cause, o.blurb, o.logo_url, o.website,
         o.legacy_url, o.status,
         (select t.league from teams t
           where (t.org_id = o.id or t.id = o.id)
             and t.season_id = coalesce(p_season,
                 (select s.id from seasons s
                   where s.is_current and s.sport = 'softball' limit 1))
           limit 1)
  from organizations o
  order by o.sort_order, o.name;
$$;

-- Charities not yet in a season. Checks org_id as well, so a partner already
-- added under a suffixed id is not offered a second time.
create or replace function admin_available_orgs(p_token uuid, p_season text)
returns table (id text, name text, status text, suggested_id text)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select o.id, o.name, o.status, (o.id || '-' || p_season)
    from organizations o
    where not exists (
      select 1 from teams t
      where t.season_id = p_season
        and (t.org_id = o.id or t.id = o.id or t.id = o.id || '-' || p_season)
    )
    order by case o.status when 'active' then 0 when 'inactive' then 1 else 2 end,
             o.name;
end; $$;

-- ------------------------------------------------- 4. grants
revoke all on function admin_set_org_logo(uuid, text, text) from public, anon;
revoke all on function public_teams(text) from public, anon;
revoke all on function admin_season_teams(uuid, text) from public, anon;
revoke all on function list_organizations(text) from public, anon;
revoke all on function admin_available_orgs(uuid, text) from public, anon;
revoke all on function admin_add_season_team(uuid, text, text, text) from public, anon;
revoke all on function admin_save_org(uuid, text, text, text, text, text, text, text, text, text, text, text) from public, anon;
revoke all on function admin_new_season(uuid, text, text, date, boolean, boolean, text) from public, anon;

grant execute on function admin_set_org_logo(uuid, text, text) to anon;
grant execute on function public_teams(text) to anon;
grant execute on function admin_season_teams(uuid, text) to anon;
grant execute on function list_organizations(text) to anon;
grant execute on function admin_available_orgs(uuid, text) to anon;
grant execute on function admin_add_season_team(uuid, text, text, text) to anon;
grant execute on function admin_save_org(uuid, text, text, text, text, text, text, text, text, text, text, text) to anon;
grant execute on function admin_new_season(uuid, text, text, date, boolean, boolean, text) to anon;

notify pgrst, 'reload schema';
