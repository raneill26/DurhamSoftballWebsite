# Security and code sweep, 28 December 2026

Follow-up to `DurhamSoftballWebsite-PENTEST-2026-12-10`. Covers the original
findings, everything built since (Stripe checkout, group registration, the open
waiver page), and a general stale-code pass.

**Verdict:** no remotely exploitable hole found. Three real problems, all fixed
or fixable today, plus two accepted risks that are worth a decision rather than
a fix.

---

## What is clean

Verified rather than assumed:

| Check | Result |
|---|---|
| All 5 JS files and 14 inline scripts parse | pass |
| Cache stamps uniform | 88 stamps, all `t007212` |
| Asset and internal link references resolve | no dead links |
| `esc()` escapes `& < > " '` | all five, so escaped attributes cannot break out |
| 72 client RPC calls have matching grants | pass |
| `group_for_checkout`, `mark_group_paid`, `price_for_size`, `is_admin`, `adopt_waiver_player`, `link_waiver_signature` reachable by `anon` | **no**, correctly |
| Committed Supabase key role | `anon`, not `service_role` |
| `service_role` key anywhere in client code | no |
| `set_passcodes.sql` served (DS-01) | 404, closed |
| Browser can set its own price | no, `create-checkout` reprices server side |
| Stripe webhook signature verification | 13 cases pass, including replay and rotation |

The core security model holds: RLS on with no policies, all access through
`SECURITY DEFINER` functions, explicit grant allowlist.

---

## Fixed in this pass

### 1. The privacy statement was false  (highest priority, now fixed)

`register.html`, `waiver.html` and `sign.html` all said:

> We store your name, email, and the exact waiver text you agreed to.
> **Nothing else**, and nothing is shared.

Actually stored: phone, gender, jersey size, charity preferences, the signature
image, **IP address** and **browser user agent**.

This is not a vulnerability, it is worse in one specific way: it is an untrue
statement about data collection printed directly above the button where someone
signs a legal document. If the waiver is ever tested, the sentence next to it
claiming you collect nothing else is the thing opposing counsel reads out.

Rewritten on all three pages to say what is actually kept, and why the IP and
browser are there (they are what makes an electronic signature hold up).

### 2. No login throttling  (DS-07, deferred in December, now fixed)

`admin_login` and `team_login` could be called without limit. The anon key is
public by design, so anyone could run passcode guesses at whatever rate the API
answers, indefinitely, leaving no record.

`SECURITY_P3_hardening.sql` adds an `auth_attempts` table and an eight failures
per fifteen minutes ceiling, **per IP rather than per account**. Per account
would let anybody lock you out of your own admin by failing eight times on
purpose, trading a brute force problem for a denial of service one.

It fails open when no IP is available, logging the attempt anyway. A throttle
that locks out every real user when a proxy header changes shape is worse than
the attack it prevents.

### 3. Season ids were not slugified  (stored XSS, admin only)

Organization ids strip to `[a-zA-Z0-9]`. Team names strip to `[a-zA-Z0-9]`.
Season ids took `trim(p_id)` as typed.

Team ids are built as `<slug>-<season id>`, and team ids land in several admin
attribute positions that are built without escaping, for example
`'<option value="'+t.id+'"'`. A season id containing a quote therefore becomes
script in the admin panel, where `sessionStorage` holds the admin token.

Only an admin can create a season, so this is self-inflicted rather than
remotely reachable. It is still the kind of thing that stops being self
inflicted the moment a second person gets admin access. Now slugged to
`[a-z0-9-]`, which leaves real ids like `2027-spring` untouched.

### 4. Three functions granted to `anon` that nothing calls

`admin_waiver_only` (superseded by `admin_unmatched_waivers`),
`admin_waiver_evidence` (never wired to a page), and `register_player`
(superseded by `register_group`). All three validate input or check `is_admin`,
so none is a known hole. Revoked because unused reachable code does not get
re-read when the rules around it change, which is how holes appear later.

---

## Accepted risks, worth a decision

### A. Every SQL file is publicly downloadable  (DS-11, still open)

GitHub Pages serves the repository root, so all **41** files under `supabase/`
are live URLs. Confirmed by fetching `checkout_02_register.sql` and getting the
full source back.

No secrets are in them. Passcodes were scrubbed and rotated. But it hands an
attacker the complete schema, every function name and signature, every
validation rule and every grant, which turns blind probing into reading a map.

Three options:

1. **Accept it.** The security model does not depend on the schema being
   secret; it depends on grants and `SECURITY DEFINER`. This is defensible and
   is how I would rate it today: information disclosure, not a vulnerability.
2. **Move `supabase/` to a separate private repo.** Clean, and the SQL is not
   needed to serve the site.
