-- ============================================================================
-- Group registration, teammate waivers, and the two functions the Edge
-- Functions call.
--
-- Run AFTER checkout_01_schema.sql. Safe to run again.
-- ============================================================================

-- ------------------------------------------------------- 1. register a group
-- One person enters themselves and their teammates. They sign only their own
-- waiver. Every teammate becomes a real player row with a pending waiver and
-- a token to sign it with.
--
-- p_payer   jsonb {full_name, email, phone, gender, shirt_size, team_id, backup_team_id}
-- p_members jsonb [{full_name, email, gender, shirt_size}, ...]  (may be empty)
create or replace function register_group(
  p_sport           text,
  p_payer           jsonb,
  p_members         jsonb,
  p_signed_name     text,
  p_consents        integer,
  p_signature_image text)
returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_season   text;
  v_version  text;
  v_hash     text;
  v_required integer;
  v_size     integer;
  v_price    integer;
  v_label    text;
  v_group    uuid;
  v_player   uuid;
  v_email    text;
  v_ua       text;
  v_ip       inet;
  v_ip_raw   text;
  m          jsonb;
  v_emails   text[] := '{}';
begin
  -- Season and registration window, decided here, never by the caller.
  select s.id into v_season from seasons s
   where s.is_current and s.sport = coalesce(p_sport,'softball') limit 1;
  if v_season is null then raise exception 'no season is open'; end if;

  if coalesce((select value from site_settings where key = 'registration_open'), 'false') <> 'true' then
    raise exception 'registration is closed';
  end if;

  -- Waiver, and how many boxes it requires. Same source the page renders from.
  select w.version into v_version from waiver_versions w
   where w.is_active and w.sport = coalesce(p_sport,'softball') limit 1;
  if v_version is null then raise exception 'no active waiver'; end if;
  select cardinality(w.clauses) into v_required from waiver_versions w where w.version = v_version;
  if coalesce(p_consents, 0) < v_required then
    raise exception 'all % acknowledgements are required', v_required;
  end if;
  v_hash := waiver_hash(v_version);

  -- ---- validate the payer
  v_email := lower(trim(coalesce(p_payer ->> 'email', '')));
  if length(trim(coalesce(p_payer ->> 'full_name',''))) < 2 then
    raise exception 'enter your full name';
  end if;
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'enter a valid email address';
  end if;
  if lower(regexp_replace(trim(coalesce(p_signed_name,'')), '\s+', ' ', 'g'))
     is distinct from
     lower(regexp_replace(trim(p_payer ->> 'full_name'), '\s+', ' ', 'g')) then
    raise exception 'the name under your signature must match your full name';
  end if;
  if p_signature_image is not null
     and p_signature_image !~ '^data:image/(png|jpeg);base64,[A-Za-z0-9+/=]+$' then
    raise exception 'signature image is not a valid PNG or JPEG data URL';
  end if;
  if length(coalesce(p_signature_image,'')) > 250000 then
    raise exception 'signature image is too large';
  end if;

  -- ---- validate the members, before writing anything
  if p_members is not null and jsonb_typeof(p_members) <> 'array' then
    raise exception 'teammates must be a list';
  end if;
  v_size := 1 + coalesce(jsonb_array_length(p_members), 0);
  if v_size > 40 then raise exception 'a group cannot be larger than 40'; end if;

  v_emails := array[v_email];
  if p_members is not null then
    for m in select * from jsonb_array_elements(p_members) loop
      if length(trim(coalesce(m ->> 'full_name',''))) < 2 then
        raise exception 'every teammate needs a full name';
      end if;
      if lower(trim(coalesce(m ->> 'email',''))) !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
        raise exception 'teammate % needs a valid email address', m ->> 'full_name';
      end if;
      -- A duplicate inside the group would otherwise fail halfway through the
      -- insert loop, leaving a half-built group behind.
      if lower(trim(m ->> 'email')) = any(v_emails) then
        raise exception 'the email % appears twice in this group', m ->> 'email';
      end if;
      v_emails := v_emails || lower(trim(m ->> 'email'));
    end loop;
  end if;

  -- Anyone already registered this season, payer or teammate.
  if exists (select 1 from players p
              where p.season_id = v_season and lower(p.email) = any(v_emails)) then
    raise exception 'someone in this group is already registered for this season';
  end if;

  -- ---- price, from the tiers, never from the caller
  select pf.price_cents, pf.label into v_price, v_label
    from price_for_size(v_season, v_size) pf;
  if v_price is null then
    raise exception 'no price is set for a group of %', v_size;
  end if;

  -- ---- request metadata, from PostgREST not from the body
  begin
    v_ua := left(coalesce(current_setting('request.headers', true)::json ->> 'user-agent', ''), 400);
    v_ip_raw := trim(split_part(
      coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1));
  exception when others then
    v_ua := null; v_ip_raw := null;
  end;
  begin
    v_ip := nullif(v_ip_raw, '')::inet;
  exception when others then
    v_ip := null;
  end;

  -- ---- write
  insert into registration_groups (season_id, payer_name, payer_email, size,
                                   price_cents, total_cents, tier_label)
  values (v_season, trim(p_payer ->> 'full_name'), v_email, v_size,
          v_price, v_price * v_size, v_label)
  returning id into v_group;

  -- the payer
  insert into players (full_name, email, phone, preferred_team_id, backup_team_id,
                       shirt_size, gender, season_id, group_id, waiver_pending)
  values (trim(p_payer ->> 'full_name'), v_email,
          nullif(trim(coalesce(p_payer ->> 'phone','')),''),
          nullif(p_payer ->> 'team_id',''), nullif(p_payer ->> 'backup_team_id',''),
          nullif(p_payer ->> 'shirt_size',''), nullif(p_payer ->> 'gender',''),
          v_season, v_group, false)
  returning id into v_player;

  insert into waivers (player_id, season_id, waiver_version, signed_name, agreed_text_hash,
                       user_agent, signature_image, ip_address, consent_count, server_hashed)
  values (v_player, v_season, v_version, trim(p_signed_name), v_hash,
          nullif(v_ua,''), nullif(p_signature_image,''), v_ip, p_consents, true);

  insert into registrations (player_id, season_id, status, amount_cents, provider)
  values (v_player, v_season, 'pending', v_price, 'stripe')
  on conflict (player_id, season_id) do nothing;

  -- the teammates: real players, no waiver yet, each with their own token
  if p_members is not null then
    for m in select * from jsonb_array_elements(p_members) loop
      insert into players (full_name, email, shirt_size, gender, season_id,
                           group_id, waiver_pending, waiver_token,
                           preferred_team_id, backup_team_id)
      values (trim(m ->> 'full_name'), lower(trim(m ->> 'email')),
              nullif(m ->> 'shirt_size',''), nullif(m ->> 'gender',''),
              v_season, v_group, true, gen_random_uuid(),
              nullif(p_payer ->> 'team_id',''), nullif(p_payer ->> 'backup_team_id',''))
      returning id into v_player;

      insert into registrations (player_id, season_id, status, amount_cents, provider)
      values (v_player, v_season, 'pending', v_price, 'stripe')
      on conflict (player_id, season_id) do nothing;
    end loop;
  end if;

  return v_group;
