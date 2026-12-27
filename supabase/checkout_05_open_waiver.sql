-- ============================================================================
-- The open waiver page: durhamsoftball.com/waiver
--
-- Run AFTER checkout_02_register.sql. Safe to run again.
--
-- Anybody can sign here with their name and email. No token, no login. Three
-- people use it:
--
--   1. a registered player who never got, or lost, their link
--   2. somebody signing BEFORE they register, which is why the page asks for
--      the same email they will register with
--   3. a substitute, who plays but never pays
--
-- MATCHING IS BY EMAIL, so a signature can arrive before or after the
-- registration and still end up on the same person. That works because a
-- waiver-only signer gets a real player row with no registrations row, and
-- registering later ADOPTS that row rather than colliding with it. One row per
-- person per season, which is what the unique(email, season_id) index wants.
--
-- WHAT THIS PAGE DOES NOT DO: it never reveals whether an email is registered,
-- or whose name is on it. A public endpoint that answers "is this address one
-- of yours" is an address checker for anyone who wants one.
-- ============================================================================

alter table players add column if not exists is_substitute boolean not null default false;

-- A player who has signed but not registered. Useful on its own, and it is
-- what makes adoption below cheap to check.
create or replace function player_is_registered(p_player uuid)
returns boolean language sql stable security definer
set search_path = public, extensions as $$
  select exists (select 1 from registrations r where r.player_id = p_player);
$$;

-- ----------------------------------------------------------- sign it
create or replace function sign_waiver_open(
  p_sport           text,
  p_full_name       text,
  p_email           text,
  p_is_substitute   boolean,
  p_signed_name     text,
  p_consents        integer,
  p_signature_image text)
returns table (outcome text, matched boolean)
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_season   text;
  v_version  text;
  v_required integer;
  v_hash     text;
  v_email    text;
  v_name     text;
  v_player   uuid;
  v_existing text;
  v_signed   boolean;
  v_ua       text;
  v_ip       inet;
  v_ip_raw   text;
begin
  select s.id into v_season from seasons s
   where s.is_current and s.sport = coalesce(p_sport,'softball') limit 1;
  if v_season is null then raise exception 'no season is open'; end if;

  -- Deliberately NOT gated on registration_open. A substitute may need to sign
  -- in week six, and a player who lost their link should never be told to come
  -- back later for something they already owe us.

  select w.version into v_version from waiver_versions w
   where w.is_active and w.sport = coalesce(p_sport,'softball') limit 1;
  if v_version is null then raise exception 'no active waiver'; end if;
  select cardinality(w.clauses) into v_required from waiver_versions w where w.version = v_version;
  if coalesce(p_consents,0) < v_required then
    raise exception 'all % acknowledgements are required', v_required;
  end if;

  v_name  := trim(coalesce(p_full_name,''));
  v_email := lower(trim(coalesce(p_email,'')));

  if length(v_name) < 2 then raise exception 'enter your full name'; end if;
  if length(v_name) > 120 then raise exception 'that name is too long'; end if;
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'enter a valid email address';
  end if;
  if length(v_email) > 200 then raise exception 'that email is too long'; end if;

  if lower(regexp_replace(trim(coalesce(p_signed_name,'')), '\s+', ' ', 'g'))
     is distinct from lower(regexp_replace(v_name, '\s+', ' ', 'g')) then
    raise exception 'the name under your signature must match the full name you entered';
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

  -- Is this email already a player this season?
  select p.id, p.full_name into v_player, v_existing
    from players p where p.season_id = v_season and lower(p.email) = v_email;

  if v_player is not null then
    select exists (select 1 from waivers w where w.player_id = v_player) into v_signed;
    if v_signed then
      return query select 'already'::text, true;
      return;
    end if;

    -- The name has to match the one on file. Someone signing a liability
    -- waiver under a different name than the roster carries is the exact
    -- thing this document exists to prevent.
    --
    -- The error says nothing about the name on file, and nothing about
    -- whether the address is registered: this function is public, and a
    -- message that confirmed either would make it a lookup tool.
    if lower(regexp_replace(v_existing, '\s+', ' ', 'g'))
       is distinct from lower(regexp_replace(v_name, '\s+', ' ', 'g')) then
      raise exception 'that name and email do not match our records. Email playncinc@gmail.com and we will sort it out';
    end if;

    insert into waivers (player_id, season_id, waiver_version, signed_name, agreed_text_hash,
                         user_agent, signature_image, ip_address, consent_count, server_hashed)
    values (v_player, v_season, v_version, trim(p_signed_name), v_hash,
            nullif(v_ua,''), nullif(p_signature_image,''), v_ip, p_consents, true)
    on conflict (player_id, season_id) do nothing;

    update players
       set waiver_pending = false,
           waiver_token = null,
           -- Only flag a substitute who is not a paying registration. Someone
           -- who registered and ticked the box by mistake stays a player.
           is_substitute = case
             when player_is_registered(v_player) then is_substitute
             else coalesce(p_is_substitute, false)
           end
     where id = v_player;

    return query select 'signed'::text, true;
    return;
  end if;

  -- Nobody with that email yet. Create the player, waiver only: no
  -- registrations row, so nothing here implies anybody has paid. Registering
  -- later finds this row and adopts it.
  insert into players (full_name, email, season_id, waiver_pending,
                       is_substitute, shirt_size)
  values (v_name, v_email, v_season, false, coalesce(p_is_substitute,false), null)
  returning id into v_player;

  insert into waivers (player_id, season_id, waiver_version, signed_name, agreed_text_hash,
                       user_agent, signature_image, ip_address, consent_count, server_hashed)
  values (v_player, v_season, v_version, trim(p_signed_name), v_hash,
          nullif(v_ua,''), nullif(p_signature_image,''), v_ip, p_consents, true);

  return query select 'signed'::text, false;
