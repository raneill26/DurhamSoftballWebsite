-- ============================================================================
-- Assign a whole registration group to one team in a single action
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Run AFTER checkout_08_clear.sql.
--
-- WHY
-- Groups sign up together precisely so they play together, and the admin had
-- no way to say that. Assigning a group of eight meant eight dropdowns, eight
-- round trips, and one mis-click away from splitting the group that paid to
-- stay together.
--
-- The team has to be in the same season as the group. That check is the whole
-- point: the Sign-ups dropdown was offering last season's team ids for weeks,
-- and the foreign key did not catch it because those rows are real, just in
-- another season.
-- ============================================================================

create or replace function admin_assign_group(
  p_token uuid, p_group uuid, p_team text)
returns integer
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_group_season text;
  v_team_season  text;
  v_n            integer;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;

  select season_id into v_group_season from registration_groups where id = p_group;
  if v_group_season is null then raise exception 'no such group'; end if;

  -- Null or empty means unassign the whole group, which is a legitimate undo.
  if p_team is null or length(trim(p_team)) = 0 then
    update players set team_id = null where group_id = p_group;
    get diagnostics v_n = row_count;
    return v_n;
  end if;

  select season_id into v_team_season from teams where id = p_team;
  if v_team_season is null then raise exception 'no such team'; end if;

  if v_team_season is distinct from v_group_season then
    raise exception 'that team is in season %, the group is in season %',
      v_team_season, v_group_season;
  end if;

  update players set team_id = p_team where group_id = p_group;
  get diagnostics v_n = row_count;
  return v_n;
end; $$;

-- ---------------------------------------------------------------------------
-- admin_groups now returns each member's team_id, so the group dropdown can
-- show what they are already on rather than always reading "Unassigned".
-- ---------------------------------------------------------------------------
create or replace function admin_groups(p_token uuid, p_season text)
returns table (id uuid, payer_name text, payer_email text, size integer,
               tier_label text, total_cents integer, status text,
               paid_at timestamptz, waivers_outstanding integer,
               members jsonb)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select g.id, g.payer_name, g.payer_email, g.size, g.tier_label, g.total_cents,
           g.status, g.paid_at,
           (select count(*)::integer from players p where p.group_id = g.id and p.waiver_pending),
           (select coalesce(jsonb_agg(jsonb_build_object(
                     'id', p.id, 'name', p.full_name, 'email', p.email,
                     'shirt', p.shirt_size, 'gender', p.gender,
                     'team_id', p.team_id,
                     'waiver_pending', p.waiver_pending,
                     'waiver_token', p.waiver_token) order by p.full_name), '[]'::jsonb)
              from players p where p.group_id = g.id)
    from registration_groups g
    where g.season_id = p_season
    order by g.created_at desc;
end; $$;

revoke all on function admin_assign_group(uuid, uuid, text) from public, anon, authenticated;
revoke all on function admin_groups(uuid, text) from public, anon, authenticated;

grant execute on function admin_assign_group(uuid, uuid, text) to anon;
grant execute on function admin_groups(uuid, text) to anon;

notify pgrst, 'reload schema';
