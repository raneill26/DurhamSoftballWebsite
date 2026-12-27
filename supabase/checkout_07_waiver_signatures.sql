-- ============================================================================
-- Signing is never refused. Matching is a separate, reversible step.
--
-- Run AFTER checkout_06_adoption.sql. Safe to run again.
-- Supersedes the sign_waiver_open in checkout_05_open_waiver.sql.
--
-- WHAT WAS WRONG
-- The old version refused to save a signature when the name did not match the
-- name on file for that email. That is backwards. A waiver that was not saved
-- protects nobody, and the person most likely to trip the check is somebody
-- who registered as "Mike" and signs as "Michael". Turning them away leaves
-- the league with no signature at all.
--
-- It also created a real player row for anyone who signed without registering,
-- which put substitutes and typos into the player base.
--
-- WHAT HAPPENS NOW
-- Every signature lands in waiver_signatures, always. Then it is matched:
--
--   email matches a player in the season   -> matched automatically
--   it does not                            -> unmatched, admin resolves it
--
-- Matching on email alone is deliberate. A name is typed differently by the
-- same person all the time; an address is the thing they control and the thing
-- the page tells them to reuse. Where the names differ, both are shown in the
-- admin so it is visible rather than silently merged.
-- ============================================================================

create table if not exists waiver_signatures (
  id               uuid primary key default gen_random_uuid(),
  season_id        text not null references seasons(id) on delete cascade,
  full_name        text not null,
  email            text not null,
  is_substitute    boolean not null default false,
  -- Null until matched. Matching is reversible, so this is not a hard link.
  player_id        uuid references players(id) on delete set null,
  matched_at       timestamptz,
  matched_how      text check (matched_how in ('email','admin','registration')),
  -- The same ESIGN evidence a waivers row carries, kept here too so an
  -- unmatched signature is still complete evidence on its own.
  waiver_version   text not null,
  signed_name      text not null,
  agreed_text_hash text not null,
  signature_image  text,
  ip_address       inet,
  user_agent       text,
  consent_count    integer,
  signed_at        timestamptz not null default now()
);

create index if not exists waiver_sig_season_idx on waiver_signatures(season_id);
create index if not exists waiver_sig_email_idx on waiver_signatures(season_id, lower(email));
create index if not exists waiver_sig_unmatched_idx
  on waiver_signatures(season_id) where player_id is null;

-- ------------------------------------------------- migrate 05's phantom rows
-- checkout_05 created a player row for anyone who signed without registering.
-- Move those into waiver_signatures and take them back out of the player base.
do $$
declare r record;
begin
  for r in
    select p.id, p.full_name, p.email, p.season_id, p.is_substitute,
           w.waiver_version, w.signed_name, w.agreed_text_hash,
           w.signature_image, w.ip_address, w.user_agent, w.consent_count, w.signed_at
    from players p
    join waivers w on w.player_id = p.id
    where not exists (select 1 from registrations x where x.player_id = p.id)
      and not exists (select 1 from waiver_signatures s
                       where s.season_id = p.season_id and lower(s.email) = lower(p.email))
  loop
    insert into waiver_signatures (season_id, full_name, email, is_substitute,
      waiver_version, signed_name, agreed_text_hash, signature_image,
      ip_address, user_agent, consent_count, signed_at)
    values (r.season_id, r.full_name, r.email, r.is_substitute,
      r.waiver_version, r.signed_name, r.agreed_text_hash, r.signature_image,
      r.ip_address, r.user_agent, r.consent_count, r.signed_at);

    -- Cascades the waivers row with it. The evidence now lives on the
    -- signature, which is where an unregistered signer belongs.
    delete from players where id = r.id;
  end loop;
end $$;

-- ------------------------------------------------------------ 1. sign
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
  v_sub      boolean;
  v_player   uuid;
  v_had      boolean;
  v_sig      uuid;
  v_ua       text;
  v_ip       inet;
  v_ip_raw   text;
