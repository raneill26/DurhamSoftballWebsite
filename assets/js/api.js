/* ==========================================================================
   Durham Softball - Supabase RPC client
   Plain fetch, no SDK, so the site stays dependency free.
   Each call maps to a function in supabase/schema.sql.
   ========================================================================== */
(function (global) {
  'use strict';
  var cfg = global.DS_CONFIG || {};

  function configured() { return !!(cfg.SUPABASE_URL && cfg.SUPABASE_ANON_KEY); }

  /* Which league this site is. Every season call carries it so the
     softball and wiffle sites never see each other's seasons. */
  function sport() { return cfg.SPORT || 'softball'; }

  function rpc(fn, args) {
    if (!configured()) return Promise.reject(new Error('NOT_CONFIGURED'));
    return fetch(cfg.SUPABASE_URL.replace(/\/$/, '') + '/rest/v1/rpc/' + fn, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'apikey': cfg.SUPABASE_ANON_KEY,
        'Authorization': 'Bearer ' + cfg.SUPABASE_ANON_KEY
      },
      body: JSON.stringify(args || {})
    }).then(function (r) {
      return r.json().catch(function () { return null; }).then(function (body) {
        if (!r.ok) {
          var msg = (body && (body.message || body.hint)) || ('Request failed (' + r.status + ')');
          var e = new Error(msg); e.status = r.status; throw e;
        }
        return body;
      });
    });
  }

  /* ---------------- live season ----------------
     The database owns which season is live: the Seasons tab sets the flag and
     current_season() reads it back. config.js is only the fallback for when
     the database cannot be reached, so the site still renders something.

     Fetched once per page load and memoized. Every call below that needs a
     season goes through withSeason(), so pages did not have to change: they
     already handle a promise. */
  var seasonPromise = null;
  var liveSeason = cfg.CURRENT_SEASON || null;
  var liveSeasonRow = null;

  function seasonReady() {
    if (seasonPromise) return seasonPromise;
    if (!configured()) return (seasonPromise = Promise.resolve(liveSeason));
    seasonPromise = rpc('current_season', { p_sport: sport() }).then(function (rows) {
      var row = rows && rows[0];
      /* Keep the whole row, not just the id. Pages that print the season name
         or its opening date would otherwise need a second round trip for data
         this call already fetched. */
      if (row && row.id) { liveSeason = row.id; liveSeasonRow = row; }
      return liveSeason;
    }).catch(function (e) {
      /* Falling back is deliberate: a season lookup failing should not take
         the whole site down. Logged so it is diagnosable. */
      if (global.console) console.warn('Live season lookup failed, using config.js:', e.message);
      return liveSeason;
    });
    return seasonPromise;
  }

  /* Run fn with the season to use: the explicit one if a caller passed one,
     otherwise the live one from the database. */
  function withSeason(season, fn) {
    if (season) return Promise.resolve(fn(season));
    return seasonReady().then(fn);
  }

  var KEY = 'ds_team_session';
  function saveSession(s) { try { sessionStorage.setItem(KEY, JSON.stringify(s)); } catch (e) {} }
  function loadSession() {
    try {
      var s = JSON.parse(sessionStorage.getItem(KEY) || 'null');
      if (s && new Date(s.expires_at) > new Date()) return s;
    } catch (e) {}
    return null;
  }
  function clearSession() { try { sessionStorage.removeItem(KEY); } catch (e) {} }

  function sha256Hex(text) {
    if (!(global.crypto && global.crypto.subtle)) return Promise.resolve('unavailable');
    return global.crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
      .then(function (buf) {
        return Array.from(new Uint8Array(buf))
          .map(function (b) { return b.toString(16).padStart(2, '0'); }).join('');
      });
  }

  /* ---------------- admin ---------------- */
  var AKEY = 'ds_admin_session';
  function saveAdmin(s){ try{ sessionStorage.setItem(AKEY, JSON.stringify(s)); }catch(e){} }
  function loadAdmin(){
    try{ var s=JSON.parse(sessionStorage.getItem(AKEY)||'null');
      if(s && new Date(s.expires_at) > new Date()) return s; }catch(e){}
    return null;
  }
  function adminToken(){ var s=loadAdmin(); if(!s) throw new Error('NO_ADMIN'); return s.token; }

  global.DSAPI = {
    /* What this build of api.js can do. The admin lists what it needs and
       refuses to run against a copy that is missing anything.

       Checking that a method merely EXISTS is not enough: saveChampion
       existed before it learned to send p_sort, so a cached copy silently
       dropped the champion's order number and the record sorted to the
       bottom with an empty box. A name here changes whenever a signature
       does, so that failure becomes a sentence instead of a mystery. */
    FEATURES: ['champion-sort','group-assign','schedule-publish','sub-team',
               'season-records','season-info','games-as-admin','playoffs',
               'playoff-reschedule','playoff-game-time'],

    configured: configured,

    /* The live season, from the database. Resolves to the config.js value only
       if the lookup fails. seasonNow() is the cached value with no round trip,
       for code that cannot wait, and is null until seasonReady() resolves. */
    season: seasonReady,
    seasonNow: function () { return liveSeason; },
    /* The live season's full row: id, label, starts_on, sport. Null only if
       the lookup failed, in which case callers keep their config fallback. */
    seasonInfo: function () { return seasonReady().then(function () { return liveSeasonRow; }); },
    session: loadSession,
    /* Revoke on the server first, then clear the browser. Clearing only the
        browser left a copied token working until it expired. */
    logout: function () {
      var s = loadSession();
      clearSession();
      if (!s) return Promise.resolve();
      return rpc('team_logout', { p_token: s.token }).catch(function () {});
    },

    teamLogin: function (teamId, passcode) {
      return rpc('team_login', { p_team_id: teamId, p_passcode: passcode })
        .then(function (rows) {
          var s = Array.isArray(rows) ? rows[0] : rows;
          if (!s || !s.token) throw new Error('Invalid passcode');
          saveSession(s); return s;
        });
    },

    roster: function (gameId) {
      var s = loadSession();
      if (!s) return Promise.reject(new Error('NO_SESSION'));
      /* The game's UUID, not its legacy integer: that integer was nullable and
         not unique, so it could not identify a game reliably. */
      return rpc('team_roster', { p_token: s.token, p_game: gameId });
    },

    setRosterOrder: function (ids) {
      var s = loadSession();
      if (!s) return Promise.reject(new Error('NO_SESSION'));
      return rpc('set_roster_order', { p_token: s.token, p_ids: ids });
    },

    markAttendance: function (gameId, playerId, status) {
      var s = loadSession();
      if (!s) return Promise.reject(new Error('NO_SESSION'));
      /* noted_by is no longer sent: the server derives it from the session, so
         authorship cannot be forged by the caller. */
      return rpc('mark_attendance', {
        p_token: s.token, p_game: gameId, p_player_id: playerId, p_status: status
      });
    },

    /* ---- admin ---- */
    adminLogin: function (passcode) {
      return rpc('admin_login', { p_passcode: passcode }).then(function (rows) {
        var s = Array.isArray(rows) ? rows[0] : rows;
        if (!s || !s.token) throw new Error('Invalid passcode');
        saveAdmin(s); return s;
      });
    },
    adminSession: loadAdmin,
    adminLogout: function () {
      var s = loadAdmin();
      try { sessionStorage.removeItem(AKEY); } catch (e) {}
      if (!s) return Promise.resolve();
      return rpc('admin_logout', { p_token: s.token }).catch(function () {});
    },

    listPhotos: function (season) { return rpc('list_photos', { p_season: season || null }); },
    savePhoto: function (p) {
      /* placement travels with the rest of the row so a save cannot half-apply.
         Omitting it leaves whatever placement the photo already had. */
      return rpc('admin_save_photo', { p_token: adminToken(), p_id: p.id || null, p_url: p.url,
        p_caption: p.caption || null, p_season: p.season_id || null,
        p_sort: p.sort_order || 0, p_wide: !!p.is_wide,
        p_placement: p.placement || null });
    },
    deletePhoto: function (id) { return rpc('admin_delete_photo', { p_token: adminToken(), p_id: id }); },

    listChampions: function () { return rpc('list_champions', {}); },
    saveChampion: function (c) {
      return rpc('admin_save_champion', { p_token: adminToken(), p_id: c.id || null,
        /* p_league is always null now: the only championship is the A League
           one, so it was a field that said nothing. The parameter stays
           because the function requires it, and the column is left in place
           so existing rows are not rewritten. */
        p_label: c.label, p_league: null, p_team: c.team_name || null,
        p_photo: c.photo_url || null, p_caption: c.caption || null,
        /* Higher floats to the top, so this is the season number. Explicit
           null rather than 0: an unnumbered champion sorts last, it does not
           sort as season zero. */
        p_sort: (c.sort_order === '' || c.sort_order == null)
                  ? null : parseInt(c.sort_order, 10) });
    },
    setChampionOrder: function (id, sort) {
      return rpc('admin_set_champion_order', { p_token: adminToken(), p_id: id,
        p_sort: (sort === '' || sort == null) ? null : parseInt(sort, 10) });
    },
    deleteChampion: function (id) { return rpc('admin_delete_champion', { p_token: adminToken(), p_id: id }); },

    listSeasons: function () { return rpc('list_seasons', { p_sport: sport() }); },

    /* ---- settings ---- */
    getSettings: function () {
      return rpc('get_settings', {}).then(function (rows) {
        var out = {};
        (rows || []).forEach(function (r) { out[r.key] = r.value; });
        return out;
      });
    },
    setSetting: function (k, v) {
      return rpc('admin_set_setting', { p_token: adminToken(), p_key: k, p_value: v });
    },

    /* ---- registration intake ---- */
    registrations: function (season) {
      return withSeason(season, function (sn) {
        return rpc('admin_registrations', { p_token: adminToken(), p_season: sn });
      });
    },
    assignTeam: function (playerId, teamId) {
      return rpc('admin_assign_team', { p_token: adminToken(), p_player: playerId, p_team: teamId || '' });
    },
    setPaid: function (playerId, paid, season) {
      return withSeason(season, function (sn) {
        return rpc('admin_set_paid', { p_token: adminToken(), p_player: playerId,
          p_season: sn, p_paid: !!paid });
      });
    },
    seasonRecords: function () {
      return rpc('admin_season_records', { p_token: adminToken() });
    },
    /* confirm must now equal the season id, not the word CLEAR. The server
       checks it too, so this is not merely a UI guard. */
    clearPlayers: function (season, confirm) {
      return withSeason(season, function (sn) {
        return rpc('admin_clear_players', { p_token: adminToken(),
          p_season: sn, p_confirm: confirm });
      });
    },

    updatePlayer: function (p) {
      return rpc('admin_update_player', { p_token: adminToken(), p_id: p.id, p_name: p.full_name,
        p_email: p.email || '', p_phone: p.phone || '', p_shirt: p.shirt_size || '',
        p_team: p.team_id || '', p_preferred: p.preferred_team_id || '' });
    },
    setWaiver: function (id, signed) {
      return rpc('admin_set_waiver', { p_token: adminToken(), p_id: id, p_signed: !!signed });
    },
    mergePlayers: function (keepId, dropId) {
      return rpc('admin_merge_players', { p_token: adminToken(), p_keep: keepId, p_drop: dropId });
    },

    /* ---- organizations ---- */
    /* The teams actually in a season, from the database. data.js only knows the
       hardcoded list, which is wrong the moment a season rollover gives teams
       new ids. Defaults to the live season. */
    teams: function (season) {
      return withSeason(season, function (sn) { return rpc('public_teams', { p_season: sn }); });
    },

    listOrgs: function (season) { return rpc('list_organizations', { p_season: season || null }); },
    saveOrg: function (o) {
      return rpc('admin_save_org', { p_token: adminToken(), p_id: o.id, p_name: o.name,
        p_short: o.short_name || null, p_cause: o.cause || null, p_blurb: o.blurb || null,
        /* p_profile is the long write-up for the partner's own page. p_legacy
           is gone: it pointed at the old WordPress site this one replaces. */
        p_profile: o.profile || null,
        p_logo: o.logo_url || null, p_website: o.website || null,
        p_status: o.status, p_season: o.season_id || null, p_league: o.league || null });
    },
    deleteOrg: function (id) { return rpc('admin_delete_org', { p_token: adminToken(), p_id: id }); },
    /* The partner's logo, which is the one every page resolves to. Setting it
       here changes the crest on the charity page, the schedule, the standings
       and the season team list at once. Pass null to clear it. */
    setOrgLogo: function (orgId, url) {
      return rpc('admin_set_org_logo', { p_token: adminToken(), p_org_id: orgId, p_url: url || null });
    },

    /* ---- schedule ---- */
    /* asAdmin lifts the draft curtain. Without it an unpublished season
       returns no rows, which is what keeps a half-built schedule off the
       public pages. The admin passes true so it can edit what nobody else
       can see yet. */
    listGames: function (season, asAdmin) {
      return withSeason(season, function (sn) {
        var args = { p_season: sn };
        if (asAdmin) {
          /* adminToken() throws when not signed in. Here that is wrong:
             fall back to the public view rather than breaking the page. */
          try { args.p_token = adminToken(); } catch (e) { /* not signed in */ }
        }
        return rpc('list_games', args);
      });
    },
    /* ---------------- Playoffs ----------------
       One call returns every bracket in the season with its seeds and its
       games already nested, so the Brackets tab and the admin Playoffs tab
       both draw from a single round trip. */
    playoffs: function (season, asAdmin) {
      return withSeason(season, function (sn) {
        var args = { p_season: sn };
        if (asAdmin) {
          try { args.p_token = adminToken(); } catch (e) { /* not signed in */ }
        }
        return rpc('list_playoffs', args);
      });
    },
    /* orderA and orderB are each league's team ids already in seeding order,
       the rule book's tie-breakers applied. Worked out by DS.seedingOrder
       rather than in SQL, so there is one implementation of those rules and
       the standings table and the bracket cannot disagree. */
    buildPlayoffs: function (season, weeks, orderA, orderB) {
      return withSeason(season, function (sn) {
        return rpc('admin_build_playoffs', { p_token: adminToken(),
          p_season: sn, p_weeks: weeks || 2,
          p_order_a: orderA || null, p_order_b: orderB || null });
      });
    },
    saveBracket: function (season, b) {
      return withSeason(season, function (sn) {
        return rpc('admin_save_bracket', { p_token: adminToken(),
          p_season: sn, p_id: b.id || null, p_name: b.name,
          p_size: b.size, p_order: b.sort_order || 0, p_note: b.note || null });
      });
    },
    deleteBracket: function (id) {
      return rpc('admin_delete_bracket', { p_token: adminToken(), p_id: id });
    },
    /* Passing a null team clears that seat rather than filling it. */
    setPlayoffSeed: function (bracketId, seed, teamId) {
      return rpc('admin_set_playoff_seed', { p_token: adminToken(),
        p_bracket: bracketId, p_seed: seed, p_team: teamId || null });
    },
    generatePlayoffRound: function (bracketId, round, date, firstTime, minutes) {
      return rpc('admin_generate_playoff_round', { p_token: adminToken(),
        p_bracket: bracketId, p_round: round, p_date: date,
        p_first_time: firstTime || '09:00', p_minutes: minutes || 55 });
    },
    /* Moves an existing round's games to a date. Does not redraw them, so it
       works on a tournament that has already been played. */
    reschedulePlayoffRound: function (bracketId, round, date, firstTime, minutes) {
      return rpc('admin_reschedule_playoff_round', { p_token: adminToken(),
        p_bracket: bracketId, p_round: round, p_date: date,
        p_first_time: firstTime || '09:10', p_minutes: minutes || 55 });
    },
    /* One game, leaving the rest of the round alone. Either argument may be
       null to change only the other. */
    reschedulePlayoffGame: function (gameId, date, time) {
      return rpc('admin_reschedule_playoff_game', { p_token: adminToken(),
        p_game: gameId, p_date: date || null, p_time: time || null });
    },
    addPlayoffGame: function (g) {
      return rpc('admin_add_playoff_game', { p_token: adminToken(),
        p_bracket: g.bracket_id, p_round: g.round || 1, p_label: g.round_label || null,
        p_slot: g.slot || null, p_date: g.game_date, p_time: g.game_time,
        p_home: g.home_team, p_away: g.away_team });
    },

    setSchedulePublished: function (season, published) {
      return withSeason(season, function (sn) {
        return rpc('admin_set_schedule_published', { p_token: adminToken(),
          p_season: sn, p_published: !!published });
      });
    },
    saveGame: function (g) {
      return withSeason(g.season_id, function (sn) {
        return rpc('admin_save_game', { p_token: adminToken(), p_id: g.id || null,
          p_season: sn, p_date: g.game_date, p_time: g.game_time,
          p_home: g.home_team, p_away: g.away_team, p_venue: g.venue || 'Pineywood Park',
          p_home_score: g.home_score, p_away_score: g.away_score, p_status: g.status || 'scheduled' });
      });
    },
    deleteGame: function (id) { return rpc('admin_delete_game', { p_token: adminToken(), p_id: id }); },
    setScore: function (id, hs, as_, status) {
      return rpc('admin_set_score', { p_token: adminToken(), p_id: id,
        p_home_score: hs, p_away_score: as_, p_status: status || 'final' });
    },
    generateSchedule: function (o) {
      return withSeason(o.season, function (sn) {
        return rpc('admin_generate_schedule', { p_token: adminToken(),
          p_season: sn, p_first_date: o.first_date,
          p_weeks: o.weeks, p_first_time: o.first_time || '09:10',
          p_slot_minutes: o.slot_minutes || 55 });
      });
    },

    /* ---- rosters ---- */
    listPlayers: function (season) {
      return withSeason(season, function (sn) {
        return rpc('admin_list_players', { p_token: adminToken(), p_season: sn });
      });
    },
    savePlayer: function (p) {
      return withSeason(p.season_id, function (sn) {
        return rpc('admin_save_player', { p_token: adminToken(), p_id: p.id || null,
          p_season: sn, p_name: p.full_name,
          p_email: p.email || '', p_team: p.team_id || '' });
      });
    },
    deletePlayer: function (id) { return rpc('admin_delete_player', { p_token: adminToken(), p_id: id }); },

    /* ---- photo placement ---- */
    photosByPlacement: function (place) { return rpc('list_photos_by_placement', { p_placement: place }); },
    setPhotoPlacement: function (id, placement, sort) {
      return rpc('admin_set_photo_placement', { p_token: adminToken(), p_id: id,
        p_placement: placement, p_sort: sort || 0 });
    },
    newSeason: function (o) {
      return rpc('admin_new_season', { p_token: adminToken(), p_id: o.id, p_label: o.label,
        p_starts: o.starts_on || null, p_copy_teams: o.copy_teams !== false,
        p_make_current: o.make_current !== false, p_sport: sport() });
    },
    setCurrentSeason: function (id) { return rpc('admin_set_current_season', { p_token: adminToken(), p_id: id }); },

    /* ---- season roster of teams ---- */
    seasonTeams: function (season) {
      return withSeason(season, function (sn) {
        return rpc('admin_season_teams', { p_token: adminToken(), p_season: sn });
      });
    },
    availableOrgs: function (season) {
      return withSeason(season, function (sn) {
        return rpc('admin_available_orgs', { p_token: adminToken(), p_season: sn });
      });
    },
    /* Wiffle teams are colours, not charities, so they are added by name
       rather than picked from the organizations table. */
    addTeamByName: function (season, name, league) {
      return rpc('admin_add_team', { p_token: adminToken(), p_season: season,
        p_name: name, p_league: league || 'A' });
    },
    addSeasonTeam: function (season, orgId, league) {
      return rpc('admin_add_season_team', { p_token: adminToken(), p_season: season,
        p_org_id: orgId, p_league: league });
    },
    setTeamLeague: function (teamId, league) {
      return rpc('admin_set_team_league', { p_token: adminToken(), p_team_id: teamId, p_league: league });
    },
    removeSeasonTeam: function (teamId, force) {
      return rpc('admin_remove_season_team', { p_token: adminToken(), p_team_id: teamId, p_force: !!force });
    },
    setTeamLogo: function (teamId, url) {
      return rpc('admin_set_team_logo', { p_token: adminToken(), p_team_id: teamId, p_url: url || null });
    },
    renameTeam: function (teamId, name) {
      return rpc('admin_rename_team', { p_token: adminToken(), p_team_id: teamId, p_name: name });
    },
    seasonImpact: function (id) { return rpc('admin_season_impact', { p_token: adminToken(), p_id: id }); },
    /* confirm must equal the season id: the server checks it too. */
    deleteSeason: function (id, confirm) {
      return rpc('admin_delete_season', { p_token: adminToken(), p_id: id, p_confirm: confirm });
    },
    setTeamPasscode: function (teamId, code) {
      return rpc('admin_set_team_passcode', { p_token: adminToken(), p_team_id: teamId, p_passcode: code });
    },

    /* Upload straight to Supabase Storage, bucket "photos". Returns a public URL. */
    uploadPhoto: function (file) {
      if (!configured()) return Promise.reject(new Error('NOT_CONFIGURED'));
      adminToken();
      var safe = file.name.replace(/[^a-zA-Z0-9._-]/g, '-');
      var path = Date.now() + '-' + safe;
      var base = cfg.SUPABASE_URL.replace(/\/$/, '');
      return fetch(base + '/storage/v1/object/photos/' + encodeURIComponent(path), {
        method: 'POST',
        headers: {
          'apikey': cfg.SUPABASE_ANON_KEY,
          'Authorization': 'Bearer ' + cfg.SUPABASE_ANON_KEY,
          'Content-Type': file.type || 'application/octet-stream',
          /* No overwrite. There is deliberately no UPDATE policy on the bucket,
             so upsert could only ever fail, and it would fail with a confusing
             policy error instead of an honest name clash. The path carries a
             timestamp, so a clash means the same file twice in one millisecond. */
          'x-upsert': 'false'
        },
        body: file
      }).then(function (r) {
        if (!r.ok) {
          return r.text().then(function (t) {
            /* Storage speaks in policy terms. Translate the two that an admin
               can actually hit into something that says what to do. */
            if (/row-level security|Unauthorized|AccessDenied/i.test(t)) {
              throw new Error('Upload was refused by the database. Run ' +
                'supabase/fix_photo_upload.sql in the Supabase SQL editor.');
            }
            if (/mime type|size|too large|Payload/i.test(t)) {
              throw new Error('That file was rejected. Photos must be JPEG, ' +
                'PNG, WebP or GIF, and under 10 MB.');
            }
            throw new Error('Upload failed: ' + t);
          });
        }
        return base + '/storage/v1/object/public/photos/' + encodeURIComponent(path);
      });
    },

    /* The waiver the server considers active, with its own hash. The page must
       render exactly this, because the server hashes its own copy of the text
       and stores that as the evidence. */
    waiver: function () {
      return rpc('public_waiver', { p_sport: sport() }).then(function (rows) {
        return (rows && rows[0]) || null;
      });
    },

    /* ---- group registration and checkout ---- */

    /* Every tier for the live season, so the page can show the whole table
       and highlight where the group currently sits. Safe to publish: these
       are the prices the league advertises. */
    priceTiers: function () {
      return rpc('public_tiers', { p_sport: sport() });
    },

    /* Advisory price for a group of this size. The server prices it again
       before anybody is charged, so a stale figure here is cosmetic. */
    groupQuote: function (size) {
      return rpc('group_quote', { p_sport: sport(), p_size: size })
        .then(function (rows) { return (rows && rows[0]) || null; });
    },

    /* One call for solo and group alike: a solo signup is a group of one.
       Deliberately sends no price and no season. Both are the server's. */
    registerGroup: function (d) {
      return rpc('register_group', {
        p_sport: sport(),
        p_payer: {
          full_name: d.fullName, email: d.email, phone: d.phone || null,
          gender: d.gender || null, shirt_size: d.shirtSize || null,
          team_id: d.teamId || null, backup_team_id: d.backupTeamId || null
        },
        p_members: d.members || [],
        p_signed_name: d.signedName,
        p_consents: d.consents || 0,
        p_signature_image: d.signatureImage || null
      });
    },

    groupSummary: function (groupId) {
      return rpc('group_summary', { p_group: groupId })
        .then(function (rows) { return (rows && rows[0]) || null; });
    },

    /* Hands a group id to the Edge Function and gets a Stripe URL back. Note
       what is NOT sent: no amount, no currency, no line items. The function
       looks all of that up. A browser that can name its own price will. */
    startCheckout: function (groupId) {
      if (!configured()) return Promise.reject(new Error('NOT_CONFIGURED'));
      var base = cfg.SUPABASE_URL.replace(/\/$/, '');
      return fetch(base + '/functions/v1/create-checkout', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'apikey': cfg.SUPABASE_ANON_KEY,
          'Authorization': 'Bearer ' + cfg.SUPABASE_ANON_KEY
        },
        body: JSON.stringify({ group_id: groupId })
      }).then(function (r) {
        return r.json().catch(function () { return null; }).then(function (body) {
          if (!r.ok || !body || !body.url) {
            throw new Error((body && body.error) || 'Checkout is unavailable (' + r.status + ')');
          }
          return body.url;
        });
      });
    },

    /* ---- the teammate waiver link ---- */
    waiverInvite: function (token) {
      return rpc('waiver_invite', { p_token: token })
        .then(function (rows) { return (rows && rows[0]) || null; });
    },
    /* The open waiver page. No token: matching is by email, which is why the
       page insists on the registration address. Returns {outcome, matched}. */
    signWaiverOpen: function (d) {
      return rpc('sign_waiver_open', {
        p_sport: sport(),
        p_full_name: d.fullName,
        p_email: d.email,
        p_is_substitute: !!d.isSubstitute,
        p_signed_name: d.signedName,
        p_consents: d.consents || 0,
        p_signature_image: d.signatureImage || null,
        /* Only meaningful for a substitute. The server ignores it otherwise,
           so a team picked and then unticked cannot linger on the record. */
        p_sub_team: d.subTeam || null
      }).then(function (rows) { return (rows && rows[0]) || null; });
    },

    substitutes: function (season) {
      return withSeason(season, function (sn) {
        return rpc('admin_substitutes', { p_token: adminToken(), p_season: sn });
      });
    },

    unmatchedWaivers: function (season) {
      return withSeason(season, function (sn) {
        return rpc('admin_unmatched_waivers', { p_token: adminToken(), p_season: sn });
      });
    },
    findPlayers: function (q, season) {
      return withSeason(season, function (sn) {
        return rpc('admin_find_players', { p_token: adminToken(), p_season: sn, p_q: q });
      });
    },
    matchWaiver: function (sigId, playerId) {
      return rpc('admin_match_waiver', { p_token: adminToken(), p_sig: sigId, p_player: playerId });
    },
    unmatchWaiver: function (sigId) {
      return rpc('admin_unmatch_waiver', { p_token: adminToken(), p_sig: sigId });
    },
    deleteWaiverSignature: function (sigId) {
      return rpc('admin_delete_waiver_signature', { p_token: adminToken(), p_sig: sigId });
    },

    signWaiver: function (token, signedName, consents, signatureImage) {
      return rpc('sign_waiver', { p_token: token, p_signed_name: signedName,
        p_consents: consents || 0, p_signature_image: signatureImage || null });
    },

    groups: function (season) {
      return withSeason(season, function (sn) {
        return rpc('admin_groups', { p_token: adminToken(), p_season: sn });
      });
    },
    /* One call puts every player in a group on the same team. The server
       refuses a team from another season, which is the mistake that matters
       here: the ids look alike and the foreign key does not catch it. */
    assignGroup: function (groupId, teamId) {
      return rpc('admin_assign_group', { p_token: adminToken(),
        p_group: groupId, p_team: teamId || null });
    },
    tiers: function (season) {
      return withSeason(season, function (sn) {
        return rpc('admin_tiers', { p_token: adminToken(), p_season: sn });
      });
    },
    saveTier: function (t) {
      return withSeason(t.season_id, function (sn) {
        return rpc('admin_save_tier', { p_token: adminToken(), p_id: t.id || null,
          p_season: sn, p_min: t.min_players, p_max: t.max_players,
          p_price_cents: t.price_cents, p_label: t.label });
      });
    },
    deleteTier: function (id) { return rpc('admin_delete_tier', { p_token: adminToken(), p_id: id }); },
    reissueWaiver: function (playerId) {
      return rpc('admin_reissue_waiver', { p_token: adminToken(), p_player: playerId });
    },
    markGroupPaid: function (groupId, note) {
      return rpc('admin_mark_group_paid', { p_token: adminToken(), p_group: groupId, p_note: note || null });
    },

    registerPlayer: function (data) {
      /* Deliberately NOT sent any more: the season, the waiver version, the
         text hash and the user agent. The server decides all four. A browser
         that supplies its own evidence is a browser that can forge it. */
      return rpc('register_player', {
        p_sport: sport(),
        p_full_name: data.fullName,
        p_email: data.email,
        p_phone: data.phone || null,
        p_team_id: data.teamId || null,
        p_signed_name: data.signedName,
        p_consents: data.consents || 0,
        p_signature_image: data.signatureImage || null,
        p_shirt_size: data.shirtSize || null
      });
    }
  };
})(window);
