// Run: deno test supabase/functions
import {
  assertEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";

import { speakableName } from "./name.ts";

Deno.test("ordinary first names are accepted", () => {
  assertEquals(speakableName("  Reyan "), "Reyan");
  assertEquals(speakableName("José"), "José");
  assertEquals(speakableName("Anne-Marie"), "Anne-Marie");
  assertEquals(speakableName("O'Neil"), "O'Neil");
});

Deno.test("names that would fail at ElevenLabs are refused (400)", () => {
  assertEquals(speakableName(""), null);
  assertEquals(speakableName("J.R."), null);
  assertEquals(speakableName("Ma."), null); // the dot is not a letter
  assertEquals(speakableName("123"), null);
  assertEquals(speakableName("-Ann"), null);
  assertEquals(speakableName(undefined), null);
});

Deno.test("long names are cut to 30 characters", () => {
  assertEquals(speakableName("A".repeat(40))?.length, 30);
});
