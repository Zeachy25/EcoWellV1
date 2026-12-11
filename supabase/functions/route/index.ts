// EcoWell directions Edge Function (Google Routes API).
//
// The app calls this with the signed-in user's JWT and two coordinates. The
// function verifies the user, checks the request, applies a daily per-user
// limit, then calls Google's computeRoutes with the key from Supabase
// secrets. Google's JSON is returned as-is; the app parses it
// (parseGoogleRoute in google_routes_service.dart). The key is never sent to
// the app, so it cannot be pulled out of the APK.

import {
  createClient,
  type SupabaseClient,
} from "https://esm.sh/@supabase/supabase-js@2";

import {
  distanceKm,
  FIELD_MASK,
  googleRequestBody,
  MAX_TRIP_KM,
  parseRouteRequest,
} from "./input.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const GOOGLE_ROUTES_KEY = Deno.env.get("GOOGLE_ROUTES_KEY") ?? "";
const DAILY_LIMIT = Number(Deno.env.get("ROUTE_DAILY_LIMIT") ?? "150");
const GOOGLE_URL = "https://routes.googleapis.com/directions/v2:computeRoutes";
const GOOGLE_TIMEOUT_MS = 15_000;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

function unavailable(): Response {
  return json(
    { code: "route_unavailable", error: "Directions are unavailable." },
    503,
  );
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }
  if (request.method !== "POST") {
    return json({ code: "method_not_allowed", error: "Method not allowed" }, 405);
  }

  const authHeader = request.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) {
    return json({ code: "unauthorized", error: "Please sign in first." }, 401);
  }

  const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: { user }, error: authError } = await admin.auth.getUser(token);
  if (authError || !user) {
    return json({ code: "unauthorized", error: "Your session has expired." }, 401);
  }

  let raw: unknown;
  try {
    raw = await request.json();
  } catch {
    return json({ code: "invalid_json", error: "Invalid request." }, 400);
  }

  const req = parseRouteRequest(raw);
  if (!req) {
    return json({ code: "invalid_request", error: "Invalid request." }, 400);
  }
  if (distanceKm(req.origin, req.destination) > MAX_TRIP_KM) {
    return json(
      { code: "too_far", error: "This place is too far for directions." },
      400,
    );
  }

  if (!GOOGLE_ROUTES_KEY) {
    console.error("GOOGLE_ROUTES_KEY is not set");
    return unavailable();
  }

  // Fails closed: without the limit one account could run up the bill.
  const quota = await takeQuota(admin, user.id);
  if (quota === "limited") {
    return json(
      {
        code: "rate_limited",
        error: "You have reached today's directions limit.",
      },
      429,
    );
  }
  if (quota === "failed") return unavailable();

  let google: Response;
  try {
    google = await fetch(GOOGLE_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-Goog-Api-Key": GOOGLE_ROUTES_KEY,
        "X-Goog-FieldMask": FIELD_MASK,
      },
      body: JSON.stringify(googleRequestBody(req)),
      signal: AbortSignal.timeout(GOOGLE_TIMEOUT_MS),
    });
  } catch (error) {
    console.error("Google Routes request failed", error);
    await refundQuota(admin, user.id);
    const timedOut = error instanceof DOMException &&
      error.name === "TimeoutError";
    return timedOut
      ? json({ code: "timeout", error: "Directions took too long." }, 504)
      : unavailable();
  }

  const text = await google.text();
  if (!google.ok) {
    // The body can echo request details; log it here, never return it.
    console.error(`Google Routes error ${google.status}: ${text}`);
    await refundQuota(admin, user.id);
    // 400 is a bad request or an invalid key (no route is 200 with {}),
    // 403 a key that is not allowed: both are set-up problems.
    if (google.status === 429) {
      return json({ code: "route_busy", error: "Directions are busy." }, 503);
    }
    return unavailable();
  }

  // {} (no routes) is a valid answer; the app shows "No route was found".
  return new Response(text, {
    status: 200,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
});

type QuotaResult = "ok" | "limited" | "failed";

async function takeQuota(
  admin: SupabaseClient,
  userId: string,
): Promise<QuotaResult> {
  const { data: allowed, error } = await admin.rpc("consume_route_quota", {
    p_user_id: userId,
    p_limit: DAILY_LIMIT,
  });
  if (error) {
    console.error("Route quota check failed", error);
    return "failed";
  }
  return allowed ? "ok" : "limited";
}

async function refundQuota(admin: SupabaseClient, userId: string) {
  const { error } = await admin.rpc("refund_route_quota", {
    p_user_id: userId,
  });
  if (error) console.error("Route quota refund failed", error);
}
