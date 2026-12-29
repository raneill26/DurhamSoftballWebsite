-- ============================================================================
-- Fix: attendance still cannot be saved, now on game_id
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Run AFTER golive_06_attendance_conflict.sql.
--
-- THE ERROR
--   null value in column "game_id" of relation "attendance" violates
--   not-null constraint
--
-- THE CAUSE
-- attendance.game_id is the OLD integer key, from before games had UUIDs. It
-- is declared NOT NULL, and mark_attendance fills it with:
--
--   (select legacy_id from games where id = p_game)
--
-- legacy_id only exists on games imported from the previous site. Every game
-- the schedule generator creates has legacy_id NULL, so that select returns
-- NULL and the not-null constraint rejects the row.
--
-- In other words attendance could only ever be saved against imported games,
-- never against a schedule generated here. The 2027 season is entirely
-- generated, so attendance could not be saved at all.
--
-- THE FIX
-- game_id becomes nullable. It is a legacy column kept for continuity with
-- old imported rows; game_uuid is the real key and already carries the
-- uniqueness via attendance_game_uuid_player_idx.
--
-- The old unique(game_id, player_id) also goes. With game_id null on every
-- new row it protects nothing, because Postgres treats NULLs as distinct, so
-- it would happily allow the same player twice on the same game. The partial
-- unique index on game_uuid is what actually prevents that.
-- ============================================================================

alter table attendance alter column game_id drop not null;

-- Drop the old composite unique by looking it up, since its generated name is
-- not guaranteed to be attendance_game_id_player_id_key on every database.
do $$
declare r record;
begin
  for r in
    select con.conname
    from pg_constraint con
    join pg_class rel on rel.oid = con.conrelid
    join pg_namespace n on n.oid = rel.relnamespace
    where n.nspname = 'public'
      and rel.relname = 'attendance'
      and con.contype = 'u'
      -- attname is Postgres's `name` type, so array_agg gives name[], which
      -- has no equality operator against text[]. Cast each element.
      and (
        select array_agg(att.attname::text order by att.attname::text)
        from unnest(con.conkey) k
        join pg_attribute att on att.attrelid = con.conrelid and att.attnum = k
      ) = array['game_id','player_id']::text[]
  loop
    execute format('alter table attendance drop constraint %I', r.conname);
    raise notice 'Dropped legacy unique constraint %', r.conname;
  end loop;
end $$;

-- Belt and braces: the real uniqueness, in case P2 did not run or was partial.
create unique index if not exists attendance_game_uuid_player_idx
  on attendance (game_uuid, player_id) where game_uuid is not null;

-- game_uuid is what everything uses now, so anything without one is a row
-- from before the migration and cannot be matched to a game anyway.
create index if not exists attendance_game_uuid_team_idx
  on attendance (game_uuid, team_id);

notify pgrst, 'reload schema';


-- ============================================================================
-- Checks. Run separately.
-- ============================================================================
-- 1. game_id is nullable and the legacy unique is gone:
--      select column_name, is_nullable from information_schema.columns
--      where table_name = 'attendance' and column_name in ('game_id','game_uuid');
--
--      select conname from pg_constraint con
--      join pg_class rel on rel.oid = con.conrelid
--      where rel.relname = 'attendance' and con.contype = 'u';
--    Expect game_id YES, game_uuid YES, and no unique constraint left
--    (the uniqueness is an index now, which the next query shows).
--
-- 2. The index that does the real work:
--      select indexname from pg_indexes where tablename = 'attendance';
--    attendance_game_uuid_player_idx must be there.
--
-- 3. Now mark somebody IN on the team page, then:
--      select p.full_name, a.status, a.game_id, a.game_uuid, a.updated_at
--      from attendance a join players p on p.id = a.player_id
--      order by a.updated_at desc limit 5;
--    game_id null is correct for a generated game. game_uuid must be set.
--
-- 4. Marking twice updates rather than duplicating:
--      select game_uuid, player_id, count(*) from attendance
--      where game_uuid is not null group by 1,2 having count(*) > 1;
--    Expect no rows.
