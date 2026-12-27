# Stripe checkout setup

Backend is written. Nothing here can be tested until the Stripe account exists
and the secrets are set, so do these in order.

---

## 1. Run the SQL

In the Supabase SQL editor, one file at a time:

1. `checkout_01_schema.sql` — pricing tiers, groups, new player columns
2. `checkout_02_register.sql` — group registration, teammate waivers, the two
   functions the Edge Functions call

Then confirm the tiers are sane:

```sql
select assert_tiers_sane((select id from seasons where is_current and sport='softball'));
```

It either returns `tiers ok for 2027-spring` or raises. It checks two things:
no two tiers cover the same group size (which would make the price depend on
row order), and no group size from 1 to 40 is left without a price.

**Check the prices before you open sign-ups.** I seeded last summer's published
numbers, because those are the only real ones I had:

| Group size | Per player | Tier |
|---|---|---|
| 1 | $85.00 | Individual |
| 2-5 | $81.60 | Small group, 4% off |
| 6-15 | $78.20 | Large group, 8% off |
| 16+ | $72.25 | Full team, 15% off |

You said $80 earlier, so if that is the real 2027 number, change it now:

```sql
update pricing_tiers set price_cents = 8000
 where season_id = (select id from seasons where is_current and sport='softball')
   and min_players = 1;
```

Prices are per season, so rolling over a season never rewrites what past
players were charged.

---

## 2. Stripe account

1. Create the account, connect the bank.
2. Apply for the 501(c)(3) rate. It is not published, so it takes a support
   request with your determination letter. Worth doing before volume arrives.
3. Stay in **test mode** until the end of this document.

You do **not** create a product or a payment link. The Edge Function builds the
line item each time, which is how group pricing works at all.

---

## 3. Secrets

Supabase dashboard > Edge Functions > Secrets:

| Name | Value |
|---|---|
| `STRIPE_SECRET_KEY` | `sk_test_...` for now |
| `STRIPE_WEBHOOK_SECRET` | `whsec_...`, from step 5 |
| `SITE_URL` | `https://raneill26.github.io/DurhamSoftballWebsite` until DNS cutover, see below |

`SITE_URL` is only used to build Stripe's return URLs: after paying, people land on
`SITE_URL/register.html?paid=1&group=...`. Point it at a domain the new site does not
serve yet and the payer gets dropped on the old WordPress site, having paid, with no
confirmation and no way back.

`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are injected automatically.

**The service_role key must never appear in `assets/js/config.js`.** It bypasses
every row level security rule in the project. It belongs only in Edge Function
secrets, which the browser cannot read.

---

## 4. Deploy the functions

```bash
cd ~/Desktop/"Current Projects"/DurhamSoftballSite
supabase functions deploy create-checkout
supabase functions deploy stripe-webhook --no-verify-jwt
```

`--no-verify-jwt` on the webhook only. Stripe cannot send a Supabase JWT, so
the function would reject every call. Its own defence is the Stripe signature
check, which is stricter than a JWT would have been: it covers the exact bytes
of the body and rejects anything older than five minutes.

---

## 5. Webhook endpoint

Stripe dashboard > Developers > Webhooks > Add endpoint:

- URL: `https://<your-project>.supabase.co/functions/v1/stripe-webhook`
- Event: `checkout.session.completed`

Copy the signing secret it gives you into `STRIPE_WEBHOOK_SECRET`, then
redeploy the webhook function so it picks the secret up.

---

## 6. Test before going live

With test mode still on, card `4242 4242 4242 4242`, any future expiry, any CVC.

Run through:

- an individual, expect $85.00
- a group of 3, expect $244.80
- a group of 8, expect $625.60
- a full team of 16, expect $1,156.00

After each, check:

```sql
select g.payer_name, g.size, g.tier_label, g.total_cents, g.status, g.paid_at,
       count(*) filter (where p.waiver_pending) as waivers_outstanding
from registration_groups g
join players p on p.group_id = g.id
group by g.id order by g.created_at desc;
```

