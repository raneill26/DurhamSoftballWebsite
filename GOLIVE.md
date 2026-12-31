# Going live on durhamsoftball.com

Work top to bottom. Steps 1 to 3 are safe and reversible and can be done any
time. Step 4 is the DNS cutover, which is the moment the old WordPress site
stops being what people see. Step 5 is money, and it is the one with a silent
failure mode, so it gets its own checklist.

Set aside an evening. Do not start step 4 unless you can finish step 5 the
same sitting, because between them real people can reach a live site whose
payments still point at a sandbox.

---

## 1. Get the database current

Paste `supabase/GOLIVE_CHECK.sql` into the Supabase SQL editor and run it. It
changes nothing. The first result lists every piece of the site and whether
it is wired up; anything marked `MISSING` names the file to run.

Run the missing files **in file-name order**, then run the check again until
every row says `ok`. Order matters in two places:

- `golive_02_publish_schedule.sql` must come before `golive_10_playoffs.sql`.
  Both define `list_games`, and whichever runs last wins. Only the version in
  `golive_10` returns the playoff columns, and without them tournament games
  stop being recognised as tournament games and start counting in the
  standings.
- `golive_10` before `golive_11` before `golive_12`.

The second result in that file is a short data report: which season is live,
whether its schedule is published, how many teams it has, whether test
registrations are still sitting there. Read it before moving on.

---

## 2. Clear the test data

On the admin **Registration** tab, use *Clear the player base*. It removes
test players, their groups and their waiver signatures together, so nothing
is left half-deleted.

Check the Playoffs tab too. If you built brackets while experimenting, delete
them; a bracket with practice scores in it will show on the public Brackets
tab the moment the site is live.

---

## 3. Point GitHub at the domain

Do this **before** touching DNS. Adding the domain to the repository first is
what stops someone else claiming `durhamsoftball.com` on their own Pages site
in the window between the two.

1. Optional but worth the five minutes: **Settings** → **Pages** → *Verify
   domains*. GitHub gives you a `TXT` record to add at your DNS provider.
   Once verified, nobody else can attach `durhamsoftball.com` to a Pages
   site even if your own site is ever taken down. GitHub recommends doing
   this before step 2 rather than after.
2. GitHub → the `DurhamSoftballWebsite` repo → **Settings** → **Pages**.
3. Under **Custom domain**, enter `durhamsoftball.com` and Save. GitHub
   commits a `CNAME` file to the repo for you — you do not need to create it.
   Pull afterwards, or your next push will conflict with it.
4. Leave **Enforce HTTPS** alone for now. It greys out until the certificate
   is issued, which happens after DNS resolves.

---

## 4. DNS cutover

At whoever hosts DNS for `durhamsoftball.com` today (likely the same place
the WordPress site is). These are GitHub's current published values.

**Delete** the existing A / CNAME records pointing at the WordPress host
first, or they will fight each other.

Apex — four `A` records on `@`:

```
185.199.108.153
185.199.109.153
185.199.110.153
185.199.111.153
```

Apex — four `AAAA` records on `@`, optional but worth having:

```
2606:50c0:8000::153
2606:50c0:8001::153
2606:50c0:8002::153
2606:50c0:8003::153
```

And one `CNAME` so `www` works:

```
www   ->   raneill26.github.io
```

Note that is `raneill26.github.io` with **no repository name on the end**.
That is the single most common mistake here.

Propagation is usually minutes but can be up to 24 hours. Check with:

```bash
dig durhamsoftball.com +noall +answer -t A
dig www.durhamsoftball.com +noall +answer
```

Once the apex resolves to those four addresses, go back to Settings → Pages
and tick **Enforce HTTPS**. It can take a few hours to become available.

---

## 5. Stripe: sandbox to live

Everything in Stripe exists twice, once in test and once in live, and the two
do not talk to each other. The site is currently wired entirely to test.

**The failure mode is silence.** A test key against a live webhook secret
fails the signature check, which is loud and obvious. A test donation link on
a live site simply declines every real card, and nobody reports that — they
just stop donating.

- [ ] **Verify the business** in Stripe. Nothing live works until this
      clears, and it is not instant. Start it first.
- [ ] Swap the `STRIPE_SECRET_KEY` secret to the live `sk_live_...`
      (Supabase → Edge Functions → Secrets).
- [ ] Create a **new webhook endpoint in live mode**. The sandbox one does
      not carry over. Same URL, same `checkout.session.completed` event.
- [ ] Swap `STRIPE_WEBHOOK_SECRET` to that endpoint's `whsec_...`.
- [ ] Set `SITE_URL` to `https://durhamsoftball.com`. It currently points at
      the GitHub Pages URL, which is where Stripe sends people back to after
      paying.
- [ ] Recreate the donation payment link in **live mode** ("Customers choose
      what to pay") and put the new URL in `assets/js/config.js` as
      `DONATE_URL`. It currently holds a `buy.stripe.com/test_...` link.
- [ ] Redeploy both functions so they pick up the new secrets:
      ```bash
      npx supabase@latest functions deploy create-checkout
      npx supabase@latest functions deploy stripe-webhook --no-verify-jwt
      ```
- [ ] Push the site, since `config.js` changed.
- [ ] **One real payment.** Your own card, smallest tier. Confirm it appears
      in the live dashboard and that the group flips to `paid` by itself,
      which proves the webhook is landing. Refund it from Stripe afterwards.

---

## 6. Walk the site

On `https://durhamsoftball.com`, not the Pages URL, and ideally in a private
window so you are not logged in as an admin:

- Home page names the right season and does not claim a date you have not set
- Schedule and Standings show the live season
- Brackets tab appears only if a tournament has been drawn
- A partner page shows the long write-up, not the one-line teaser
- Register: pricing table, group flow, waiver, and the Stripe page opens
- `/waiver` works for someone who never registered
- Admin: sign in, every tab loads

---

## Known and accepted

**The repository is public, so the SQL in `supabase/` is readable by anyone.**
That is deliberate and safe: every table has row level security on with no
policies, so nothing is reachable except through the `SECURITY DEFINER`
functions, and those are individually granted. The anon key in `config.js` is
public by design for the same reason. Nothing in the tracked SQL contains a
passcode or a key — the one file that holds real passcodes,
`set_passcodes.sql`, is gitignored, and only the `REPLACE` placeholder version
is committed.

**One admin passcode covers both softball and wiffle ball.** If you ever want
them separately administered, that needs splitting.

**No Content Security Policy header.** GitHub Pages cannot set headers, and
every page uses inline `<script>`, so a CSP would need the scripts moved to
files first. Worth doing eventually, not a blocker.

---

## After the cutover

- `SETUP.md` and `supabase/CHECKOUT_SETUP.md` still describe the Pages URL in
  places. Harmless, but worth a pass.
- The old WordPress hosting can be cancelled once you are happy. Keep the
  domain registration, obviously — they are usually separate bills.
- Re-run `supabase/GOLIVE_CHECK.sql` any time something seems off. It is
  read-only and it will tell you if a migration got missed.