end; $$;

-- ------------------------------------------------- 2. what a group looks like
-- Public, by group id. Shown on the confirmation page. Deliberately returns
-- no email addresses and no tokens: the id travels in a URL.
create or replace function group_summary(p_group uuid)
returns table (size integer, price_cents integer, total_cents integer,
               tier_label text, status text, payer_name text,
               waivers_outstanding integer)
language sql stable security definer set search_path = public, extensions as $$
  select g.size, g.price_cents, g.total_cents, g.tier_label, g.status, g.payer_name,
         (select count(*)::integer from players p
           where p.group_id = g.id and p.waiver_pending)
  from registration_groups g
  where g.id = p_group;
$$;

-- --------------------------------------------- 3. a teammate signs for itself
-- The token identifies one player. It is the only thing the signer has, and
-- it is single use: signing clears it.
create or replace function waiver_invite(p_token uuid)
returns table (full_name text, season_label text, already_signed boolean)
language sql stable security definer set search_path = public, extensions as $$
  select p.full_name, s.label, not p.waiver_pending
  from players p join seasons s on s.id = p.season_id
  where p.waiver_token = p_token;
$$;

create or replace function sign_waiver(
  p_token uuid, p_signed_name text, p_consents integer, p_signature_image text)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_player uuid; v_season text; v_name text; v_sport text;
  v_version text; v_required integer; v_hash text;
  v_ua text; v_ip inet; v_ip_raw text;
begin
  if p_token is null then raise exception 'this link is not valid'; end if;

  select p.id, p.season_id, p.full_name, s.sport
    into v_player, v_season, v_name, v_sport
  from players p join seasons s on s.id = p.season_id
  where p.waiver_token = p_token and p.waiver_pending;

  if v_player is null then
    raise exception 'this link is not valid, or the waiver is already signed';
  end if;

  select w.version into v_version from waiver_versions w
   where w.is_active and w.sport = v_sport limit 1;
  if v_version is null then raise exception 'no active waiver'; end if;
  select cardinality(w.clauses) into v_required from waiver_versions w where w.version = v_version;
  if coalesce(p_consents,0) < v_required then
    raise exception 'all % acknowledgements are required', v_required;
  end if;

  -- Same name check the payer gets. The signature has to be this person's.
  if lower(regexp_replace(trim(coalesce(p_signed_name,'')), '\s+', ' ', 'g'))
     is distinct from
     lower(regexp_replace(v_name, '\s+', ' ', 'g')) then
    raise exception 'the name under your signature must match %', v_name;
  end if;
  if p_signature_image is not null
     and p_signature_image !~ '^data:image/(png|jpeg);base64,[A-Za-z0-9+/=]+$' then
    raise exception 'signature image is not a valid PNG or JPEG data URL';
  end if;
  if length(coalesce(p_signature_image,'')) > 250000 then
    raise exception 'signature image is too large';
  end if;

  v_hash := waiver_hash(v_version);
  begin
    v_ua := left(coalesce(current_setting('request.headers', true)::json ->> 'user-agent', ''), 400);
    v_ip_raw := trim(split_part(
      coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1));
  exception when others then v_ua := null; v_ip_raw := null; end;
  begin v_ip := nullif(v_ip_raw,'')::inet; exception when others then v_ip := null; end;

  insert into waivers (player_id, season_id, waiver_version, signed_name, agreed_text_hash,
                       user_agent, signature_image, ip_address, consent_count, server_hashed)
  values (v_player, v_season, v_version, trim(p_signed_name), v_hash,
          nullif(v_ua,''), nullif(p_signature_image,''), v_ip, p_consents, true)
  on conflict (player_id, season_id) do nothing;

  -- Burn the token. One signature, one link.
  update players set waiver_pending = false, waiver_token = null where id = v_player;
  return true;
