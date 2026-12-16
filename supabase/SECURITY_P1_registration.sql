-- P1 SECURITY FIX: registration integrity (DS-04) and waiver evidence (DS-05).
-- Paste-safe. Run in the Supabase SQL editor. Safe to run again.
--
-- DS-04, what was wrong
--   register_player upserted on (email, season_id). Anyone who knew a player's
--   email could resubmit and overwrite their name, phone, preferred team and
--   shirt size, with no proof they owned that address. They could also
--   pre-register someone, and because the waiver insert was ON CONFLICT DO
--   NOTHING, the genuine player's later waiver was silently discarded.
--   The season was caller-chosen too, so a submission could target a past
--   season or the other sport.
--
-- DS-05, what was wrong
--   The browser supplied the waiver version, the text hash, the signature and
--   the user agent, and the server stored whatever it was given. Empty strings
--   satisfied NOT NULL while carrying no evidentiary value. A waiver row's mere
--   existence was reported as "signed".
--
-- The approach here
--   Intake is insert-only. A repeat submission for an address that already
--   registered is refused, and corrections go through the admin. That removes
--   the attack without needing an email-verification round trip.
--   Waiver text moves into the database. The server picks the active version,
--   hashes its own canonical text, and ignores whatever the browser claims.


-- 1. Canonical waiver text, server-held.
create table if not exists waiver_versions (
  version     text primary key,
  sport       text not null default 'softball' check (sport in ('softball','wiffle')),
  intro       text not null,
  clauses     text[] not null,
  is_active   boolean not null default false,
  created_at  timestamptz not null default now()
);
alter table waiver_versions enable row level security;

-- Only one active version per sport, enforced by the database.
drop index if exists waiver_versions_one_active_idx;
create unique index waiver_versions_one_active_idx
  on waiver_versions (sport) where is_active;

-- The canonical text of a version, assembled the same way every time. This is
-- the string that gets hashed, so its construction must never vary.
create or replace function waiver_text(p_version text)
returns text language sql stable set search_path = public, extensions as $$
  select w.intro || E'\n\n' || array_to_string(w.clauses, E'\n\n')
  from waiver_versions w where w.version = p_version;
$$;

create or replace function waiver_hash(p_version text)
returns text language sql stable set search_path = public, extensions as $$
  select encode(digest(waiver_text(p_version), 'sha256'), 'hex');
$$;

-- What the registration page renders. The page must display exactly this, so
-- that what the player saw is what the server hashed.
create or replace function public_waiver(p_sport text default 'softball')
returns table (version text, intro text, clauses text[], text_hash text)
language sql security definer set search_path = public, extensions as $$
  select w.version, w.intro, w.clauses, waiver_hash(w.version)
  from waiver_versions w
  where w.sport = p_sport and w.is_active
  limit 1;
$$;


-- 2. The 2026 softball waiver, word for word from assets/js/waiver.js.
--    Do not reword casually: the hash of this exact text is the evidence.
insert into waiver_versions (version, sport, intro, clauses, is_active) values (
  '2026-v2', 'softball',
  'Players that participate in any 2026 season of Durham Softball are required to complete this waiver. Everyone must complete this waiver for 2026, even if you played in 2025. To participate in any way with Durham Softball league, the undersigned must acknowledge and agree to these terms.',
  array[
    'The risk of injury from the activities involved in this program is significant, including the potential for permanent paralysis and death, and while particular rules, equipment, and personal discipline may reduce this risk, the risk of serious injury does exist.',
    'I knowingly and willingly assume the risks of playing the game, both known and unknown, even if arising from the negligence of others, and assume full responsibility for my participation.',
    'I willingly agree to comply with the stated and customary terms and conditions for participation. If, however, I observe any unusual significant hazard during my presence or participation, I will remove myself from participation and bring such to the attention of the nearest official immediately.',
    'I, for myself and on behalf of my heirs, assigns, personal representatives and next of kin, hereby release and hold harmless Play NC, Inc. and their directors, officers, officials, agents, volunteers and/or employees, other participants, sponsoring agencies, sponsors, advertisers, and if applicable, owners and lessors of premises used to conduct the event ("releasees"), with respect to any and all injury, disability, death, or loss or damage to person or property, whether arising from the negligence of the releasees or otherwise, to the fullest extent permitted by law.',
    'I will not attend a game if I have had a fever, sore throat, cough, or any other respiratory symptoms consistent with COVID, Flu, Strep, or other respiratory illnesses within the last 5 days before my game. I will respect the medical concerns of others and take precautions to ensure the safety of my teammates and opponents.',
    'I HAVE READ THIS RELEASE OF LIABILITY AND ASSUMPTION OF RISK AGREEMENT, FULLY UNDERSTAND ITS TERMS, UNDERSTAND THAT I HAVE GIVEN UP SUBSTANTIAL RIGHTS BY SIGNING IT, AND SIGN IT FREELY AND VOLUNTARILY WITHOUT ANY INDUCEMENT.'
  ],
  true
) on conflict (version) do update
  set intro = excluded.intro, clauses = excluded.clauses, sport = excluded.sport;


