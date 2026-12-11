// Run: deno test supabase/functions
import {
  assert,
  assertEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";

import {
  distanceKm,
  googleRequestBody,
  parsePoint,
  parseRouteRequest,
} from "./input.ts";

const mati = { lat: 6.9551, lng: 126.2166 };
const park = { lat: 6.9602, lng: 126.2201 };

Deno.test("a complete request is accepted", () => {
  assertEquals(
    parseRouteRequest({ origin: mati, destination: park, mode: "cycling" }),
    { origin: mati, destination: park, mode: "cycling" },
  );
});

Deno.test("mode defaults to walking", () => {
  assertEquals(
    parseRouteRequest({ origin: mati, destination: park })?.mode,
    "walking",
  );
});

Deno.test("driving and unknown modes are refused", () => {
  assertEquals(
    parseRouteRequest({ origin: mati, destination: park, mode: "driving" }),
    null,
  );
  assertEquals(
    parseRouteRequest({ origin: mati, destination: park, mode: 3 }),
    null,
  );
});

Deno.test("bad coordinates are refused", () => {
  assertEquals(parsePoint({ lat: 91, lng: 0 }), null);
  assertEquals(parsePoint({ lat: 0, lng: -181 }), null);
  assertEquals(parsePoint({ lat: "6.9", lng: 126 }), null);
  assertEquals(parsePoint({ lat: NaN, lng: 126 }), null);
  assertEquals(parsePoint(null), null);
  assertEquals(parseRouteRequest({ origin: mati }), null);
  assertEquals(parseRouteRequest("not an object"), null);
});

Deno.test("distance is measured in kilometres", () => {
  const km = distanceKm(mati, park);
  assert(km > 0.6 && km < 0.8, `expected about 0.7 km, got ${km}`);
  // Mati to Davao City is far more than a walk.
  assert(distanceKm(mati, { lat: 7.0731, lng: 125.6128 }) > 60);
});

Deno.test("Google request uses lat/lng waypoints and the travel mode", () => {
  const body = googleRequestBody({
    origin: mati,
    destination: park,
    mode: "cycling",
  });
  assertEquals(body.travelMode, "BICYCLE");
  assertEquals(body.origin, {
    location: { latLng: { latitude: 6.9551, longitude: 126.2166 } },
  });
  assertEquals(
    googleRequestBody({ origin: mati, destination: park, mode: "walking" })
      .travelMode,
    "WALK",
  );
});
