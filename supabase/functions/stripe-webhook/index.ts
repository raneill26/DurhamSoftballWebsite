// ===========================================================================
// stripe-webhook
//
// Stripe tells us a checkout completed; we mark the group and every player in
// it as paid. This is the piece that removes reconciling payments by hand.
//
// SECURITY: anybody can POST to this URL, so the signature check is the whole
// defence. Without it, a stranger could mark any group paid by guessing a
// group id. Never relax it, and never move the mark-paid call above it.
//
// Secrets:
//   STRIPE_WEBHOOK_SECRET   whsec_...  from the Stripe webhook endpoint page
// Provided automatically by Supabase:
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
//
// Deploy, with JWT checking OFF so Stripe can reach it:
//   supabase functions deploy stripe-webhook --no-verify-jwt
//
// Then in Stripe: Developers > Webhooks > Add endpoint
//   URL    https://<project>.supabase.co/functions/v1/stripe-webhook
//   Event  checkout.session.completed
// ===========================================================================

const TOLERANCE_SECONDS = 300; // reject anything older than 5 minutes

function hex(buf: ArrayBuffer): string {
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/** Constant time compare, so a wrong signature cannot be found a byte at a time. */
function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

async function verify(payload: string, header: string, secret: string): Promise<boolean> {
  // Header looks like: t=1700000000,v1=abc...,v1=def...
  const parts = Object.create(null) as Record<string, string[]>;
  for (const piece of header.split(",")) {
    const i = piece.indexOf("=");
    if (i < 0) continue;
    const k = piece.slice(0, i).trim();
    const v = piece.slice(i + 1).trim();
    (parts[k] ||= []).push(v);
  }

  const t = parts["t"]?.[0];
  const sigs = parts["v1"] || [];
  if (!t || !sigs.length) return false;

  // Replay window. A captured webhook replayed tomorrow is rejected.
  const age = Math.floor(Date.now() / 1000) - parseInt(t, 10);
  if (!Number.isFinite(age) || Math.abs(age) > TOLERANCE_SECONDS) return false;

  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const mac = hex(
    await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`${t}.${payload}`)),
  );

  // Stripe may send several during a secret rotation; any valid one passes.
  return sigs.some((s) => safeEqual(s, mac));
}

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
  if (!r.ok) throw new Error(body?.message || `${fn} failed (${r.status})`);
  return body;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("POST only", { status: 405 });

  const secret = Deno.env.get("STRIPE_WEBHOOK_SECRET");
  if (!secret) {
    console.error("STRIPE_WEBHOOK_SECRET is not set");
    return new Response("not configured", { status: 503 });
  }

  // The raw body, byte for byte. Parsing it first would change the bytes and
  // the signature would never match.
  const raw = await req.text();
  const sig = req.headers.get("stripe-signature") || "";

  if (!(await verify(raw, sig, secret))) {
    console.warn("rejected a webhook with a bad or stale signature");
    return new Response("bad signature", { status: 400 });
  }

  let event: { type?: string; data?: { object?: Record<string, unknown> } };
  try {
    event = JSON.parse(raw);
  } catch {
    return new Response("bad json", { status: 400 });
  }

  try {
    if (event.type === "checkout.session.completed") {
      const s = event.data?.object || {};
      const groupId = (s.client_reference_id as string) ||
        ((s.metadata as Record<string, string>)?.group_id ?? "");

      if (!groupId) {
        // Not one of ours: a payment link or a session made elsewhere. Say OK
        // so Stripe stops retrying something we will never handle.
        console.log("completed session with no group id, ignoring", s.id);
        return new Response("ignored", { status: 200 });
      }

      // Only mark paid when the money actually arrived. A session can complete
      // with payment_status unpaid on delayed methods.
      if (s.payment_status !== "paid") {
        console.log("session complete but not paid yet", s.id, s.payment_status);
        return new Response("not paid yet", { status: 200 });
      }

      // Idempotent on the database side: Stripe retries, and marking twice
      // must not double anything.
      const changed = await rpc("mark_group_paid", {
        p_group: groupId,
        p_session: s.id,
        p_amount_total: s.amount_total ?? null,
      });
      console.log("group", groupId, changed ? "marked paid" : "was already paid");
    }

    // Anything else is fine and uninteresting. 200 keeps Stripe from retrying.
    return new Response("ok", { status: 200 });
  } catch (e) {
    // A 500 makes Stripe retry, which is what we want for a transient fault.
    console.error("webhook handler failed", e);
    return new Response("handler error", { status: 500 });
  }
});