begin
  select s.id into v_season from seasons s
   where s.is_current and s.sport = coalesce(p_sport,'softball') limit 1;
  if v_season is null then raise exception 'no season is open'; end if;

  -- Not gated on registration_open. A substitute may need to sign in week six.

  select w.version into v_version from waiver_versions w
   where w.is_active and w.sport = coalesce(p_sport,'softball') limit 1;
  if v_version is null then raise exception 'no active waiver'; end if;
  select cardinality(w.clauses) into v_required from waiver_versions w where w.version = v_version;
  if coalesce(p_consents,0) < v_required then
    raise exception 'all % acknowledgements are required', v_required;
  end if;

  v_name  := trim(coalesce(p_full_name,''));
  v_email := lower(trim(coalesce(p_email,'')));
  v_sub   := coalesce(p_is_substitute, false);

  if length(v_name) < 2 then raise exception 'enter your full name'; end if;
  if length(v_name) > 120 then raise exception 'that name is too long'; end if;
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'enter a valid email address';
  end if;
  if length(v_email) > 200 then raise exception 'that email is too long'; end if;

  -- The only identity check that remains: the signature matches the name
  -- typed on this form. Both came from the signer, so this cannot turn
  -- anybody away over a record they have never seen.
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

  -- Already signed this season under that address? Say so rather than stacking
  -- a second signature nobody will ever look at.
  if exists (select 1 from waiver_signatures s
              where s.season_id = v_season and lower(s.email) = v_email) then
    return query select 'already'::text,
      exists (select 1 from waiver_signatures s
               where s.season_id = v_season and lower(s.email) = v_email
                 and s.player_id is not null);
    return;
  end if;

  select p.id into v_player from players p
   where p.season_id = v_season and lower(p.email) = v_email;

  if v_player is not null then
    select exists (select 1 from waivers w where w.player_id = v_player) into v_had;
    if v_had then
      return query select 'already'::text, true;
      return;
    end if;
  end if;

  insert into waiver_signatures (season_id, full_name, email, is_substitute,
    player_id, matched_at, matched_how,
    waiver_version, signed_name, agreed_text_hash, signature_image,
    ip_address, user_agent, consent_count)
  values (v_season, v_name, v_email, v_sub,
    v_player, case when v_player is null then null else now() end,
    case when v_player is null then null else 'email' end,
    v_version, trim(p_signed_name), v_hash, nullif(p_signature_image,''),
    v_ip, nullif(v_ua,''), p_consents)
  returning id into v_sig;

  -- Matched: give the player their waivers row too, so every roster view and
  -- the existing evidence report keep working unchanged.
  if v_player is not null then
    insert into waivers (player_id, season_id, waiver_version, signed_name, agreed_text_hash,
                         user_agent, signature_image, ip_address, consent_count, server_hashed)
    values (v_player, v_season, v_version, trim(p_signed_name), v_hash,
            nullif(v_ua,''), nullif(p_signature_image,''), v_ip, p_consents, true)
    on conflict (player_id, season_id) do nothing;

    update players set waiver_pending = false, waiver_token = null where id = v_player;
  end if;

  return query select 'signed'::text, (v_player is not null);
end; $$;

-- -------------------------------------- 2. link on registration, automatic
-- Somebody signs on Monday and registers on Friday. The registration is the
-- authoritative identity, so the signature attaches itself the moment the
-- player row appears. A trigger rather than a change to register_group, so
-- this covers every way a player can be created.
create or replace function link_waiver_signature()
returns trigger language plpgsql security definer
set search_path = public, extensions as $$
declare v_sig record;
begin
  select s.* into v_sig from waiver_signatures s
   where s.season_id = new.season_id
     and lower(s.email) = lower(new.email)
     and s.player_id is null
     and not s.is_substitute
   limit 1;

  if v_sig.id is null then return new; end if;

  update waiver_signatures
     set player_id = new.id, matched_at = now(), matched_how = 'registration'
   where id = v_sig.id;

  insert into waivers (player_id, season_id, waiver_version, signed_name, agreed_text_hash,
                       user_agent, signature_image, ip_address, consent_count, server_hashed)
  values (new.id, new.season_id, v_sig.waiver_version, v_sig.signed_name, v_sig.agreed_text_hash,
          v_sig.user_agent, v_sig.signature_image, v_sig.ip_address, v_sig.consent_count, true)
  on conflict (player_id, season_id) do nothing;

  -- They have signed, so no link should be sent and none should work.
  update players set waiver_pending = false, waiver_token = null where id = new.id;
  return new;
end; $$;

drop trigger if exists players_link_waiver on players;
create trigger players_link_waiver
  after insert on players
  for each row execute function link_waiver_signature();

-- ------------------------------------------------------------ 3. admin
-- Unmatched only. Substitutes and everyone else come back together with the
-- flag, so the page can split them without two round trips.
create or replace function admin_unmatched_waivers(p_token uuid, p_season text)
returns table (id uuid, full_name text, email text, is_substitute boolean,
               signed_at timestamptz, email_in_use boolean)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select s.id, s.full_name, s.email, s.is_substitute, s.signed_at,
           -- True means a player holds that address but the signature still
           -- did not attach, which only happens if it was matched and then
           -- unmatched by hand. Worth flagging rather than hiding.
           exists (select 1 from players p
                    where p.season_id = s.season_id and lower(p.email) = lower(s.email))
    from waiver_signatures s
    where s.season_id = p_season and s.player_id is null
    order by s.is_substitute, s.signed_at desc;
