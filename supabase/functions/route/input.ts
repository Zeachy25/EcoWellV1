// Input checks for the `route` Edge Function. Kept apart from index.ts
// (which starts the server when imported) so input_test.ts can test them.

export type RouteMode = "walking" | "cycling";

export interface Point {
  lat: number;
  lng: number;
}

export interface RouteRequest {
  origin: Point;
  destination: Point;
  mode: RouteMode;
}

/** Walking and cycling only: a longer trip is not a green-space walk. */
export const MAX_TRIP_KM = 100;

/** Only the fields the app reads (Google bills by field mask tier). */
export const FIELD_MASK = [
  "routes.distanceMeters",
  "routes.duration",
  "routes.polyline.encodedPolyline",
  "routes.legs.steps.distanceMeters",
  "routes.legs.steps.staticDuration",
  "routes.legs.steps.polyline.encodedPolyline",
  "routes.legs.steps.navigationInstruction",
].join(",");

/** A coordinate from the request, or null when missing or out of range. */
export function parsePoint(value: unknown): Point | null {
  if (!value || typeof value !== "object") return null;
  const v = value as Record<string, unknown>;
  const lat = v.lat;
  const lng = v.lng;
  if (typeof lat !== "number" || typeof lng !== "number") return null;
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
  return { lat, lng };
}

/** The request body, or null when any field is missing or invalid. */
export function parseRouteRequest(value: unknown): RouteRequest | null {
  if (!value || typeof value !== "object") return null;
  const v = value as Record<string, unknown>;
  const origin = parsePoint(v.origin);
  const destination = parsePoint(v.destination);
  const mode = v.mode ?? "walking";
  if (!origin || !destination) return null;
  if (mode !== "walking" && mode !== "cycling") return null;
  return { origin, destination, mode };
}

/** Straight-line distance in kilometres (haversine). */
export function distanceKm(a: Point, b: Point): number {
  const rad = Math.PI / 180;
  const dLat = (b.lat - a.lat) * rad;
  const dLng = (b.lng - a.lng) * rad;
  const h = Math.sin(dLat / 2) ** 2 +
    Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLng / 2) ** 2;
  return 2 * 6371 * Math.asin(Math.min(1, Math.sqrt(h)));
}

/** The body for Google's `directions/v2:computeRoutes`. */
export function googleRequestBody(req: RouteRequest): Record<string, unknown> {
  const waypoint = (p: Point) => ({
    location: { latLng: { latitude: p.lat, longitude: p.lng } },
  });
  return {
    origin: waypoint(req.origin),
    destination: waypoint(req.destination),
    travelMode: req.mode === "cycling" ? "BICYCLE" : "WALK",
    languageCode: "en",
    units: "METRIC",
  };
}
