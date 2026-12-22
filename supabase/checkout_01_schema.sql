-- ============================================================================
-- Group registration and server-side pricing
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Requires schema.sql, sport_separation.sql, org_logos.sql and
-- SECURITY_P1_registration.sql to have been run already.
--
-- WHY THIS EXISTS
-- The WooCommerce product took $85 a player, with coupon codes for group
-- discounts, and then asked the payer to fill in a Google Sheet with their
-- teammates' names. The Sheet exists because Stripe knew how many people were
-- paid for and the league did not know who they were.
--
-- Here the league's own database holds the people, and Stripe only holds the
-- money. One person enters their group, every member becomes a real player
-- row, and the price is computed from the group size.
--
-- PRICING IS SERVER SIDE, ALWAYS
-- The browser can ask what a group of 8 costs (group_quote), but it never
-- tells the server what to charge. The Edge Function recomputes the total
-- from these same tiers before it creates the Stripe session. A page that
-- posts its own price is a page that can post $0.
--
-- WAIVERS
-- The payer signs their own waiver in the form. Teammates do NOT get signed
-- for: under ESIGN and UETA a signature has to be the signer's own act, and
-- a waiver the organiser clicked through for someone else is worth nothing if
-- anyone is ever hurt. Teammates are created with waiver_pending and sign for
-- themselves from a link, which is what the Woo flow did by emailing the form.
-- ============================================================================

-- ------------------------------------------------------------ 1. price tiers
-- Per season, so rolling over a season can change the price without a code
-- push and without rewriting history. Last summer's published numbers are
-- seeded below for 2027-spring.
create table if not exists pricing_tiers (
  id           uuid primary key default gen_random_uuid(),
  season_id    text not null references seasons(id) on delete cascade,
  min_players  integer not null,
  max_players  integer,                      -- null means no upper bound
  price_cents  integer not null,             -- per player
  label        text not null,
  sort_order   integer not null default 0,
  check (min_players >= 1),
  check (max_players is null or max_players >= min_players),
  check (price_cents >= 0)
);

create index if not exists pricing_tiers_season_idx on pricing_tiers(season_id, min_players);

-- A season must not have two tiers covering the same group size, or the price
-- would depend on row order. Enforced below in assert_tiers_sane().

-- ------------------------------------------------------------ 2. groups
create table if not exists registration_groups (
  id              uuid primary key default gen_random_uuid(),
  season_id       text not null references seasons(id) on delete cascade,
  payer_name      text not null,
  payer_email     text not null,
  size            integer not null check (size >= 1),
  price_cents     integer not null,          -- per player, frozen at creation
  total_cents     integer not null,          -- what Stripe was asked for
  tier_label      text,
  status          text not null default 'pending'
                  check (status in ('pending','paid','refunded','cancelled')),
  provider        text,
  provider_ref    text,                      -- Stripe checkout session id
  paid_at         timestamptz,
  created_at      timestamptz not null default now()
);

create index if not exists registration_groups_season_idx on registration_groups(season_id);
create index if not exists registration_groups_ref_idx on registration_groups(provider_ref);

-- ------------------------------------------------------------ 3. player cols
alter table players add column if not exists group_id uuid
  references registration_groups(id) on delete set null;
alter table players add column if not exists gender text;
alter table players add column if not exists backup_team_id text
  references teams(id) on delete set null;
alter table players add column if not exists shirt_size text;
-- Set when a player was entered by somebody else and still owes a signature.
alter table players add column if not exists waiver_pending boolean not null default false;
-- Opaque token for the "sign your waiver" link. Null once signed.
alter table players add column if not exists waiver_token uuid;

create index if not exists players_group_idx on players(group_id);
create unique index if not exists players_waiver_token_idx
  on players(waiver_token) where waiver_token is not null;

