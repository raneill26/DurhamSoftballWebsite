/* ==========================================================================
   Durham Softball - League data
   All 80 games of the 2026 Summer season are real, transcribed from the
   official 2026 Summer Calendar (which lists "Home vs. Away").
   Validated: 8 game days x 10 games, no team/time collisions,
   every team 4 home / 4 away, no cross-league matchups.
   ========================================================================== */
(function (global) {
  'use strict';

  var CDN = 'assets/logos/';
  var CDN2 = 'assets/Photos/';
  var CHARITY_IMG = 'assets/charities/'; 

  /* ---------- Teams ----------
     The logo paths below are an OFFLINE FALLBACK only. The live crest comes
     from the database and is resolved server side, in this order:
       1. teams.logo_url          a logo set for one season only
       2. organizations.logo_url  the partner's logo, uploaded on the admin
                                  Partners tab, which is what every page shows
       3. the path here           only when the database cannot be reached
     Editing a logo below changes nothing on the live site. Upload it in the
     admin instead: Partners tab, or the Seasons tab team list, which writes to
     the same partner record. */
  var TEAMS = [
    { id:'alp416', name:'American Legion Post 416',        short:'Am. Legion 416',   league:'A', logo:CDN+'ALP416.jpg',    url:'', site:'https://al416nc.wixsite.com/al416nc', cause:'Veteran services & military families',
      blurb:'As the only veterans’ service organization located in Research Triangle Park, American Legion Post 416 relentlessly champions veterans and military members, supports military families, and works hard to meet the unique needs of our community in the South Durham County / Northwest Wake County, North Carolina area.' },
    { id:'bike',   name:'Bike Durham',                     short:'Bike Durham',      league:'A', logo:CDN+'bike.jpg',      url:'', cause:'Safe streets & transit advocacy' },
    { id:'book',   name:'BookHarvest',                     short:'BookHarvest',      league:'A', logo:CDN+'BookHarvest.jpg',url:'', cause:'Books & literacy for every child' },
    { id:'bcll',   name:'Bull City Little League',         short:'Bull City LL',     league:'A', logo:CDN+'bcll.jpg',      url:'', cause:'Youth baseball in Durham' },
    { id:'gotr',   name:'Girls on the Run of the Triangle',short:'Girls on the Run', league:'A', logo:CDN+'GOTR.jpg',      url:'', cause:'Confidence & health for girls' },
    { id:'hfnh',   name:'Housing for New Hope',            short:'Housing New Hope', league:'A', logo:CDN+'HFNH.jpg',      url:'', cause:'Ending homelessness in Durham' },
    { id:'kdb',    name:'Keep Durham Beautiful',           short:'Keep Durham Btfl', league:'A', logo:CDN+'KDB.jpg',       url:'', cause:'Litter cleanup & greening' },
    { id:'mow',    name:'Meals on Wheels of Durham',       short:'Meals on Wheels',  league:'A', logo:CDN+'Meals.jpg',     url:'', cause:'Meals for homebound neighbors' },
    { id:'ncfff',  name:'NC Fallen Firefighters Foundation',short:'NC Fallen FF',    league:'A', logo:CDN+'NCFFF.jpg',     url:'', cause:'Support for firefighter families' },
    { id:'sdll',   name:'South Durham Little League',      short:'South Durham LL',  league:'A', logo:CDN+'SDLL.jpg',      url:'', site:'https://tshq.bluesombrero.com/sdllnc', cause:'Youth baseball, ages 4-16' },

    { id:'aps',    name:'Animal Protection Society of Durham', short:'APS of Durham', league:'B', logo:CDN+'APS.jpg',       url:'', site:'https://www.apsofdurham.org/', cause:'Shelter & care for ~4,000 animals a year' },
    { id:'bcw',    name:'Bull City Woodshop',              short:'BC Woodshop',      league:'B', logo:CDN+'BCW.jpg',       url:'', cause:'Woodworking education & access' },
    { id:'hope',   name:'Hope Animal Rescue',              short:'Hope Animal',      league:'B', logo:CDN+'HAR.jpg',       url:'', cause:'Rescue & rehoming' },
    { id:'josh',   name:'Josh’s Hope',                     short:'Josh’s Hope',      league:'B', logo:CDN+'JoshsHope.jpg', url:'', cause:'Young adult mental health' },
    { id:'mlt',    name:'Miracle League of the Triangle',  short:'Miracle League',   league:'B', logo:CDN+'Miracle.jpg',   url:'', site:'https://www.mltriangle.com/', cause:'Baseball for children with special needs' },
    { id:'nccadv', name:'NC Coalition Against Domestic Violence', short:'NCCADV',    league:'B', logo:CDN+'NCCADV.jpg',    url:'', cause:'Survivor advocacy statewide' },
    { id:'porch',  name:'PORCH-Durham',                    short:'PORCH-Durham',     league:'B', logo:CDN+'PORCH.jpg',     url:'', cause:'Hunger relief food drives' },
    { id:'spa',    name:'Senior PharmAssist',              short:'Senior PharmAsst', league:'B', logo:CDN+'Pharm.jpg',     url:'', cause:'Medication help for seniors' },
    { id:'umd',    name:'Urban Ministries of Durham',      short:'Urban Ministries', league:'B', logo:CDN+'UMD.jpg',       url:'', cause:'Food, shelter & clothing' },
    { id:'v2v',    name:'Vets To Vets United',             short:'Vets to Vets',     league:'B', logo:CDN+'V2V.jpg',       url:'', cause:'Veteran peer support' }
  ];

  var byId = {};
  TEAMS.forEach(function (t) { byId[t.id] = t; });


  /* ---------- Partner charities without an active team ----------
     These organizations are still partnered with Durham Softball, they just
     do not have a team fielded this season. They appear on the charities page
     with a "Partner" tag instead of an A or B League tag, and they are NOT
     offered on the registration team dropdown.
     status: 'partner' = current partner, no team this season
             'former'  = past partner
     Sourced from the league's current Non-Profit Partners menu. */
  var PARTNERS = [
    { id:'c2c',    name:'Crayons2Calculators',                 status:'partner', logo:CDN+'C2C.jpg', url:'', cause:'School supplies for classrooms' },
    { id:'dbyal',  name:'Durham Bulls Youth Athletic League',   status:'partner', logo:CDN+'DBYAL.jpg',                                                        url:'', cause:'Youth athletics in Durham' },
    { id:'fmf',    name:'Families Moving Forward',              status:'partner', logo:CDN+'FMF.jpg', url:'', cause:'Housing for families' },
    { id:'plaync', name:'Play NC',                              status:'partner', logo:CDN+'PlayNC.jpg',              url:'', cause:'The non-profit that runs the league' },
    { id:'presdur',name:'Preservation Durham',                  status:'partner', logo:CDN+'PD.jpg',              url:'', cause:'Historic preservation' },
    { id:'swing',  name:'SwingPals',                            status:'partner', logo:CDN+'SwingPals.jpg',            url:'', cause:'Golf and mentorship for youth' },

    { id:'cpcanc', name:'Central Piedmont Community Action',    status:'former',  logo:CDN+'CPCAP.jpg', url:'', cause:'Community action agency' },
    { id:'dwd',    name:'Don\u2019t Waste Durham',                 status:'former',  logo:CDN+'DWD.jpg', url:'', cause:'Waste reduction' },
    { id:'treesd', name:'TreesDurham',                          status:'former',  logo:CDN+'Trees.jpg', url:'', cause:'Tree planting and canopy' }
  ];

  /* Every organization the charities page shows: active teams first, then
     partners without a team, then former partners. */
  /* Charity photos are opt-in. List an id here once you drop
     assets/charities/<id>.jpg in, and the spotlight will use it instead of
     the logo. Anything not listed falls back to the logo panel. */
  var CHARITY_PHOTOS = [];

  function photoFor(id){
    return CHARITY_PHOTOS.indexOf(id) > -1 ? CHARITY_IMG + id + '.jpg' : null;
  }

  function allOrgs(){
    if(DB_ORGS) return DB_ORGS.slice();
    return TEAMS.map(function(t){
      return { id:t.id, name:t.name, logo:t.logo, url:t.url, cause:t.cause, blurb:t.blurb,
               site:t.site, photo:photoFor(t.id),
               partnerStatus:'active', league:t.league, isTeam:true };
    }).concat(PARTNERS.map(function(p){
      return { id:p.id, name:p.name, logo:p.logo, url:p.url, cause:p.cause, blurb:p.blurb,
               site:p.site, photo:photoFor(p.id),
               partnerStatus: p.status === 'former' ? 'former' : 'inactive',
               league:null, isTeam:false };
    }));
  }

  /* When a database is connected its organizations replace the built-in list.
     Pages call DS.loadOrgs() and re-render if it resolves with rows. */
  var DB_ORGS = null;

  function applyOrgs(rows){
    if(!rows || !rows.length) return false;
    DB_ORGS = rows.map(function(r){
      /* No url any more: that was legacy_url, pointing at the WordPress site
         this one replaces. list_organizations stopped returning it.

         blurb is the short summary for cards and the homepage. profile is
         the full write-up on the partner's own page. */
      return { id:r.id, name:r.name, short:r.short_name || r.name, logo:r.logo_url || '',
               site:r.website || '', cause:r.cause || '',
               blurb:r.blurb || '', profile:r.profile || '', photo:photoFor(r.id),
               partnerStatus:r.status, league:r.league || null,
               isTeam: r.status === 'active' && !!r.league };
    });
    return true;
  }

  function loadOrgs(season){
    if(!global.DSAPI || !global.DSAPI.configured()) return Promise.resolve(false);
    return global.DSAPI.listOrgs(season).then(applyOrgs).catch(function(){ return false; });
  }

  function orgById(id){
    var m = allOrgs().filter(function(o){ return o.id === id; });
    return m.length ? m[0] : null;
  }

  /* Teams playing this season, from the database when available. */
  function activeTeams(){
    if(DB_ORGS) return DB_ORGS.filter(function(o){ return o.isTeam; });
    return teamList();
  }

  var STATUS_LABEL = {
    active:   'Active partner',
    inactive: 'Inactive partner',
    former:   'Past partner'
  };

  /* Playoff cut per league. A League sends its top 6, B League its top 2,
     to the end-of-season tournament: an eight-team bracket. */
  var PLAYOFF_CUT = { A: 6, B: 2 };

  /* ---------- Photos (from the league's own library) ---------- */
  /* Empty on purpose. The photo library lives in the database now: upload on
     the admin Photos tab and set a placement. These are only a fallback for
     when the database cannot be reached. */
  var PHOTOS = [];

  /* Photo seasons. Season tags above are inferred from the league's own file
     names and upload dates, so a few may need correcting. Add new seasons here
     and tag photos with the matching id. */
  var PHOTO_SEASONS = [
    { id:'2025-spring',  label:'Spring 2025' },
    { id:'2023-summer',  label:'Summer 2023' },
    { id:'sponsorships', label:'Sponsorships' }
  ];

  /* ---------- Champions ----------
     Only seasons we have a confirmed photo for are listed. Add past champions
     here as their check photos turn up: each needs season, team, and photo. */
  /* Empty on purpose. Champions are recorded on the admin Champions tab, which
     stores the season, the winning team and the check photo. Past seasons get
     added there as their photos turn up. */
  var CHAMPIONS = [];

  /* ---------- Season archive ----------
     2026 Summer is live in this site. Earlier seasons still live on the
     current WordPress site until their results are imported. */
  var SEASON_ARCHIVE = [
    { id:'2026-summer', label:'2026 Summer', live:true },
    { id:'2025-summer', label:'2025 Summer', live:false,
      standings:null,
      schedule:null },
    { id:'2025-spring', label:'2025 Spring', live:false,
      standings:null,
      schedule:null }
  ];

  var HERO_PHOTO = CDN2 + 'softball.jpg';

  /* ---------- Season config ----------
     label, id and opener are a FALLBACK. loadSeason() overwrites them from
     whichever season is marked Live in the admin. Anything that prints a
     season name must call loadSeason() and re-render, or it will still be
     announcing 2026 Summer long after the rollover. venue and xHandle are
     genuinely static and stay here. */
  var SEASON = {
    id: null,
    label: '2026 Summer',
    opener: '2026-08-16',
    published: false,
    venue: 'Pineywood Park',
    venueAddress: '400 E Woodcroft Pkwy, Durham, NC 27713',
    xHandle: 'PlayDurham'
  };

  function loadSeason(){
    if(!global.DSAPI || !global.DSAPI.configured() || !global.DSAPI.seasonInfo) {
      return Promise.resolve(false);
    }
    return global.DSAPI.seasonInfo().then(function(s){
      if(!s || !s.id) return false;
      SEASON.id     = s.id;
      SEASON.label  = s.label || s.id;
      /* starts_on is nullable on purpose: a season can exist before anybody
         knows when it opens, and the page says so rather than inventing one. */
      SEASON.opener = s.starts_on || null;
      /* Whether the schedule is published. Pages use this to decide whether
         the opening date is a promise or a working guess. A date entered
         while the season is still being planned is real to the admin and
         provisional to everyone else. */
      SEASON.published = !!s.schedule_published;
      return true;
    }).catch(function(){ return false; });
  }

  /* Resolve whatever id is in a URL to the team in the LIVE season.
     A link may carry a charity id ("aps") or a previous season's suffixed id
     ("aps-2026-summer"), because those links live in old emails, old pages and
     people's bookmarks. The captain signing in needs the current season's
     team, since that is the row holding this season's passcode and roster.
     Getting this wrong is why attendance sign-in was rejecting good codes. */
  function liveTeam(id){
    if(!id) return null;
    var list = teamList();
    var i;
    for(i=0;i<list.length;i++) if(list[i].id === id) return list[i];
    for(i=0;i<list.length;i++) if(list[i].orgId && list[i].orgId === id) return list[i];
    /* Last resort: strip any season suffix and match on the base id. */
    var base = String(id).replace(/-[^-]+-[^-]+$/, '');
    for(i=0;i<list.length;i++){
      var lb = String(list[i].id).replace(/-[^-]+-[^-]+$/, '');
      if(lb === base) return list[i];
    }
    return byId[id] || null;
  }

  /* Fixtures live in the database now. See supabase/seed_games.sql. */
  var GAMES = [];

  /* ---------- Build schedule from the flat game list ---------- */
  function fmtTime(t) {
    var p = t.split(':'), h = parseInt(p[0], 10), m = p[1];
    var ap = h >= 12 ? 'PM' : 'AM';
    var h12 = h % 12; if (h12 === 0) h12 = 12;
    return h12 + ':' + m + ' ' + ap;
  }

  function buildSchedule() {
    var byDate = {}, order = [];
    GAMES.forEach(function (g) {
      if (!byDate[g.d]) { byDate[g.d] = []; order.push(g.d); }
      byDate[g.d].push({
        id: 'g' + g.id,
        gameId: g.id,
        time: fmtTime(g.t),
        time24: g.t,
        date: g.d,
        home: g.h,
        away: g.a,
        league: byId[g.h].league,
        venue: SEASON.venue,
        placeholder: false
      });
    });
    order.sort();
    return order.map(function (d, i) {
      byDate[d].sort(function (a, b) { return a.time24 < b.time24 ? -1 : 1; });
      return { week: i + 1, date: d, games: byDate[d] };
    });
  }

  var SCHEDULE = buildSchedule();   // empty until loadSchedule() runs

  /* The season's teams, once the database has answered. Null until then.

     This REPLACES the built-in list rather than adding to it. An earlier
     version pushed each row into TEAMS, which looked fine on the season whose
     ids match data.js and doubled every team on a rolled-over season: the
     hardcoded 'alp416' stayed in the array and 'alp416-2027-spring' was added
     alongside it, so the standings listed all 20 charities twice. */
  var DB_TEAMS = null;

  /* What every list should iterate. The hardcoded TEAMS is a fallback for
     when the database cannot be reached, never something to merge with. */
  function teamList(){ return DB_TEAMS || TEAMS; }

  function loadTeams(season){
    if(!global.DSAPI || !global.DSAPI.configured() || !global.DSAPI.teams) {
      return Promise.resolve(false);
    }
    return global.DSAPI.teams(season).then(function(rows){
      if(!rows || !rows.length) return false;
      DB_TEAMS = rows.map(function(r){
        /* On a copied season the id gained a suffix, so fall back to the base
           id for the things the database does not carry: short name, cause,
           website. The crest is NOT taken from here. public_teams already
           resolved it to the season override or the partner's logo. */
        var base = byId[r.id] || byId[r.id.replace(/-[^-]+-[^-]+$/, '')] || {};
        var t = { id:r.id, name:r.name || base.name, short:base.short || r.name,
                  league:r.league || base.league, logo:r.logo_url || base.logo,
                  url:base.url, cause:base.cause, blurb:base.blurb, site:base.site,
                  orgId:r.org_id || null };
        /* Register for lookup by id. The schedule and the attendance pages
           resolve a game's home_team against this, and those ids are the
           suffixed ones. Safe to add: byId is a lookup, not a list. */
        byId[t.id] = t;
        return t;
      });
      return true;
    }).catch(function(){ return false; });
  }

  function loadSchedule(season){
    if(!global.DSAPI || !global.DSAPI.configured()) return Promise.resolve(false);
    /* Teams first: the schedule and standings render team names and crests,
       so the merge has to be in place before they draw. */
    return loadTeams(season).then(function(){
    return global.DSAPI.listGames(season).then(function(rows){
      if(!rows) return false;
      var byDate={}, order=[];
      RESULTS = {};
      rows.forEach(function(r){
        if(!byDate[r.game_date]){ byDate[r.game_date]=[]; order.push(r.game_date); }
        var h=parseInt(r.game_time.slice(0,2),10), m=r.game_time.slice(3,5);
        var ap=h>=12?'PM':'AM', h12=h%12||12;
        var g={ id:r.id, gameId:r.legacy_id, time:h12+':'+m+' '+ap, time24:r.game_time,
                date:r.game_date, home:r.home_team, away:r.away_team,
                league:r.league, venue:r.venue||SEASON.venue, status:r.status };
        // A rainout is 0-0 in the database but must never count as a tie,
        // so it is deliberately left out of the results used for standings.
        if(r.home_score!=null && r.away_score!=null && r.status!=='rainout'){
          RESULTS[g.id]={ home:r.home_score, away:r.away_score };
        }
        byDate[r.game_date].push(g);
      });
      order.sort();
      SCHEDULE = order.map(function(d,i){
        byDate[d].sort(function(a,b){ return a.time24 < b.time24 ? -1 : 1; });
        return { week:i+1, date:d, games:byDate[d] };
      });
      return true;
    }).catch(function(){ return false; });
    });
  }

  function teamGames(teamId) {
    var out = [];
    SCHEDULE.forEach(function (day) {
      day.games.forEach(function (g) {
        if (g.home === teamId || g.away === teamId) {
          out.push({ game: g, day: day, isHome: g.home === teamId,
                     opponent: byId[g.home === teamId ? g.away : g.home] });
        }
      });
    });
    return out;
  }

  /* ---------- Results ----------
     Scores come from the games table. Nothing is invented. */
  var RESULTS = {};

  function computeStandings(results) {
    var rec = {};
    var list = teamList();
    list.forEach(function (t) { rec[t.id] = { w:0, l:0, t:0, rs:0, ra:0, form:[] }; });

    SCHEDULE.forEach(function (day) {
      day.games.forEach(function (g) {
        var res = results && results[g.id];
        if (!res) return;
        var h = rec[g.home], a = rec[g.away];
        /* A fixture naming a team that is not in this season's list. Skip it
           rather than throw, so one stale game cannot blank the standings. */
        if (!h || !a) return;
        h.rs += res.home; h.ra += res.away;
        a.rs += res.away; a.ra += res.home;
        if (res.home > res.away)      { h.w++; a.l++; h.form.push('w'); a.form.push('l'); }
        else if (res.home < res.away) { a.w++; h.l++; a.form.push('w'); h.form.push('l'); }
        else                          { h.t++; a.t++; h.form.push('t'); a.form.push('t'); }
      });
    });

    return list.map(function (team) {
      var s = rec[team.id], gp = s.w + s.l + s.t;
      var pct = gp ? (s.w + s.t * 0.5) / gp : 0;
      var streak = { type:'-', n:0 };
      for (var i = s.form.length - 1; i >= 0; i--) {
        if (i === s.form.length - 1) streak = { type:s.form[i], n:1 };
        else if (s.form[i] === streak.type) streak.n++;
        else break;
      }
      return { team:team, gp:gp, w:s.w, l:s.l, t:s.t, pct:pct,
               rs:s.rs, ra:s.ra, diff:s.rs - s.ra, streak:streak, last5:s.form.slice(-5) };
    });
  }

  function standingsPosition(teamId, results){
    var t = byId[teamId];
    var rows = computeStandings(results).filter(function(r){ return r.team.league === t.league; });
    rows.sort(function(a,b){
      if(b.pct !== a.pct) return b.pct - a.pct;
      if(b.diff !== a.diff) return b.diff - a.diff;
      if(b.rs !== a.rs) return b.rs - a.rs;
      return a.team.name.localeCompare(b.team.name);
    });
    for(var i=0;i<rows.length;i++) if(rows[i].team.id===teamId) return { pos:i+1, of:rows.length, row:rows[i] };
    return null;
  }

  var REVIEWS = [
    { quote:'Wonderful opportunity to support our local charities, while having a blast playing softball. Fun for the whole family!!', name:'Terry Morris', role:'Executive Director, Vets to Vets United', img:CDN2+'Reviews_Terry.jpg' },
    { quote:'Playing in this league, I have been able to meet people from throughout the Durham community and have fun playing a game I love, all while raising money for charities that give back directly to our community.', name:'Alex Turner', role:'Player, since 2018', img:CDN2+'Reviews_Alex.jpg' },
    { quote:'I’ve had a ton of fun so far and have gotten to know friendly new people in the Durham area. The league is super chill, which makes it way more fun and easier to play.', name:'Jen Standish', role:'Player, since 2018', img:CDN2+'Reviews_Jen.jpg' }
  ];

  global.DS = {
    CDN: CDN,
    CDN2: CDN2,
    LOGO: 'assets/logos/DurhamSoftball.jpg',
    LOGO_FALLBACK: 'assets/logos/placeholder.svg',
    HERO_PHOTO: HERO_PHOTO,
    PHOTOS: PHOTOS,
    PHOTO_SEASONS: PHOTO_SEASONS,
    CHAMPIONS: CHAMPIONS,
    SEASON_ARCHIVE: SEASON_ARCHIVE,
    /* TEAMS is the built-in fallback. For anything that renders a list of
       this season's teams, call teamList() instead: on a rolled-over season
       TEAMS still holds the old unsuffixed ids. */
    TEAMS: TEAMS,
    teamList: teamList,
    liveTeam: liveTeam,
    loadSeason: loadSeason,
    PARTNERS: PARTNERS,
    allOrgs: allOrgs,
    activeTeams: activeTeams,
    loadOrgs: loadOrgs,
    orgById: orgById,
    STATUS_LABEL: STATUS_LABEL,
    PLAYOFF_CUT: PLAYOFF_CUT,
    CHARITY_PHOTOS: CHARITY_PHOTOS,
    byId: byId,
    SEASON: SEASON,
    get SCHEDULE(){ return SCHEDULE; },
    get RESULTS(){ return RESULTS; },
    loadSchedule: loadSchedule,
    loadTeams: loadTeams,
    GAMES: GAMES,
    teamGames: teamGames,
    computeStandings: computeStandings,
    standingsPosition: standingsPosition,
    REVIEWS: REVIEWS
  };
})(window);