end; $$;

-- ------------------------------------------------- adoption on registration
-- register_group used to refuse any email already in the season. That is
-- right for a second registration and wrong for somebody who signed the
-- waiver first: it would lock them out of registering at all.
--
-- A row counts as "already registered" only when it has a registrations row.
-- A waiver-only row is adopted instead.
create or replace function adopt_waiver_player(
  p_season text, p_email text, p_name text, p_group uuid,
  p_phone text, p_gender text, p_shirt text, p_team text, p_backup text)
returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare v_player uuid;
begin
  select p.id into v_player
    from players p
   where p.season_id = p_season and lower(p.email) = lower(trim(p_email));
  if v_player is null then return null; end if;

  if player_is_registered(v_player) then
    raise exception 'that email is already registered for this season' using errcode = '23505';
  end if;

  update players
     set full_name = trim(p_name),
         phone = coalesce(nullif(trim(coalesce(p_phone,'')),''), phone),
         gender = coalesce(nullif(p_gender,''), gender),
         shirt_size = coalesce(nullif(p_shirt,''), shirt_size),
         preferred_team_id = coalesce(nullif(p_team,''), preferred_team_id),
         backup_team_id = coalesce(nullif(p_backup,''), backup_team_id),
         group_id = p_group,
         -- They are paying now, so they are not a substitute any more.
         is_substitute = false
   where id = v_player;

  return v_player;
end; $$;

-- ------------------------------------------------------------ admin view
create or replace function admin_waiver_only(p_token uuid, p_season text)
returns table (id uuid, full_name text, email text, is_substitute boolean,
               signed_at timestamptz)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select p.id, p.full_name, p.email, p.is_substitute, w.signed_at
    from players p
    join waivers w on w.player_id = p.id
    where p.season_id = p_season
      and not exists (select 1 from registrations r where r.player_id = p.id)
    order by p.is_substitute desc, w.signed_at desc;
end; $$;

revoke all on function player_is_registered(uuid) from public, anon, authenticated;
revoke all on function sign_waiver_open(text, text, text, boolean, text, integer, text)
  from public, anon, authenticated;
revoke all on function adopt_waiver_player(text, text, text, uuid, text, text, text, text, text)
  from public, anon, authenticated;
revoke all on function admin_waiver_only(uuid, text) from public, anon, authenticated;

grant execute on function sign_waiver_open(text, text, text, boolean, text, integer, text) to anon;
grant execute on function admin_waiver_only(uuid, text) to anon;
-- player_is_registered and adopt_waiver_player stay internal.

notify pgrst, 'reload schema';
