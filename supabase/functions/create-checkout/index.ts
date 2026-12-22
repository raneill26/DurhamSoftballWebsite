// ===========================================================================
// create-checkout
//
// Takes a registration group id, recomputes the total from the database, and
// returns a Stripe Checkout URL.
//
// THE ONE RULE: the browser sends an id, never a price. Everything about the
// amount is looked up here, server side, with the service_role key. A page
// that can post its own total is a page that can post $0.
//
// Secrets (Supabase dashboard > Edge Functions > Secrets, never in config.js):
//   STRIPE_SECRET_KEY   sk_test_... while testing, sk_live_... when real
//   SITE_URL            https://durhamsoftball.com   (where Stripe sends them back)
// Provided automatically by Supabase:
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
//
// Deploy:  supabase functions deploy create-checkout
// ===========================================================================

const ALLOWED_ORIGINS = [
  "https://durhamsoftball.com",
  "https://www.durhamsoftball.com",
  "https://raneill26.github.io",
  "http://localhost:8000",
];

function corsHeaders(origin: string | null): Record<string, string> {
  // Echo the origin only when we recognise it. A blanket "*" would let any
  // site start a checkout in the league's name.
  const allow = origin && ALLOWED_ORIGINS.includes(origin) ? origin : ALLOWED_ORIGINS[0];
  return {
    "Access-Control-Allow-Origin": allow,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

function json(body: unknown, status: number, origin: string | null) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(origin), "Content-Type": "application/json" },
  });
}

/** Call a SECURITY DEFINER function with the service_role key. */
async function rpc(fn: string, args: Record<string, unknown>) {
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const r = await fetch(`${url}/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      apikey: key,
      Authorization: `Bearer ${key}`,
    },
    body: JSON.stringify(args),
  });
  const body = await r.json().catch(() => null);
  if (!r.ok) {
    throw new Error(body?.message || `${fn} failed (${r.status})`);
  }
  return body;
}

Deno.serve(async (req) => {
  const origin = req.headers.get("origin");

  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders(origin) });
  }
  if (req.method !== "POST") {
    return json({ error: "POST only" }, 405, origin);
  }

  try {
    const { group_id } = await req.json().catch(() => ({}));
    if (!group_id || !/^[0-9a-f-]{36}$/i.test(String(group_id))) {
      return json({ error: "A valid group id is required." }, 400, origin);
    }

    // Authoritative figures. This also re-prices the group and its pending
    // registrations, so a tier edited between the form and checkout wins.
    const rows = await rpc("group_for_checkout", { p_group: group_id });
    const g = Array.isArray(rows) ? rows[0] : rows;
    if (!g) return json({ error: "That registration group was not found." }, 404, origin);

    const site = (Deno.env.get("SITE_URL") || ALLOWED_ORIGINS[0]).replace(/\/$/, "");
    const stripeKey = Deno.env.get("STRIPE_SECRET_KEY");
    if (!stripeKey) return json({ error: "Checkout is not configured yet." }, 503, origin);

    // Form-encoded, which is what the Stripe API takes. Built by hand rather
    // than pulling in the SDK, so there is no dependency to drift.
    const form = new URLSearchParams();
    form.set("mode", "payment");
    form.set("client_reference_id", g.group_id);
    form.set("customer_email", g.payer_email);
    form.set("success_url", `${site}/register.html?paid=1&group=${g.group_id}`);
    form.set("cancel_url", `${site}/register.html?cancelled=1&group=${g.group_id}`);
    form.set("metadata[group_id]", g.group_id);
    form.set("metadata[season_id]", g.season_id);
    form.set("metadata[size]", String(g.size));

    form.set("line_items[0][quantity]", String(g.size));
    form.set("line_items[0][price_data][currency]", "usd");
    form.set("line_items[0][price_data][unit_amount]", String(g.price_cents));
    form.set(
      "line_items[0][price_data][product_data][name]",
      `Durham Softball registration, ${g.season_id}`,
    );
    form.set(
      "line_items[0][price_data][product_data][description]",
      g.size === 1 ? "One player" : `${g.size} players, ${g.tier_label}`,
    );

    const r = await fetch("https://api.stripe.com/v1/checkout/sessions", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${stripeKey}`,
        "Content-Type": "application/x-www-form-urlencoded",
        // Stripe deduplicates on this, so a double click cannot make two
        // sessions for the same group.
        "Idempotency-Key": `grp_${g.group_id}_${g.total_cents}`,
      },
      body: form,
    });
    const session = await r.json();
    if (!r.ok) {
      console.error("stripe error", session);
      return json({ error: session?.error?.message || "Stripe refused the request." }, 502, origin);
    }

    return json(
      { url: session.url, total_cents: g.total_cents, size: g.size, tier: g.tier_label },
      200,
      origin,
    );
  } catch (e) {
    // The message from a raise exception in Postgres is written for a person,
    // so it is safe and useful to pass through.
    console.error(e);
    return json({ error: (e as Error).message || "Could not start checkout." }, 400, origin);
  }
});
