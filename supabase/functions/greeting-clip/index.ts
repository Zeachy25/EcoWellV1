import { createClient } from "jsr:@supabase/supabase-js@2";

Deno.serve(async (req) => {
  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    {
      global: {
        headers: { Authorization: req.headers.get("Authorization") ?? "" },
      },
    },
  );
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return new Response("Unauthorized", { status: 401 });

  const body = await req.json().catch(() => ({}));
  const name = String(body.name ?? "").normalize("NFC").trim().slice(0, 30);
  if (!/^\p{L}[\p{L}\p{M}' -]*$/u.test(name)) {
    return new Response("Invalid input", { status: 400 });
  }

  const text = name;

  const voiceId = Deno.env.get("ELEVENLABS_VOICE_ID");
  const apiKey = Deno.env.get("ELEVENLABS_API_KEY");
  if (!voiceId || !apiKey) {
    return new Response("Not configured", { status: 503 });
  }

  const r = await fetch(
    `https://api.elevenlabs.io/v1/text-to-speech/${voiceId}?output_format=mp3_44100_64`,
    {
      method: "POST",
      headers: { "xi-api-key": apiKey, "Content-Type": "application/json" },
      body: JSON.stringify({
        text,
        model_id: "eleven_multilingual_v2",
        voice_settings: { stability: 0.5, similarity_boost: 0.8 },
      }),
    },
  );
  if (!r.ok) {
    console.error("ElevenLabs error", r.status, await r.text());
    return new Response("TTS failed", { status: 502 });
  }

  return new Response(r.body, {
    headers: { "Content-Type": "application/octet-stream" },
  });
});