-- ------------------------------------------------------------ 4. seed tiers
-- Last published season's numbers, applied to whichever softball season is
-- live. $85 base, 4% / 8% / 15% off per player. Rounded to the cent the same
-- way the shop page showed them.
do $$
declare v_season text;
begin
  select id into v_season from seasons where is_current and sport = 'softball' limit 1;
  if v_season is null then
    raise notice 'No live softball season, skipping tier seed. Add tiers on the admin.';
    return;
  end if;
  if exists (select 1 from pricing_tiers where season_id = v_season) then
    raise notice 'Season % already has tiers, leaving them alone.', v_season;
    return;
  end if;

  insert into pricing_tiers (season_id, min_players, max_players, price_cents, label, sort_order)
  values (v_season,  1,  1,  8500, 'Individual',            0),
         (v_season,  2,  5,  8160, 'Small group (2-5)',     1),
         (v_season,  6, 15,  7820, 'Large group (6-15)',    2),
         (v_season, 16, null, 7225, 'Full team (16+)',      3);
end $$;

-- ------------------------------------------------------------ 5. tier lookup
-- One place that decides a price. Everything else calls this.
create or replace function price_for_size(p_season text, p_size integer)
returns table (price_cents integer, label text)
language sql stable security definer set search_path = public, extensions as $$
  select t.price_cents, t.label
  from pricing_tiers t
  where t.season_id = p_season
    and p_size >= t.min_players
    and (t.max_players is null or p_size <= t.max_players)
  order by t.min_players desc
  limit 1;
$$;

-- Public quote, so the form can show a running total. Advisory only: it is
-- recomputed before anybody is charged.
create or replace function group_quote(p_sport text, p_size integer)
returns table (size integer, price_cents integer, total_cents integer,
               label text, season_id text)
language plpgsql stable security definer set search_path = public, extensions as $$
declare v_season text; v_price integer; v_label text;
begin
  if p_size is null or p_size < 1 or p_size > 40 then
    raise exception 'group size must be between 1 and 40';
  end if;
  select s.id into v_season from seasons s
   where s.is_current and s.sport = coalesce(p_sport,'softball') limit 1;
  if v_season is null then raise exception 'no season is open'; end if;

  select p.price_cents, p.label into v_price, v_label
    from price_for_size(v_season, p_size) p;
  if v_price is null then
    raise exception 'no price is set for a group of %', p_size;
  end if;

  return query select p_size, v_price, v_price * p_size, v_label, v_season;
end; $$;

-- ------------------------------------------------------------ 6. sanity
-- Overlapping tiers would make the price depend on row order. Run this after
-- editing tiers; it raises rather than returning a row you might not read.
create or replace function assert_tiers_sane(p_season text)
returns text language plpgsql stable security definer
set search_path = public, extensions as $$
declare v_bad integer; v_gap integer;
begin
  select count(*) into v_bad
  from pricing_tiers a join pricing_tiers b
    on a.season_id = b.season_id and a.id <> b.id
   and a.min_players <= coalesce(b.max_players, 2147483647)
   and coalesce(a.max_players, 2147483647) >= b.min_players
  where a.season_id = p_season;
  if v_bad > 0 then raise exception 'tiers overlap for season %', p_season; end if;

  select count(*) into v_gap from generate_series(1, 40) g
   where not exists (
     select 1 from pricing_tiers t
      where t.season_id = p_season and g >= t.min_players
        and (t.max_players is null or g <= t.max_players));
  if v_gap > 0 then
    raise exception '% group sizes between 1 and 40 have no price in season %', v_gap, p_season;
  end if;

  return 'tiers ok for ' || p_season;
end; $$;

-- ------------------------------------------------------------ 7. grants
revoke all on function price_for_size(text, integer) from public, anon, authenticated;
revoke all on function group_quote(text, integer) from public, anon, authenticated;
revoke all on function assert_tiers_sane(text) from public, anon, authenticated;

-- price_for_size stays internal: it is called by other functions, never by a
-- browser, so a visitor cannot probe another season's pricing.
grant execute on function group_quote(text, integer) to anon;

alter table pricing_tiers enable row level security;
alter table registration_groups enable row level security;

notify pgrst, 'reload schema';

-- Checks live in checkout_04_check.sql so a failing one cannot roll this back.