-- 3. Evidence columns the old table did not have.
alter table waivers add column if not exists consent_count integer;
alter table waivers add column if not exists server_hashed boolean not null default false;


-- 4. Registration intake. Insert-only, server-authored evidence.
--    The old 11-argument version is dropped so no client can reach it.
drop function if exists register_player(text, text, text, text, text, text, text, text, text, text, text);

create or replace function register_player(
  p_sport        text,
  p_full_name    text,
  p_email        text,
  p_phone        text,
  p_team_id      text,
  p_signed_name  text,
  p_consents     integer,
  p_signature_image text default null,
  p_shirt_size   text default null)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare
  v_season   text;
  v_version  text;
  v_hash     text;
  v_player   uuid;
  v_email    text;
  v_ua       text;
  -- waivers.ip_address is inet, not text. Declaring this as text and inserting
  -- it raw is what made every registration fail with "column ip_address is of
  -- type inet but expression is of type text".
  v_ip       inet;
  v_ip_raw   text;
  v_required integer;
begin
  if p_sport is null or p_sport not in ('softball','wiffle') then
    raise exception 'unknown sport';
  end if;

  if coalesce((select value from site_settings where key='registration_open'),'false') <> 'true' then
    raise exception 'registration is closed';
  end if;

  -- The season is NOT caller-chosen. It is whichever season is live for this
  -- sport, so a submission cannot target a past season or the other sport.
  select id into v_season from seasons where is_current and sport = p_sport limit 1;
  if v_season is null then raise exception 'no season is open for sign-ups'; end if;

  -- Bounds. The old function accepted a 100,000-character signature.
  v_email := lower(trim(coalesce(p_email,'')));
  if length(trim(coalesce(p_full_name,''))) < 2  then raise exception 'name required'; end if;
  if length(trim(p_full_name)) > 120                then raise exception 'name is too long'; end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'        then raise exception 'valid email required'; end if;
  if length(v_email) > 200                          then raise exception 'email is too long'; end if;
  if length(coalesce(p_phone,'')) > 40              then raise exception 'phone number is too long'; end if;
  if length(trim(coalesce(p_signed_name,''))) < 2   then raise exception 'signature required'; end if;
  if length(trim(p_signed_name)) > 120              then raise exception 'signature is too long'; end if;
  if length(coalesce(p_shirt_size,'')) > 10         then raise exception 'invalid shirt size'; end if;
  if length(coalesce(p_signature_image,'')) > 250000 then raise exception 'signature image is too large'; end if;
  if p_signature_image is not null and p_signature_image <> ''
     and p_signature_image !~ '^data:image/(png|jpeg);base64,[A-Za-z0-9+/=]+$' then
    raise exception 'signature image is not a valid inline image';
  end if;

  -- The preferred team must be in this season. A nonexistent id used to pass.
  if nullif(p_team_id,'') is not null
     and not exists (select 1 from teams t where t.id = p_team_id and t.season_id = v_season) then
    raise exception 'that team is not in the current season';
  end if;

  -- INSERT ONLY. A repeat submission used to overwrite the existing player,
  -- which is how an anonymous caller could edit someone else's record.
  if exists (select 1 from players p where p.email = v_email and p.season_id = v_season) then
    raise exception 'that email is already registered for this season'
      using errcode = '23505';
  end if;

  -- The active waiver and ITS OWN hash. Whatever the browser claimed is
  -- ignored entirely, which is the point of DS-05.
  select w.version into v_version
  from waiver_versions w where w.sport = p_sport and w.is_active limit 1;
  if v_version is null then raise exception 'no active waiver for this sport'; end if;
  v_hash := waiver_hash(v_version);

  -- Every clause must have been acknowledged.
  select coalesce(array_length(w.clauses, 1), 0) into v_required
  from waiver_versions w where w.version = v_version;
  if coalesce(p_consents, 0) < v_required then
    raise exception 'all % acknowledgements are required', v_required;
  end if;

  -- Request metadata from PostgREST rather than from the caller's JSON body.
  begin
    v_ua := left(coalesce(current_setting('request.headers', true)::json ->> 'user-agent', ''), 400);
    -- x-forwarded-for is a list: "client, proxy1, proxy2". The client is first.
    v_ip_raw := trim(split_part(
      coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1));
  exception when others then
    v_ua := null; v_ip_raw := null;
  end;

  -- Cast on its own, with its own guard. A header that is empty, malformed or
  -- spoofed must never be the reason somebody cannot register: the IP is
  -- supporting evidence on the waiver, not something the signup depends on.
  begin
    v_ip := nullif(v_ip_raw, '')::inet;
  exception when others then
    v_ip := null;
  end;

  insert into players (full_name, email, phone, preferred_team_id, shirt_size, season_id)
  values (trim(p_full_name), v_email, nullif(trim(coalesce(p_phone,'')),''),
          nullif(p_team_id,''), nullif(p_shirt_size,''), v_season)
  returning id into v_player;

  insert into waivers (player_id, season_id, waiver_version, signed_name, agreed_text_hash,
                       user_agent, signature_image, ip_address, consent_count, server_hashed)
  values (v_player, v_season, v_version, trim(p_signed_name), v_hash,
          nullif(v_ua,''), nullif(p_signature_image,''), v_ip,
          p_consents, true);

  insert into registrations (player_id, season_id, status)
  values (v_player, v_season, 'pending')
  on conflict (player_id, season_id) do nothing;

  return v_player;