end; $$;

-- ------------------------------------- 4. the two the Edge Functions call
-- NOT granted to anon. The Edge Functions use the service_role key, which
-- bypasses these grants. A browser must never reach either one.

-- Recompute the authoritative total and hand back what Stripe needs. Called
-- by create-checkout. Re-prices from the tiers, so a tier edited between the
-- form and the checkout is honoured and the stored figure is corrected.
create or replace function group_for_checkout(p_group uuid)
returns table (group_id uuid, season_id text, size integer,
               price_cents integer, total_cents integer, tier_label text,
               payer_name text, payer_email text, status text)
language plpgsql security definer set search_path = public, extensions as $$
declare v_season text; v_size integer; v_price integer; v_label text; v_status text;
begin
  select g.season_id, g.size, g.status into v_season, v_size, v_status
    from registration_groups g where g.id = p_group;
  if v_season is null then raise exception 'no such group'; end if;
  if v_status = 'paid' then raise exception 'this group is already paid'; end if;

  select pf.price_cents, pf.label into v_price, v_label
    from price_for_size(v_season, v_size) pf;
  if v_price is null then raise exception 'no price is set for a group of %', v_size; end if;

  update registration_groups g
     set price_cents = v_price, total_cents = v_price * v_size, tier_label = v_label
   where g.id = p_group;

  update registrations r set amount_cents = v_price
   where r.player_id in (select p.id from players p where p.group_id = p_group)
     and r.status = 'pending';

  return query
    select g.id, g.season_id, g.size, g.price_cents, g.total_cents, g.tier_label,
           g.payer_name, g.payer_email, g.status
    from registration_groups g where g.id = p_group;
end; $$;

-- Called by the webhook once Stripe confirms. Idempotent: Stripe retries, and
-- a webhook that charges twice is worse than one that does nothing.
create or replace function mark_group_paid(
  p_group uuid, p_session text, p_amount_total integer)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare v_status text;
begin
  select status into v_status from registration_groups where id = p_group;
  if v_status is null then raise exception 'no such group'; end if;
  if v_status = 'paid' then return false; end if;   -- already done, say so quietly

  update registration_groups
     set status = 'paid', provider = 'stripe', provider_ref = p_session,
         paid_at = now(),
         total_cents = coalesce(p_amount_total, total_cents)
   where id = p_group;

  update registrations r
     set status = 'paid', provider = 'stripe', provider_ref = p_session
   where r.player_id in (select p.id from players p where p.group_id = p_group);

  return true;
end; $$;

-- ------------------------------------------------------------ 5. admin reads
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
                     'waiver_pending', p.waiver_pending,
                     'waiver_token', p.waiver_token) order by p.full_name), '[]'::jsonb)
              from players p where p.group_id = g.id)
    from registration_groups g
    where g.season_id = p_season
    order by g.created_at desc;
end; $$;

-- ------------------------------------------------------------ 6. grants
revoke all on function register_group(text, jsonb, jsonb, text, integer, text)
  from public, anon, authenticated;
revoke all on function group_summary(uuid) from public, anon, authenticated;
revoke all on function waiver_invite(uuid) from public, anon, authenticated;
revoke all on function sign_waiver(uuid, text, integer, text) from public, anon, authenticated;
revoke all on function group_for_checkout(uuid) from public, anon, authenticated;
revoke all on function mark_group_paid(uuid, text, integer) from public, anon, authenticated;
revoke all on function admin_groups(uuid, text) from public, anon, authenticated;

grant execute on function register_group(text, jsonb, jsonb, text, integer, text) to anon;
grant execute on function group_summary(uuid) to anon;
grant execute on function waiver_invite(uuid) to anon;
grant execute on function sign_waiver(uuid, text, integer, text) to anon;
grant execute on function admin_groups(uuid, text) to anon;

-- group_for_checkout and mark_group_paid are deliberately NOT granted.
-- Only the Edge Functions, holding the service_role key, may call them.
-- If a browser could call mark_group_paid, registration would be free.

notify pgrst, 'reload schema';
