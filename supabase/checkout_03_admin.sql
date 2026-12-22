-- ============================================================================
-- Admin: edit pricing tiers, and resend a teammate's waiver link
--
-- Run AFTER checkout_02_register.sql. Safe to run again.
-- ============================================================================

create or replace function admin_tiers(p_token uuid, p_season text)
returns table (id uuid, min_players integer, max_players integer,
               price_cents integer, label text, in_use bigint)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select t.id, t.min_players, t.max_players, t.price_cents, t.label,
           -- Groups already priced on this tier. Editing it will not change
           -- what they were charged, and the admin should know that.
           (select count(*) from registration_groups g
             where g.season_id = t.season_id
               and g.size >= t.min_players
               and (t.max_players is null or g.size <= t.max_players))
    from pricing_tiers t
    where t.season_id = p_season
    order by t.min_players;
end; $$;

create or replace function admin_save_tier(
  p_token uuid, p_id uuid, p_season text, p_min integer, p_max integer,
  p_price_cents integer, p_label text)
returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if p_min is null or p_min < 1 then raise exception 'smallest group must be 1 or more'; end if;
  if p_max is not null and p_max < p_min then
    raise exception 'largest group cannot be smaller than smallest';
  end if;
  if p_price_cents is null or p_price_cents < 0 then raise exception 'price cannot be negative'; end if;
  if length(trim(coalesce(p_label,''))) < 2 then raise exception 'give the tier a name'; end if;
  if not exists (select 1 from seasons where id = p_season) then
    raise exception 'no season with id %', p_season;
  end if;

  -- Reject an overlap here rather than letting it become a price that depends
  -- on row order.
  if exists (
    select 1 from pricing_tiers t
     where t.season_id = p_season
       and (p_id is null or t.id <> p_id)
       and p_min <= coalesce(t.max_players, 2147483647)
       and coalesce(p_max, 2147483647) >= t.min_players
  ) then
    raise exception 'that range overlaps an existing tier';
  end if;

  if p_id is null then
    insert into pricing_tiers (season_id, min_players, max_players, price_cents, label)
    values (p_season, p_min, p_max, p_price_cents, trim(p_label))
    returning id into v_id;
  else
    update pricing_tiers
       set min_players = p_min, max_players = p_max,
           price_cents = p_price_cents, label = trim(p_label)
     where id = p_id and season_id = p_season
    returning id into v_id;
    if v_id is null then raise exception 'no such tier in this season'; end if;
  end if;

  return v_id;
end; $$;

create or replace function admin_delete_tier(p_token uuid, p_id uuid)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare v_season text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  select season_id into v_season from pricing_tiers where id = p_id;
  if v_season is null then return false; end if;
  delete from pricing_tiers where id = p_id;
  return true;
end; $$;

-- A teammate lost their link, or it went to a typo'd address. Issues a fresh
-- token, which invalidates the old one.
create or replace function admin_reissue_waiver(p_token uuid, p_player uuid)
returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare v_new uuid;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if exists (select 1 from waivers w where w.player_id = p_player) then
    raise exception 'that player has already signed';
  end if;
  v_new := gen_random_uuid();
  update players set waiver_pending = true, waiver_token = v_new where id = p_player;
  if not found then raise exception 'no such player'; end if;
  return v_new;
end; $$;

-- Mark a group paid by hand: a cash or check payment, or a comp.
create or replace function admin_mark_group_paid(p_token uuid, p_group uuid, p_note text)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  update registration_groups
     set status = 'paid', paid_at = now(),
         provider = 'manual', provider_ref = left(coalesce(p_note,'marked by admin'), 200)
   where id = p_group and status <> 'paid';
  if not found then return false; end if;

  update registrations r
     set status = 'paid', provider = 'manual'
   where r.player_id in (select p.id from players p where p.group_id = p_group);
  return true;
end; $$;

revoke all on function admin_tiers(uuid, text) from public, anon, authenticated;
revoke all on function admin_save_tier(uuid, uuid, text, integer, integer, integer, text)
  from public, anon, authenticated;
revoke all on function admin_delete_tier(uuid, uuid) from public, anon, authenticated;
revoke all on function admin_reissue_waiver(uuid, uuid) from public, anon, authenticated;
revoke all on function admin_mark_group_paid(uuid, uuid, text) from public, anon, authenticated;

grant execute on function admin_tiers(uuid, text) to anon;
grant execute on function admin_save_tier(uuid, uuid, text, integer, integer, integer, text) to anon;
grant execute on function admin_delete_tier(uuid, uuid) to anon;
grant execute on function admin_reissue_waiver(uuid, uuid) to anon;
grant execute on function admin_mark_group_paid(uuid, uuid, text) to anon;

notify pgrst, 'reload schema';