3. **Add a build step** that publishes only the site files. Most work, and
   GitHub Pages from a branch makes it awkward.

Note the published SQL is also now **out of date**: the served
`checkout_02_register.sql` still has the pre-adoption `register_group`, so it
no longer matches the live database. Misleading to anyone reading it, including
you in six months.

### B. No Content Security Policy  (DS-13, still open)

GitHub Pages cannot set response headers, so the only route is a
`<meta http-equiv>` tag on each page.

Being straight about the value: **every page uses inline `<script>`**, so
`script-src` would need `'unsafe-inline'`, which defeats most of CSP's XSS
protection. A CSP here is not the win it looks like. The directives that would
still earn their place are `connect-src` (stops an injected script exfiltrating
to an attacker's host), `base-uri`, `object-src` and `form-action`.

If you want it, this goes in the `<head>` of each page:

```html
<meta http-equiv="Content-Security-Policy" content="
  default-src 'self';
  script-src 'self' 'unsafe-inline' https://platform.twitter.com;
  style-src 'self' 'unsafe-inline' https://fonts.googleapis.com;
  font-src https://fonts.gstatic.com;
  img-src 'self' data: https://grlcweyhzvzceftdkxop.supabase.co;
  connect-src 'self' https://grlcweyhzvzceftdkxop.supabase.co;
  frame-src https://platform.twitter.com;
  object-src 'none'; base-uri 'self'; form-action 'self'">
```

I did not add it, because it needs testing against the X feed and the Stripe
redirect on every page, and shipping a CSP that silently breaks the donate
button or the schedule is worse than not having one. Worth doing deliberately,
not as the last item in a sweep.

### C. Unauthenticated write endpoints can be flooded

`register_group`, `sign_waiver_open` and `sign_waiver` are callable by anyone
with the anon key, which is public. There is no CAPTCHA and no per-IP write
limit. Someone could fill `players`, `registration_groups` and
`waiver_signatures` with junk.

Mitigations that already exist: registration refuses when the season is closed,
emails must be unique per season, groups cap at 40, signature images cap at
250 KB and must be a PNG or JPEG data URL.

What it would cost you: cleanup work and Supabase storage, not a breach. The
admin Clear function now removes players, groups and signatures together, so
recovery is one action. I would leave this until it happens, and reach for
Supabase's rate limiting or Cloudflare in front of the domain if it does.

### D. Old passcodes remain in git history

`set_passcodes.sql` is gone from HEAD and 404s, but the pentest found it live,
which means it was committed. If the repo is public, those values are still in
the history and always will be.

This is already handled, because every team passcode was regenerated and the
admin passcode changed. Noting it so nobody later assumes deleting a file
removed the secret. It never does.

---

## Still outstanding from the original report

| Finding | Status |
|---|---|
| DS-01 plaintext passcodes served | closed, 404, codes rotated |
| DS-02 null passcode auth bypass | closed in P0 |
| DS-03 anon storage upload/overwrite | partly closed: UPDATE and DELETE gone, INSERT restored deliberately so the admin can upload, bucket capped to images under 10 MB |
| DS-04 / DS-05 registration trust | closed in P1, server owns season, version, hash |
| DS-06 XSS sinks | closed, `esc()` covers all five characters |
| DS-07 login throttling | **closed in P3** |
| DS-08 / DS-10 attendance and sessions | closed in P2 |
| DS-11 repo files served | open, accepted, see A |
| DS-12 privacy notice | **closed in this pass** |
| DS-13 security headers | open, see B |
| DS-14 one admin passcode across both sports | open, unchanged |

DS-14 is worth revisiting when the wiffle site goes live. One admin passcode
spans both, so a compromise of either is a compromise of both.

---

## Housekeeping found in the sweep

- Six API methods are defined but never called: `addTeamByName`, `groupQuote`,
  `registerPlayer`, `renameTeam`, `setPhotoPlacement`, `unmatchWaiver`.
  `groupQuote` and `unmatchWaiver` are new features not yet wired to a button.
  The rest are superseded. Harmless, but they will confuse whoever reads this
  next.
- `supabase/set_passcodes.sql` still exists **locally** with plaintext codes in
  it, dated August. Gitignored so it is not published, but delete it.
- `netlify.toml` is still in the repo and does nothing on GitHub Pages.

---

## Run order

1. `SECURITY_P3_hardening.sql`
2. Its four checks, at the bottom of the file, separately
3. Push the three privacy copy fixes with a cache stamp bump

Then test one thing by hand: get the admin passcode wrong nine times in a row.
The ninth should say "too many attempts, wait 15 minutes". If it does not, the
throttle is not wired and everything above about DS-07 is still open.
