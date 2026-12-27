-- ============================================================================
-- Partner descriptions
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Edit any of these afterwards on the admin Partners tab; this file is just
-- the starting point.
--
-- WHERE THE WORDS COME FROM
-- Nothing here is invented. Every description is built from what the league
-- already published about that partner:
--
--   * durhamsoftball.com/sponsor-organizations  one verified line per partner
--   * the partner's own team page on that site, where one exists, which in
--     most cases was copy the charity supplied itself
--
-- That matters because these are real organizations. Writing a plausible but
-- wrong mission statement for a charity on their own partner page would be
-- worse than leaving it blank.
--
-- TreesDurham and Durham Bulls Youth Athletic League are drawn from fuller
-- copy those organizations supplied, cut to the same length as the rest.
--
-- Bull City Little League is the thinnest of the set. See the note above it:
-- an age range would have been borrowed from a different league.
--
-- $$ quoting throughout, so apostrophes in names like Josh's Hope and
-- possessives like Durham's need no escaping.
-- ============================================================================

-- ---------------------------------------------------------------- A League
update organizations set blurb = $$As the only veterans' service organization located in Research Triangle Park, American Legion Post 416 champions veterans and military members, supports military families, and works to meet the needs of the South Durham and Northwest Wake community. The post promotes patriotism and advocates for veterans and active-duty personnel alike.$$ where id = 'alp416';

update organizations set blurb = $$Bike Durham works through events, advocacy and education to help people walk, bike and ride transit more often, so that safe, affordable and sustainable transportation is available to everyone regardless of who they are or where they live. They help Durham Public Schools teach children safe riding skills, and graduates of their adult and teen riding course who need a bike receive a professionally refurbished one along with a helmet, lights and a lock.$$ where id = 'bike';

update organizations set blurb = $$Books for every child. Support for every parent. Literacy for every community. Since 2011 Book Harvest has put more than 2.4 million books into the hands of North Carolina families, working from the belief that literacy starts at birth, in the home, powered by parents. Their programs fill over 100 book hubs across Durham, stock laundromats with books, equip students for summer reading, and send children home with new favorites to keep.$$ where id = 'book';

-- Written to match South Durham Little League, which is how the league
-- describes them. The age range is deliberately left out: 4 to 14 is South
-- Durham's published range, not confirmed as Bull City's.
update organizations set blurb = $$Bull City Little League provides baseball and softball for children in Durham, giving kids across the city a place to learn the game and a team to play it with.$$ where id = 'bcll';

update organizations set blurb = $$Girls on the Run of the Triangle positively impacts young girls' lives through a program that pairs physical activity with lessons in confidence, health and character.$$ where id = 'gotr';

update organizations set blurb = $$Housing for New Hope works to prevent and end homelessness in Durham, helping neighbors find and keep a place to live.$$ where id = 'hfnh';

update organizations set blurb = $$Keep Durham Beautiful builds environmentally just, resilient and beautiful outdoor spaces in cooperation with Durham communities, working from the vision that everyone in Durham has access to clean, green space. An affiliate of Keep America Beautiful, they partner with the City and County on volunteer days, tool lending, education and litter prevention. Their Litter Kits in Schools program puts a permanent, fully stocked cleanup kit and a curriculum guide into Durham public schools.$$ where id = 'kdb';

update organizations set blurb = $$Meals on Wheels of Durham enhances the quality of life for seniors and people with disabilities, delivering meals to neighbors who cannot easily leave home.$$ where id = 'mow';

update organizations set blurb = $$The North Carolina Fallen Firefighters Foundation leads the effort to remember the state's fallen firefighters and to support the families they left behind.$$ where id = 'ncfff';

update organizations set blurb = $$South Durham Little League provides baseball for children between the ages of 4 and 14.$$ where id = 'sdll';

