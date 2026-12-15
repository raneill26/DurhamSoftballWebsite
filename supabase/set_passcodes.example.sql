-- TEMPLATE ONLY. Never put real passcodes in a tracked file.
--
-- The previous version of this file held the live admin and captain codes and
-- was published by GitHub Pages at
--   /supabase/set_passcodes.sql
-- so every one of them was readable by anyone on the internet.
--
-- How to use this safely:
--   1. cp set_passcodes.example.sql set_passcodes.local.sql
--   2. Fill in real values there. *.local.sql is gitignored.
--   3. Paste it into the Supabase SQL editor.
--   4. Keep your copy in a password manager, not in the repo.
--
-- Generate codes that are actually hard to guess. The old generator used one
-- of 28 words plus four digits, about 18 bits, which is weak enough to be
-- guessed offline. These are 128-bit:
--
--   python3 -c "import secrets; print(secrets.token_urlsafe(16))"
--
-- Run it once per team plus once for the admin.

select set_admin_passcode('REPLACE-WITH-A-LONG-RANDOM-STRING');

select set_team_passcode('alp416', 'REPLACE');   -- American Legion Post 416
select set_team_passcode('aps',    'REPLACE');   -- Animal Protection Society of Durham
select set_team_passcode('bike',   'REPLACE');   -- Bike Durham
select set_team_passcode('book',   'REPLACE');   -- BookHarvest
select set_team_passcode('bcll',   'REPLACE');   -- Bull City Little League
select set_team_passcode('bcw',    'REPLACE');   -- Bull City Woodshop
select set_team_passcode('gotr',   'REPLACE');   -- Girls on the Run of the Triangle
select set_team_passcode('hope',   'REPLACE');   -- Hope Animal Rescue
select set_team_passcode('hfnh',   'REPLACE');   -- Housing for New Hope
select set_team_passcode('josh',   'REPLACE');   -- Josh's Hope
select set_team_passcode('kdb',    'REPLACE');   -- Keep Durham Beautiful
select set_team_passcode('mow',    'REPLACE');   -- Meals on Wheels of Durham
select set_team_passcode('mlt',    'REPLACE');   -- Miracle League of the Triangle
select set_team_passcode('nccadv', 'REPLACE');   -- NC Coalition Against Domestic Violence
select set_team_passcode('ncfff',  'REPLACE');   -- NC Fallen Firefighters Foundation
select set_team_passcode('porch',  'REPLACE');   -- PORCH-Durham
select set_team_passcode('spa',    'REPLACE');   -- Senior PharmAssist
select set_team_passcode('sdll',   'REPLACE');   -- South Durham Little League
select set_team_passcode('umd',    'REPLACE');   -- Urban Ministries of Durham
select set_team_passcode('v2v',    'REPLACE');   -- Vets To Vets United

-- Confirm every team ended up with a hash.
select (select passcode_hash is not null from admin_settings) as admin_set,
       count(*) filter (where passcode_hash is not null) as teams_with_passcode,
       count(*) as teams_total
from teams;
