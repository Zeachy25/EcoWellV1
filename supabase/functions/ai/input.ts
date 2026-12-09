// Input checks for the `ai` Edge Function. Kept apart from index.ts (which
// starts the server when imported) so input_test.ts can test them.

const CRISIS_PATTERNS = [
  /suicid/i,
  /kill(ing)? myself/i,
  /end(ing)? my life/i,
  /self[-\s]?harm/i,
  /hurt(ing)? myself/i,
  /don'?t want to (live|be alive)/i,
  /better off dead/i,
  /no reason to live/i,
  /magpakamatay/i,
  /patayin (ang )?sarili/i,
  /saktan (ang )?sarili/i,
  /(ayoko|ayaw ko) nang mabuhay/i,
];

/** True when the message talks about self-harm or suicide (EN / Filipino). */
export function isCrisis(text: string): boolean {
  return CRISIS_PATTERNS.some((pattern) => pattern.test(text));
}

/** A finished visit, as the app sends it for the post-visit summary. */
export interface VisitForSummary {
  visitId: string;
  placeName: string;
  preScore: number;
  postScore: number;
  quietRating: number | null;
  minutes: number;
  weather: string | null;
}

/** Trimmed text cut to [max] characters, or null when empty or not text. */
export function shortText(value: unknown, max: number): string | null {
  if (typeof value !== "string") return null;
  const text = value.trim().slice(0, max);
  return text ? text : null;
}

/** A whole number in [min, max], or null. */
export function intIn(value: unknown, min: number, max: number): number | null {
  if (typeof value !== "number" || !Number.isFinite(value)) return null;
  const n = Math.round(value);
  return n >= min && n <= max ? n : null;
}

/** The visit from the request, or null when any field is missing or invalid. */
export function parseVisit(value: unknown): VisitForSummary | null {
  if (!value || typeof value !== "object") return null;
  const v = value as Record<string, unknown>;
  const visitId = shortText(v.visit_id, 64);
  const placeName = shortText(v.place_name, 100);
  const preScore = intIn(v.pre_score, 0, 16);
  const postScore = intIn(v.post_score, 0, 16);
  const minutes = intIn(v.minutes, 0, 24 * 60);
  if (
    !visitId || !placeName || preScore === null || postScore === null ||
    minutes === null
  ) {
    return null;
  }
  return {
    visitId,
    placeName,
    preScore,
    postScore,
    quietRating: intIn(v.quiet_rating, 1, 5),
    minutes,
    weather: shortText(v.weather, 100),
  };
}

/** Up to 5 place names, each at most 100 characters. */
export function nearbyNames(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value
    .filter((item): item is string => typeof item === "string")
    .map((item) => item.trim().slice(0, 100))
    .filter(Boolean)
    .slice(0, 5);
}

/** PSS-4 level words, the same bands as the app (0-5, 6-10, 11-16). */
export function stressLevel(score: number): "Low" | "Moderate" | "High" {
  return score <= 5 ? "Low" : score <= 10 ? "Moderate" : "High";
}
