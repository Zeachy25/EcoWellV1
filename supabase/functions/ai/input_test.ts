// Run: deno test supabase/functions
import {
  assertEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";

import {
  intIn,
  isCrisis,
  nearbyNames,
  parseVisit,
  stressLevel,
} from "./input.ts";

Deno.test("crisis language is caught in English and Filipino", () => {
  assertEquals(isCrisis("I want to end my life"), true);
  assertEquals(isCrisis("thinking about self-harm"), true);
  assertEquals(isCrisis("gusto ko nang magpakamatay"), true);
  assertEquals(isCrisis("ayoko nang mabuhay"), true);
});

Deno.test("ordinary stress talk is not a crisis", () => {
  assertEquals(isCrisis("work is killing me with deadlines"), false);
  assertEquals(isCrisis("I feel stressed and tired"), false);
});

const goodVisit = {
  visit_id: "3f2b8c1e-9a4d-4e7f-b2c6-0d1e2f3a4b5c",
  place_name: "La Mesa Eco Park",
  pre_score: 11,
  post_score: 6,
  quiet_rating: 4,
  minutes: 35,
  weather: "29°C, partly cloudy",
};

Deno.test("a complete visit is accepted", () => {
  assertEquals(parseVisit(goodVisit), {
    visitId: goodVisit.visit_id,
    placeName: "La Mesa Eco Park",
    preScore: 11,
    postScore: 6,
    quietRating: 4,
    minutes: 35,
    weather: "29°C, partly cloudy",
  });
});

Deno.test("PSS-4 scores outside 0-16 are refused", () => {
  assertEquals(parseVisit({ ...goodVisit, pre_score: 17 }), null);
  assertEquals(parseVisit({ ...goodVisit, post_score: -1 }), null);
  assertEquals(parseVisit({ ...goodVisit, post_score: "6" }), null);
});

Deno.test("a missing place or visit id is refused", () => {
  assertEquals(parseVisit({ ...goodVisit, place_name: "  " }), null);
  assertEquals(parseVisit({ ...goodVisit, visit_id: undefined }), null);
  assertEquals(parseVisit(null), null);
});

Deno.test("an out-of-range quiet rating is dropped, not fatal", () => {
  assertEquals(parseVisit({ ...goodVisit, quiet_rating: 9 })?.quietRating, null);
});

Deno.test("intIn rounds and checks the range", () => {
  assertEquals(intIn(3.6, 0, 4), 4);
  assertEquals(intIn(5, 0, 4), null);
  assertEquals(intIn(Number.NaN, 0, 4), null);
});

Deno.test("nearby names are capped at 5 and trimmed", () => {
  const names = nearbyNames([" A ", "", 3, "B", "C", "D", "E", "F"]);
  assertEquals(names, ["A", "B", "C", "D", "E"]);
  assertEquals(nearbyNames("not a list"), []);
});

Deno.test("stress levels match the app", () => {
  assertEquals(stressLevel(0), "Low");
  assertEquals(stressLevel(5), "Low");
  assertEquals(stressLevel(6), "Moderate");
  assertEquals(stressLevel(10), "Moderate");
  assertEquals(stressLevel(11), "High");
});
