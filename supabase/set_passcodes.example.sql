-- TEMPLATE ONLY.
--
-- Run it once per team plus once for the admin.

select set_admin_passcode('REPLACE-WITH-A-LONG-RANDOM-STRING');

select set_team_passcode('alp416', 'TEMPLATE');   -- American Legion Post 416
select set_team_passcode('aps',    'TEMPLATE');   -- Animal Protection Society of Durham
select set_team_passcode('bike',   'TEMPLATE');   -- Bike Durham
select set_team_passcode('book',   'TEMPLATE');   -- BookHarvest
select set_team_passcode('bcll',   'TEMPLATE');   -- Bull City Little League
select set_team_passcode('bcw',    'TEMPLATE');   -- Bull City Woodshop
select set_team_passcode('gotr',   'TEMPLATE');   -- Girls on the Run of the Triangle
select set_team_passcode('hope',   'TEMPLATE');   -- Hope Animal Rescue
select set_team_passcode('hfnh',   'TEMPLATE');   -- Housing for New Hope
select set_team_passcode('josh',   'TEMPLATE');   -- Josh's Hope
select set_team_passcode('kdb',    'TEMPLATE');   -- Keep Durham Beautiful
select set_team_passcode('mow',    'TEMPLATE');   -- Meals on Wheels of Durham
select set_team_passcode('mlt',    'TEMPLATE');   -- Miracle League of the Triangle
select set_team_passcode('nccadv', 'TEMPLATE');   -- NC Coalition Against Domestic Violence
select set_team_passcode('ncfff',  'TEMPLATE');   -- NC Fallen Firefighters Foundation
select set_team_passcode('porch',  'TEMPLATE');   -- PORCH-Durham
select set_team_passcode('spa',    'TEMPLATE');   -- Senior PharmAssist
select set_team_passcode('sdll',   'TEMPLATE');   -- South Durham Little League
select set_team_passcode('umd',    'TEMPLATE');   -- Urban Ministries of Durham
select set_team_passcode('v2v',    'TEMPLATE');   -- Vets To Vets United

-- Confirm every team ended up with a hash.
select (select passcode_hash is not null from admin_settings) as admin_set,
       count(*) filter (where passcode_hash is not null) as teams_with_passcode,
       count(*) as teams_total
from teams;