`status` should flip to `paid` on its own within a second or two of checkout.
If it stays `pending`, the webhook is not arriving: check its delivery log in
Stripe, which shows the response body.

---

## 7. Going live

Nothing here is optional and nothing here is reversible by itself, so do the
whole list in one sitting rather than half now and half later.

Sandbox and live are separate worlds in Stripe. Every credential and every URL
has a test version and a live version, and they do not interoperate.

- [ ] **Verify the business** in Stripe. Nothing live works until this clears,
      and it is not instant.
- [ ] **`STRIPE_SECRET_KEY`** to the live `sk_live_...`
- [ ] **New live webhook endpoint.** The sandbox one does not carry over.
      Same URL, same `checkout.session.completed` event, created in live mode.
- [ ] **`STRIPE_WEBHOOK_SECRET`** to the live endpoint's `whsec_...`
- [ ] **`DONATE_URL` in `assets/js/config.js`** to the live donation link.
      It currently holds a `buy.stripe.com/test_...` link. **Real cards decline
      against a test link**, silently as far as the donor is concerned, so
      every genuine donation fails until this is swapped. Recreate the
      "Customers choose what to pay" link in live mode and paste the new URL.
- [ ] **Redeploy both functions**, so they pick up the new secrets:
      ```bash
      npx supabase@latest functions deploy create-checkout
      npx supabase@latest functions deploy stripe-webhook --no-verify-jwt
      ```
- [ ] **Push the site**, since `config.js` changed. Bump the cache stamp first
      or browsers keep serving the old donate URL.
- [ ] **Clear the test data.** Admin registration tab, Clear the player base.
      It removes test players, groups and signatures together.
- [ ] **One real payment**, your own card, smallest tier. Confirm it lands in
      the live dashboard and that the group flips to `paid` on its own. Refund
      it afterwards from Stripe.

The failure mode for most of these is silence. A test key with a live webhook
secret fails the signature check, which is loud and good. A test donation link
on a live site just declines people, which nobody reports, they only stop
donating.

---

## How the money and the people stay together

The WooCommerce flow needed a Google Sheet because Stripe knew how many people
were paid for and the league did not know who they were.

Here the group is created in the database first, with a real player row per
person. The browser then sends only the group id to `create-checkout`, which
looks the price up itself and sets `client_reference_id` to that group id. When
Stripe reports the payment, the webhook reads that id back and marks the group
and every player in it paid.

So the browser never sends an amount. If it could, it could send zero.

## Why teammates sign their own waivers

The payer signs only their own. Everyone they add is created with
`waiver_pending` and a single use token, and signs from their own link.

Under ESIGN and UETA a signature has to be the signer's own act. A waiver the
organiser clicked through on someone else's behalf is worth very little if
anybody is ever hurt, which is the one situation it exists for. The Woo flow
had the same shape, emailing the JotForm separately after rosters were set.

---

## At DNS cutover, do this

When durhamsoftball.com starts pointing at GitHub Pages:

1. Change the `SITE_URL` secret to `https://durhamsoftball.com`
2. Redeploy both functions so they are certainly reading the new value:
   ```bash
   supabase functions deploy create-checkout
   supabase functions deploy stripe-webhook --no-verify-jwt
   ```
3. Run one test checkout and confirm Stripe returns you to the new domain

Miss step 1 and checkout keeps working, which is the problem: payments succeed and
every payer is returned to a GitHub Pages URL instead of the league's own domain.
Nothing errors, so nothing tells you.

CORS needs no change. Both `raneill26.github.io` and `durhamsoftball.com` are already
in `ALLOWED_ORIGINS` in `create-checkout`.

## Still to build

- Group mode in `register.html` (teammate rows, live total)
- The page a teammate signs their waiver on
- Admin Groups view and a pricing tier editor
- Sending the waiver emails. Supabase has no mailer, so this needs either an
  email provider or, to start, the admin copying links out of the Groups view
