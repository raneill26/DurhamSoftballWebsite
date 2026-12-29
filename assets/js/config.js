/* ==========================================================================
   Durham Softball - runtime config

   The Supabase ANON key is meant to be public. It is safe here ONLY because
   every table has Row Level Security on with no policies, so all access runs
   through the SECURITY DEFINER functions in supabase/schema.sql.
   NEVER put the service_role key in this file.

   Leave values blank and the site still works: registration, waiver, and
   attendance show a "not connected yet" state instead of breaking.
   ========================================================================== */
window.DS_CONFIG = {
  // Supabase > Project Settings > Data API
  SUPABASE_URL: 'https://grlcweyhzvzceftdkxop.supabase.co',
  SUPABASE_ANON_KEY: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImdybGN3ZXloenZ6Y2VmdGRreG9wIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODYyODU5MjgsImV4cCI6MjEwMTg2MTkyOH0.fh7Q3xZZtixmmONcMFkdsYlTPb7LadOgLiFy19Q8J7k',

  /* ---------------- Registration fee ----------------
     There is no fee setting here any more, on purpose.

     The price lives in the pricing_tiers table and is edited on the admin
     groups tab. The create-checkout Edge Function reads it from there and
     builds the Stripe session server side, so the browser never names an
     amount. A page that can send its own price can send zero.

     The REGISTRATION_FEE_* values that used to sit here were removed because
     nothing read them and both were wrong: they said PayPal after the switch
     to Stripe, and $80 when the tiers say $85. A stale number in a config
     file is worse than no number, because it is the first place someone
     looks. To change what players pay, use the admin. */

  /* Donations only, and deliberately separate from registration: a donation
     is not a registration payment and the two must never reconcile together.
     Registration goes through the Edge Function, this is a plain Stripe
     payment link set to "Customers choose what to pay".

     NOTE the test_ in this URL. It is a sandbox link, so real cards are
     declined. Replace it with the live link before opening donations, at the
     same time as the live secret key. */
  DONATE_URL: 'https://buy.stripe.com/test_00w3co8wK88P90L7te0Jq00',

  /* FALLBACK ONLY. The live season comes from the database: whichever season
     is marked Live on the admin Seasons tab. This value is used only when that
     lookup fails, so the site still renders something instead of going blank.
     You do not need to edit it when rolling into a new season. */
  // Which league this site is. Scopes every season lookup, so the two
  // sites can share one Supabase project without seeing each other.
  SPORT: 'softball',

  CURRENT_SEASON: '2026-summer',
  WAIVER_VERSION: '2026-v2'
};

// fix champtions hall
// golive on stripe

// test attendance thing
// go live