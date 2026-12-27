-- ============================================================================
-- register_group, rewritten so a waiver signed first does not block registering
--
-- Run AFTER checkout_05_open_waiver.sql. Safe to run again. Replaces the
-- version from checkout_02_register.sql.
--
-- WHAT CHANGED AND WHY
-- The old version refused any email already present in the season. That is
-- correct for a second registration and wrong for somebody who signed at
-- /waiver first, which the page actively encourages: it would tell them they
-- were already registered when they had only signed, and leave them with no
-- way to register at all.
--
-- Now a row blocks registration only when it has a registrations row. A
-- waiver-only row is adopted: same player, details filled in, waiver kept.
-- ============================================================================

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
  v_taken    text;
begin
  select s.id into v_season from seasons s
   where s.is_current and s.sport = coalesce(p_sport,'softball') limit 1;
  if v_season is null then raise exception 'no season is open'; end if;

  if coalesce((select value from site_settings where key = 'registration_open'), 'false') <> 'true' then
    raise exception 'registration is closed';
  end if;

  select w.version into v_version from waiver_versions w
   where w.is_active and w.sport = coalesce(p_sport,'softball') limit 1;
  if v_version is null then raise exception 'no active waiver'; end if;
  select cardinality(w.clauses) into v_required from waiver_versions w where w.version = v_version;
  if coalesce(p_consents, 0) < v_required then
    raise exception 'all % acknowledgements are required', v_required;
  end if;
  v_hash := waiver_hash(v_version);

  -- ---- payer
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

  -- ---- members, validated before anything is written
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
      if lower(trim(m ->> 'email')) = any(v_emails) then
        raise exception 'the email % appears twice in this group', m ->> 'email';
      end if;
      v_emails := v_emails || lower(trim(m ->> 'email'));
    end loop;
  end if;

  -- THE CHANGE: only a row that has actually registered blocks this. A
  -- waiver-only row gets adopted below.
  select p.email into v_taken
    from players p
   where p.season_id = v_season
     and lower(p.email) = any(v_emails)
     and exists (select 1 from registrations r where r.player_id = p.id)
   limit 1;
  if v_taken is not null then
    raise exception '% is already registered for this season', v_taken
      using errcode = '23505';
  end if;

  select pf.price_cents, pf.label into v_price, v_label
    from price_for_size(v_season, v_size) pf;
  if v_price is null then
    raise exception 'no price is set for a group of %', v_size;
  end if;

  begin
    v_ua := left(coalesce(current_setting('request.headers', true)::json ->> 'user-agent', ''), 400);
    v_ip_raw := trim(split_part(
      coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1));
  exception when others then v_ua := null; v_ip_raw := null; end;
  begin v_ip := nullif(v_ip_raw,'')::inet; exception when others then v_ip := null; end;

  insert into registration_groups (season_id, payer_name, payer_email, size,
                                   price_cents, total_cents, tier_label)
  values (v_season, trim(p_payer ->> 'full_name'), v_email, v_size,
          v_price, v_price * v_size, v_label)
  returning id into v_group;

  -- ---- the payer: adopt a waiver-only row if there is one
  v_player := adopt_waiver_player(v_season, v_email, p_payer ->> 'full_name', v_group,
                p_payer ->> 'phone', p_payer ->> 'gender', p_payer ->> 'shirt_size',
                p_payer ->> 'team_id', p_payer ->> 'backup_team_id');

  if v_player is null then
    insert into players (full_name, email, phone, preferred_team_id, backup_team_id,
                         shirt_size, gender, season_id, group_id, waiver_pending)
    values (trim(p_payer ->> 'full_name'), v_email,
            nullif(trim(coalesce(p_payer ->> 'phone','')),''),
            nullif(p_payer ->> 'team_id',''), nullif(p_payer ->> 'backup_team_id',''),
            nullif(p_payer ->> 'shirt_size',''), nullif(p_payer ->> 'gender',''),
            v_season, v_group, false)
    returning id into v_player;
  end if;

  -- They are signing right now either way. If an adopted row already had a
  -- waiver, keep the original: it is the earlier signature and the evidence
  -- that matters.
  insert into waivers (player_id, season_id, waiver_version, signed_name, agreed_text_hash,
                       user_agent, signature_image, ip_address, consent_count, server_hashed)
  values (v_player, v_season, v_version, trim(p_signed_name), v_hash,
          nullif(v_ua,''), nullif(p_signature_image,''), v_ip, p_consents, true)
  on conflict (player_id, season_id) do nothing;

  update players set waiver_pending = false, waiver_token = null where id = v_player;

  insert into registrations (player_id, season_id, status, amount_cents, provider)
  values (v_player, v_season, 'pending', v_price, 'stripe')
  on conflict (player_id, season_id) do nothing;

  -- ---- teammates
  if p_members is not null then
    for m in select * from jsonb_array_elements(p_members) loop
      v_player := adopt_waiver_player(v_season, lower(trim(m ->> 'email')),
                    m ->> 'full_name', v_group, null, m ->> 'gender',
                    m ->> 'shirt_size', p_payer ->> 'team_id', p_payer ->> 'backup_team_id');

      if v_player is null then
        -- New person: needs a token so they can sign for themselves.
        insert into players (full_name, email, shirt_size, gender, season_id,
                             group_id, waiver_pending, waiver_token,
                             preferred_team_id, backup_team_id)
        values (trim(m ->> 'full_name'), lower(trim(m ->> 'email')),
                nullif(m ->> 'shirt_size',''), nullif(m ->> 'gender',''),
                v_season, v_group, true, gen_random_uuid(),
                nullif(p_payer ->> 'team_id',''), nullif(p_payer ->> 'backup_team_id',''))
        returning id into v_player;
      end if;
      -- An adopted teammate already signed, so adopt_waiver_player left
      -- waiver_pending false and they get no link. Nobody is asked to sign
      -- a second time.

      insert into registrations (player_id, season_id, status, amount_cents, provider)
      values (v_player, v_season, 'pending', v_price, 'stripe')
      on conflict (player_id, season_id) do nothing;
    end loop;
  end if;

  return v_group;
end; $$;

revoke all on function register_group(text, jsonb, jsonb, text, integer, text)
  from public, anon, authenticated;
grant execute on function register_group(text, jsonb, jsonb, text, integer, text) to anon;

notify pgrst, 'reload schema';