-- ---------------------------------------------------------------- B League
update organizations set blurb = $$The Animal Protection Society of Durham feeds, shelters and provides medical attention to neglected animals, caring for roughly 4,000 of them a year and working to find each one a home.$$ where id = 'aps';

update organizations set blurb = $$Bull City Woodshop provides education and skills training to young woodworkers, opening up a craft and a trade to people who would not otherwise have access to either.$$ where id = 'bcw';

update organizations set blurb = $$Hope Animal Rescue is committed to improving the lives of abandoned animals in North Carolina, taking them in and finding them permanent homes.$$ where id = 'hope';

update organizations set blurb = $$Josh's Hope serves people aged 18 to 35 who live with mental health conditions or who struggle with a substance use disorder, supporting them through a stretch of life where that support is often hardest to find.$$ where id = 'josh';

update organizations set blurb = $$The Miracle League of the Triangle creates positive experiences through baseball for children and adults with special needs, so that the game is open to players who are shut out of it everywhere else.$$ where id = 'mlt';

update organizations set blurb = $$The North Carolina Coalition Against Domestic Violence leads the state's movement to end domestic violence and to strengthen the work done alongside survivors.$$ where id = 'nccadv';

update organizations set blurb = $$PORCH-Durham runs neighborhood food drives that get food to the children who most need it.$$ where id = 'porch';

update organizations set blurb = $$Senior PharmAssist helps older adults in Durham obtain and better manage the medications they need, alongside health education tailored to each person.$$ where id = 'spa';

update organizations set blurb = $$Urban Ministries of Durham works to end homelessness and fight poverty by offering food, shelter and a future to neighbors in need.$$ where id = 'umd';

update organizations set blurb = $$Vets to Vets United significantly improves veterans' lives through companionship and peer support, pairing veterans with others who understand what they have been through.$$ where id = 'v2v';

-- ------------------------------------------------- partners without a team
update organizations set blurb = $$Crayons2Calculators provides Durham teachers with the supplies their classrooms need, so that what a child can learn does not depend on what their teacher can afford to buy.$$ where id = 'c2c';

update organizations set blurb = $$The Durham Bulls Youth Athletic League has run free youth sports in Durham for over 30 years, including a baseball league for ages 6 to 12 and soccer and basketball with local schools. Keeping every program free for families is the point.$$ where id = 'dbyal';

update organizations set blurb = $$Families Moving Forward provides families with children a stable, safe and loving environment, and the support to move from homelessness into housing of their own.$$ where id = 'fmf';

update organizations set blurb = $$Play NC is the 501(c)(3) that runs this league. It hosts sports and games for charity across Durham, from softball and wiffle ball to cornhole, golf and tennis, and routes the proceeds into the donation pool that the teams play for.$$ where id = 'plaync';

update organizations set blurb = $$Preservation Durham protects the city's culturally diverse history, heritage and historic assets, so that what makes Durham recognizable is still here in fifty years.$$ where id = 'presdur';

update organizations set blurb = $$SwingPals builds a foundation of health and strong character in children facing adversity, using golf and mentorship as the way in.$$ where id = 'swing';

-- ------------------------------------------------------------ past partners
update organizations set blurb = $$Central Piedmont Community Action assists low-income families and individuals across the region, including the working poor.$$ where id = 'cpcanc';

update organizations set blurb = $$Don't Waste Durham creates solutions that prevent trash at its source, rather than dealing with it after the fact.$$ where id = 'dwd';

update organizations set blurb = $$TreesDurham works to maintain a 50% tree canopy across Durham City and County, and to make that canopy a socially just and sustainable one, through tree plantings, education and advocacy for tree friendly policy.$$ where id = 'treesd';

-- ------------------------------------------------------------------- check
-- Anyone still without a description, and how long each one runs.
select id, name, status,
       case when blurb is null then 'MISSING' else length(blurb)::text || ' chars' end as blurb
from organizations
order by case when blurb is null then 0 else 1 end, sort_order, name;
