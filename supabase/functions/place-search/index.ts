// EcoWell place-search Edge Function: "Add a place" search, like Google
// Maps. The Google key stays here (secret GOOGLE_PLACES_KEY), never in the
// app. Signed-in users only (Supabase checks the JWT before this runs).
//
// POST { "action": "search", "query": "...", "lat": 6.95, "lng": 126.21,
//        "sessionToken": "..." }
//   -> { "suggestions": [{ "placeId", "name", "address", "distanceMeters" }] }
// POST { "action": "details", "placeId": "...", "sessionToken": "..." }
//   -> { "placeId", "name", "address", "lat", "lng" }
//
// Uses Places API (New): Autocomplete, then Place Details with the same
// session token (one billed session per search).

const KEY = Deno.env.get("GOOGLE_PLACES_KEY") ?? "";
const PLACES = "https://places.googleapis.com/v1";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function num(v: unknown): number | null {
  return typeof v === "number" && Number.isFinite(v) ? v : null;
}

function str(v: unknown, max: number): string {
  return typeof v === "string" ? v.trim().slice(0, max) : "";
}

async function search(body: Record<string, unknown>): Promise<Response> {
  const query = str(body.query, 100);
  if (query.length < 2) return json({ suggestions: [] });
  const lat = num(body.lat);
  const lng = num(body.lng);
  const request: Record<string, unknown> = {
    input: query,
    includedRegionCodes: ["ph"],
    languageCode: "en",
    sessionToken: str(body.sessionToken, 100) || undefined,
  };
  if (lat !== null && lng !== null) {
    // Prefer places near the person (soft: farther ones still appear).
    request.locationBias = {
      circle: { center: { latitude: lat, longitude: lng }, radius: 20000 },
    };
    request.origin = { latitude: lat, longitude: lng };
  }
  const res = await fetch(`${PLACES}/places:autocomplete`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-Goog-Api-Key": KEY,
      "X-Goog-FieldMask":
        "suggestions.placePrediction.placeId," +
        "suggestions.placePrediction.structuredFormat," +
        "suggestions.placePrediction.distanceMeters",
    },
    body: JSON.stringify(request),
  });
  if (!res.ok) {
    console.error("autocomplete", res.status, await res.text());
    return json({ code: "search_failed", error: "Search failed." }, 502);
  }
  const data = await res.json();
  // deno-lint-ignore no-explicit-any
  const suggestions = (data.suggestions ?? []).flatMap((s: any) => {
    const p = s.placePrediction;
    if (!p?.placeId) return [];
    return [{
      placeId: p.placeId,
      name: p.structuredFormat?.mainText?.text ?? "",
      address: p.structuredFormat?.secondaryText?.text ?? "",
      distanceMeters: num(p.distanceMeters),
    }];
  });
  return json({ suggestions });
}

async function details(body: Record<string, unknown>): Promise<Response> {
  const placeId = str(body.placeId, 300);
  if (!/^[A-Za-z0-9_-]+$/.test(placeId)) {
    return json({ code: "bad_request", error: "Missing place." }, 400);
  }
  const token = str(body.sessionToken, 100);
  const url = new URL(`${PLACES}/places/${placeId}`);
  url.searchParams.set("languageCode", "en");
  if (token) url.searchParams.set("sessionToken", token);
  const res = await fetch(url, {
    headers: {
      "X-Goog-Api-Key": KEY,
      "X-Goog-FieldMask": "id,displayName,location,formattedAddress",
    },
  });
  if (!res.ok) {
    console.error("details", res.status, await res.text());
    return json({ code: "details_failed", error: "Place not found." }, 502);
  }
  const p = await res.json();
  const lat = num(p.location?.latitude);
  const lng = num(p.location?.longitude);
  if (lat === null || lng === null) {
    return json({ code: "no_location", error: "Place has no location." }, 502);
  }
  return json({
    placeId: p.id ?? placeId,
    name: p.displayName?.text ?? "",
    address: p.formattedAddress ?? "",
    lat,
    lng,
  });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return json({ code: "method_not_allowed", error: "Use POST." }, 405);
  }
  if (!KEY) {
    return json({ code: "not_configured", error: "Search is not set up." }, 500);
  }
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ code: "bad_request", error: "Send JSON." }, 400);
  }
  try {
    return body.action === "details" ? await details(body) : await search(body);
  } catch (e) {
    console.error("place-search", e);
    return json({ code: "failed", error: "Search failed." }, 500);
  }
});
