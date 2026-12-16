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

  /* ---------------- Registration fee checkout ----------------
     Public URLs, nothing secret. The button opens these in a NEW TAB, so the
     confirmation page stays behind it. Going out to a payment page is a one
     way trip and the player needs their confirmation to still be there.

     PROVIDER decides whether we attach the player's details to the link:
       'stripe'  append client_reference_id and prefilled_email (see below)
       'paypal'  send the URL exactly as written, since PayPal.me ignores
                 query parameters and would just carry them along uselessly
       ''        no payment button at all

     TO SWITCH TO STRIPE, change two lines:
       1. PROVIDER to 'stripe'
       2. URL to the Payment Link, e.g. 'https://buy.stripe.com/xxxxxxxx'
     Nothing else changes. Leave the PayPal URL below in place until the
     Stripe link actually exists, so opening day cannot land on a dead link.

     Create the link in Stripe: Payment links > New > one-off, $80, and turn
     ON "Collect customer name". Do NOT set a redirect; the default hosted
     confirmation page is correct here, since the player came from a tab we
     kept open.

     What Stripe gives back: client_reference_id is the player's database id,
     so every payment reconciles to a registration without reading notes.
     It accepts letters, numbers, dashes and underscores only, up to 200
     characters. An invalid value is silently dropped rather than erroring,
     which is why buildPayUrl() in register.html strips it rather than
     trusting it. */
  REGISTRATION_FEE_PROVIDER: 'paypal',
  REGISTRATION_FEE_URL: 'https://paypal.me/plaync/80USD',
  REGISTRATION_FEE_AMOUNT: '$80',
  REGISTRATION_FEE_LABEL: '$80 registration fee',

  /* Deliberately a different link from the fee above. A donation is not a
     registration payment and the two should never reconcile together. */
  DONATE_URL: 'https://paypal.me/plaync',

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
