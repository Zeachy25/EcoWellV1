// EcoWell greeting-clip Edge Function.
//
// Turns the signed-in user's first name into a short MP3 with ElevenLabs,
// so the Home greeting can say it between the bundled clips. The ElevenLabs
// key stays in Supabase secrets; the app only receives the audio bytes.
//
// Errors are short JSON bodies ({ code, error }) so the app can log a clear
// reason. Success is raw MP3 bytes as application/octet-stream (other types
// may be decoded as text by the Supabase client).

import { createClient } from "jsr:@supabase/supabase-js@2";

import { speakableName } from "./name.ts";

const ELEVENLABS_TIMEOUT_MS = 15_000;

function fail(status: number, code: string, error: string): Response {
  return new Response(JSON.stringify({ code, error }), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return fail(405, "method_not_allowed", "Use POST.");
  }

  // verify_jwt is off for this function (config.toml), so check here.
  const token = (req.headers.get("Authorization") ?? "")
    .replace(/^Bearer\s+/i, "")
    .trim();
  if (!token) return fail(401, "unauthorized", "Please sign in first.");

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } },
  );
  const { data: { user }, error: authError } = await supabase.auth.getUser(
    token,
  );
  if (authError || !user) {
    return fail(401, "unauthorized", "Your session has expired.");
  }

  const body = await req.json().catch(() => ({}));
  const name = speakableName(body?.name);
  if (!name) {
    return fail(400, "invalid_name", "The name must start with a letter.");
  }

  const voiceId = Deno.env.get("ELEVENLABS_VOICE_ID");
  const apiKey = Deno.env.get("ELEVENLABS_API_KEY");
  if (!voiceId || !apiKey) {
    return fail(503, "not_configured", "ELEVENLABS secrets are missing.");
  }

  // The trailing comma makes the name end like the middle of a sentence,
  // so it flows into the bundled "Welcome to EcoWell" clip.
  const text = `${name},`;

  let r: Response;
  try {
    r = await fetch(
      `https://api.elevenlabs.io/v1/text-to-speech/${voiceId}?output_format=mp3_44100_64`,
      {
        method: "POST",
        headers: { "xi-api-key": apiKey, "Content-Type": "application/json" },
        body: JSON.stringify({
          text,
          model_id: "eleven_multilingual_v2",
          voice_settings: { stability: 0.5, similarity_boost: 0.8 },
        }),
        signal: AbortSignal.timeout(ELEVENLABS_TIMEOUT_MS),
      },
    );
  } catch (e) {
    console.error("ElevenLabs request failed", e);
    return fail(504, "tts_timeout", "The voice service did not answer.");
  }

  if (!r.ok) {
    console.error("ElevenLabs error", r.status, await r.text());
    return fail(502, "tts_failed", `The voice service returned ${r.status}.`);
  }

  return new Response(r.body, {
    headers: { "Content-Type": "application/octet-stream" },
  });
});
