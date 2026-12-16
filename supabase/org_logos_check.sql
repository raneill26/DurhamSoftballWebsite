-- Run AFTER org_logos.sql, on its own. Kept in a separate file because the SQL
-- editor runs a script as one transaction, so a check that errors would roll
-- the migration back with it.

-- Every team in the live softball season, and where its crest comes from.
-- "partner" is the normal answer. "none" means that partner has no logo in the
-- database yet: open the Partners tab and upload one.
select t.season_id,
       t.league,
       t.name,
       coalesce(t.org_id, '(not a charity)') as partner,
       case
         when t.logo_url is not null then 'team override'
         when o.logo_url is not null then 'partner'
         else 'none'
       end as logo_from,
       coalesce(t.logo_url, o.logo_url, '-') as resolved
from teams t
left join organizations o on o.id = t.org_id
join seasons s on s.id = t.season_id and s.is_current and s.sport = 'softball'
order by t.league, t.name;

-- Summary. teams_without_partner should be 0 for softball. If it is not, those
-- teams were typed by hand rather than added from the Partners list, and need
-- their own logo uploaded on the Seasons tab.
select count(*)                                             as teams,
       count(*) filter (where t.org_id is null)             as teams_without_partner,
       count(*) filter (where coalesce(t.logo_url, o.logo_url) is null) as teams_without_logo
from teams t
left join organizations o on o.id = t.org_id
join seasons s on s.id = t.season_id and s.is_current and s.sport = 'softball';

-- Partners with no logo at all. Each one shows a letter tile until a file is
-- uploaded on the Partners tab.
select id, name, status
from organizations
where logo_url is null
order by name;
