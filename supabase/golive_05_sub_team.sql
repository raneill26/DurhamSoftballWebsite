-- ============================================================================
-- Record which team a substitute is filling in for
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Run AFTER golive_04_season_records.sql.
--
-- WHY
-- A substitute signs the waiver and then plays for somebody. Until now the
-- league knew a sub had signed but not who they were subbing for, which is
-- the one thing you need if anything goes wrong on the field: whose game was
-- it, whose captain called them in, which roster were they on that day.
--
-- The team is stored on the signature rather than on a player row, because a
-- substitute deliberately is not a player row. They have not registered and
-- have not paid, and putting them in `players` would make them show up in
-- roster counts and team lists as though they had.
-- ============================================================================

alter table waiver_signatures add column if not exists sub_team_id text
  references teams(id) on delete set null;

create index if not exists waiver_sig_subteam_idx
  on waiver_signatures(sub_team_id) where sub_team_id is not null;


-- ---------------------------------------------------------------- the signer
-- p_sub_team is last and defaults to null, so nothing that already calls this
-- breaks. It is only kept when the signer actually ticked substitute: a team
-- picked and then unticked must not leave a stray association behind.
drop function if exists sign_waiver_open(text, text, text, boolean, text, integer, text, text);
create or replace function sign_waiver_open(
  p_sport           text,
  p_full_name       text,
  p_email           text,
  p_is_substitute   boolean,
  p_signed_name     text,
  p_consents        integer,
  p_signature_image text,
  p_sub_team        text default null)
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
  v_team     text;
  v_player   uuid;
  v_had      boolean;
  v_ua       text;
  v_ip       inet;
  v_ip_raw   text;
begin
  select s.id into v_season from seasons s
   where s.is_current and s.sport = coalesce(p_sport,'softball') limit 1;
  if v_season is null then raise exception 'no season is open'; end if;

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

  -- The team only means anything for a substitute, and it has to be a team in
  -- the season they are about to play in. A team id from last season would be
  -- accepted by the foreign key and tell the league nothing useful.
  if v_sub then
    v_team := nullif(trim(coalesce(p_sub_team,'')), '');
    if v_team is null then
      raise exception 'choose the team you are subbing for';
    end if;
    if not exists (select 1 from teams t
                    where t.id = v_team and t.season_id = v_season) then
      raise exception 'that team is not in the current season';
    end if;
  else
    v_team := null;
  end if;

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

  -- Already signed this season under that address.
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
    sub_team_id, player_id, matched_at, matched_how,
    waiver_version, signed_name, agreed_text_hash, signature_image,
    ip_address, user_agent, consent_count)
  values (v_season, v_name, v_email, v_sub,
    v_team,
    v_player, case when v_player is null then null else now() end,
    case when v_player is null then null else 'email' end,
    v_version, trim(p_signed_name), v_hash, nullif(p_signature_image,''),
    v_ip, nullif(v_ua,''), p_consents);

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


-- ------------------------------------------------- the admin sees the team
drop function if exists admin_unmatched_waivers(uuid, text);
create or replace function admin_unmatched_waivers(p_token uuid, p_season text)
returns table (id uuid, full_name text, email text, is_substitute boolean,
               signed_at timestamptz, email_in_use boolean,
               sub_team_id text, sub_team_name text)
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select s.id, s.full_name, s.email, s.is_substitute, s.signed_at,
           exists (select 1 from players p
                    where p.season_id = s.season_id and lower(p.email) = lower(s.email)),
           s.sub_team_id,
           t.name
    from waiver_signatures s
    left join teams t on t.id = s.sub_team_id
    where s.season_id = p_season and s.player_id is null
    order by s.is_substitute, s.signed_at desc;
end; $$;


-- Who is subbing for whom, this season. Useful on its own and the thing the
-- whole change exists to answer.
drop function if exists admin_substitutes(uuid, text);
create or replace function admin_substitutes(p_token uuid, p_season text)
returns table (full_name text, email text, team_id text, team_name text,
               league text, signed_at timestamptz)
language plpgsql stable security definer set search_path = public, extensions as $$
begin
  if not is_admin(p_token) then raise exception 'not signed in' using errcode='28000'; end if;
  return query
    select s.full_name, s.email, s.sub_team_id, t.name, t.league, s.signed_at
    from waiver_signatures s
    left join teams t on t.id = s.sub_team_id
    where s.season_id = p_season and s.is_substitute
    order by t.name nulls last, s.full_name;
end; $$;


revoke all on function sign_waiver_open(text, text, text, boolean, text, integer, text, text)
  from public, anon, authenticated;
revoke all on function admin_unmatched_waivers(uuid, text) from public, anon, authenticated;
revoke all on function admin_substitutes(uuid, text) from public, anon, authenticated;

grant execute on function sign_waiver_open(text, text, text, boolean, text, integer, text, text) to anon;
grant execute on function admin_unmatched_waivers(uuid, text) to anon;
grant execute on function admin_substitutes(uuid, text) to anon;

-- The old 7-argument version would still be callable and would silently drop
-- the team, so it goes.
drop function if exists sign_waiver_open(text, text, text, boolean, text, integer, text);

notify pgrst, 'reload schema';


-- ============================================================================
-- Checks. Run separately.
-- ============================================================================
-- 1. Who is subbing for whom:
--      select * from admin_substitutes('<token>',
--        (select id from seasons where is_current and sport='softball'));
--
-- 2. A substitute with no team is refused. From the /waiver page, tick
--    substitute, leave the team unchosen, and submit. Expect
--    "choose the team you are subbing for".
--
-- 3. Only one version of the function exists:
--      select p.oid::regprocedure from pg_proc p
--      join pg_namespace n on n.oid = p.pronamespace
--      where n.nspname='public' and p.proname='sign_waiver_open';
--    Expect exactly one row, the 8-argument one.