end; $$;


-- 5. Evidence check. Confirms a stored waiver still matches the canonical text
--    of its version, so tampering or a text edit is detectable.
create or replace function admin_waiver_evidence(p_token uuid, p_season text default null)
returns table (player text, email text, signed_name text, waiver_version text,
               signed_at timestamptz, server_hashed boolean, hash_matches boolean)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select p.full_name, p.email, w.signed_name, w.waiver_version, w.created_at,
           w.server_hashed,
           (w.agreed_text_hash = waiver_hash(w.waiver_version))
    from waivers w join players p on p.id = w.player_id
    where p_season is null or w.season_id = p_season
    order by w.created_at desc;
end; $$;


-- 6. Grants. Revoke first: Postgres grants EXECUTE to PUBLIC by default.
revoke all on function waiver_text(text)            from public, anon, authenticated;
revoke all on function waiver_hash(text)            from public, anon, authenticated;
revoke all on function public_waiver(text)          from public, anon, authenticated;
revoke all on function register_player(text, text, text, text, text, text, integer, text, text)
  from public, anon, authenticated;
revoke all on function admin_waiver_evidence(uuid, text) from public, anon, authenticated;

grant execute on function public_waiver(text) to anon;
grant execute on function register_player(text, text, text, text, text, text, integer, text, text) to anon;
grant execute on function admin_waiver_evidence(uuid, text) to anon;

notify pgrst, 'reload schema';