end; $$;

-- Search the season's players, for the match box. Returns whether they
-- already have a waiver, so nobody is matched over an existing signature by
-- accident.
create or replace function admin_find_players(p_token uuid, p_season text, p_q text)
returns table (id uuid, full_name text, email text, team_id text, has_waiver boolean)
language plpgsql security definer set search_path = public, extensions as $$
declare v_q text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  v_q := '%' || lower(trim(coalesce(p_q,''))) || '%';
  return query
    select p.id, p.full_name, p.email, p.team_id,
           exists (select 1 from waivers w where w.player_id = p.id)
    from players p
    where p.season_id = p_season
      and (lower(p.full_name) like v_q or lower(p.email) like v_q)
    order by exists (select 1 from waivers w where w.player_id = p.id), p.full_name
    limit 25;
end; $$;

create or replace function admin_match_waiver(p_token uuid, p_sig uuid, p_player uuid)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare v_sig record; v_season text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;

  select * into v_sig from waiver_signatures where id = p_sig;
  if v_sig.id is null then raise exception 'no such signature'; end if;
  if v_sig.player_id is not null then raise exception 'that signature is already matched'; end if;

  select season_id into v_season from players where id = p_player;
  if v_season is null then raise exception 'no such player'; end if;
  if v_season <> v_sig.season_id then
    raise exception 'that player is in a different season';
  end if;
  if exists (select 1 from waivers w where w.player_id = p_player) then
    raise exception 'that player already has a signed waiver';
  end if;

  update waiver_signatures
     set player_id = p_player, matched_at = now(), matched_how = 'admin'
   where id = p_sig;

  insert into waivers (player_id, season_id, waiver_version, signed_name, agreed_text_hash,
                       user_agent, signature_image, ip_address, consent_count, server_hashed)
  values (p_player, v_sig.season_id, v_sig.waiver_version, v_sig.signed_name,
          v_sig.agreed_text_hash, v_sig.user_agent, v_sig.signature_image,
          v_sig.ip_address, v_sig.consent_count, true);

  update players set waiver_pending = false, waiver_token = null where id = p_player;
  return true;
end; $$;

-- Undo a match. Takes the waivers row back out, so the player reads as
-- unsigned again rather than keeping evidence that belongs to someone else.
create or replace function admin_unmatch_waiver(p_token uuid, p_sig uuid)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare v_player uuid; v_season text;
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  select player_id, season_id into v_player, v_season from waiver_signatures where id = p_sig;
  if v_player is null then return false; end if;

  delete from waivers where player_id = v_player and season_id = v_season;
  update players set waiver_pending = true, waiver_token = coalesce(waiver_token, gen_random_uuid())
   where id = v_player;
  update waiver_signatures set player_id = null, matched_at = null, matched_how = null
   where id = p_sig;
  return true;
end; $$;

-- Junk, a duplicate, or a test. Only ever an unmatched one: deleting a matched
-- signature would leave a waivers row with nothing behind it.
create or replace function admin_delete_waiver_signature(p_token uuid, p_sig uuid)
returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  if exists (select 1 from waiver_signatures where id = p_sig and player_id is not null) then
    raise exception 'unmatch it first';
  end if;
  delete from waiver_signatures where id = p_sig;
  return found;
end; $$;

alter table waiver_signatures enable row level security;

revoke all on function sign_waiver_open(text, text, text, boolean, text, integer, text)
  from public, anon, authenticated;
revoke all on function admin_unmatched_waivers(uuid, text) from public, anon, authenticated;
revoke all on function admin_find_players(uuid, text, text) from public, anon, authenticated;
revoke all on function admin_match_waiver(uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function admin_unmatch_waiver(uuid, uuid) from public, anon, authenticated;
revoke all on function admin_delete_waiver_signature(uuid, uuid) from public, anon, authenticated;
revoke all on function link_waiver_signature() from public, anon, authenticated;

grant execute on function sign_waiver_open(text, text, text, boolean, text, integer, text) to anon;
grant execute on function admin_unmatched_waivers(uuid, text) to anon;
grant execute on function admin_find_players(uuid, text, text) to anon;
grant execute on function admin_match_waiver(uuid, uuid, uuid) to anon;
grant execute on function admin_unmatch_waiver(uuid, uuid) to anon;
grant execute on function admin_delete_waiver_signature(uuid, uuid) to anon;

notify pgrst, 'reload schema';
