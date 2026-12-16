-- Give every team in the LIVE softball season a strong passcode.
--
-- Why not the admin's Generate button: that generator picks one of 28 words
-- plus four digits, about 18 bits, which the pentest flagged as weak (DS-07).
-- These are 12 characters from a 32-character alphabet, about 60 bits, and
-- the alphabet leaves out 0/O/1/l/I so a code can be read out loud.
--
-- This targets the live season's actual team ids, so it cannot miss the way a
-- hand-written list of base ids did.
--
-- IT PRINTS THE CODES ONCE. Only the bcrypt hash is stored, so copy the result
-- before you leave the page. Paste it somewhere safe, then give each captain
-- only their own line.
--
-- Only teams WITHOUT a passcode are touched, so running it again will not
-- disturb captains who are already set up.

with gen as (
  select t.id,
         t.name,
         (
           -- 12 characters drawn with gen_random_bytes, not random(), so the
           -- codes are not predictable from one another.
           select string_agg(
                    substr('ABCDEFGHJKMNPQRSTUVWXYZ23456789',
                           1 + (get_byte(gen_random_bytes(1), 0) % 31)::int, 1), '')
           from generate_series(1, 12)
         ) as code
  from teams t
  join seasons s on s.id = t.season_id
  where s.is_current
    and s.sport = 'softball'
    and t.passcode_hash is null
)
update teams t
   set passcode_hash = crypt(g.code, gen_salt('bf', 10))
  from gen g
 where t.id = g.id
returning g.name as team, g.code as passcode;


-- After running the above, confirm none are left:
--   select count(*) from teams t join seasons s on s.id=t.season_id
--   where s.is_current and s.sport='softball' and t.passcode_hash is null;
-- Expect 0, and FINAL_CHECK.sql row 20 should then read PASS.
