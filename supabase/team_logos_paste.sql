-- Team logos: paste-safe version of team_logos.sql.
-- Same statements, short comments, no banner lines that break if a paste
-- loses its leading dashes. Run once in the Supabase SQL editor.

alter table teams add column if not exists logo_url text;

-- Adding a column to a RETURNS TABLE changes the return type, so drop first.
drop function if exists public_teams(text);

create or replace function public_teams(p_season text)
returns table (id text, name text, league text, has_login boolean, logo_url text)
language sql security definer set search_path = public, extensions as $$
  select t.id, t.name, t.league, (t.passcode_hash is not null), t.logo_url
  from teams t where t.season_id = p_season order by t.name;
$$;

drop function if exists admin_season_teams(uuid, text);

create or replace function admin_season_teams(p_token uuid, p_season text)
returns table (id text, name text, league text, has_login boolean,
               game_count bigint, player_count bigint, logo_url text)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select t.id, t.name, t.league, (t.passcode_hash is not null),
           (select count(*) from games g
             where g.home_team = t.id or g.away_team = t.id),
           (select count(*) from players p where p.team_id = t.id),
           t.logo_url
    from teams t
    where t.season_id = p_season
    order by t.league, t.name;
end; $$;

-- Passing null clears the logo, falling the team back to its data.js crest.
create or replace function admin_set_team_logo(
  p_token uuid, p_team_id text, p_url text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  update teams set logo_url = nullif(trim(coalesce(p_url,'')), '') where id = p_team_id;
  if not found then raise exception 'no team with id %', p_team_id; end if;
end; $$;

-- Rename without touching the id, so games and rosters are unaffected.
create or replace function admin_rename_team(
  p_token uuid, p_team_id text, p_name text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if length(trim(coalesce(p_name,''))) < 2 then raise exception 'team name required'; end if;
  update teams set name = trim(p_name) where id = p_team_id;
  if not found then raise exception 'no team with id %', p_team_id; end if;
end; $$;

revoke all on function public_teams(text) from public, anon;
revoke all on function admin_season_teams(uuid, text) from public, anon;
revoke all on function admin_set_team_logo(uuid, text, text) from public, anon;
revoke all on function admin_rename_team(uuid, text, text) from public, anon;

grant execute on function public_teams(text) to anon;
grant execute on function admin_season_teams(uuid, text) to anon;
grant execute on function admin_set_team_logo(uuid, text, text) to anon;
grant execute on function admin_rename_team(uuid, text, text) to anon;

notify pgrst, 'reload schema';
