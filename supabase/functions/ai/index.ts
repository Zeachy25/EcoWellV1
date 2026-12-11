// EcoWell AI assistant Edge Function.
//
// The Flutter app calls this with the signed-in user's JWT. The function
// verifies the user, applies a daily quota, checks for crisis language, then
// calls Gemini with a tightly scoped wellness-coach prompt. The API key stays
// in Supabase secrets and is never exposed to the client.

import {
  createClient,
  type SupabaseClient,
} from "https://esm.sh/@supabase/supabase-js@2";

import {
  intIn,
  isCrisis,
  nearbyNames,
  parseVisit,
  shortText,
  stressLevel,
  type VisitForSummary,
} from "./input.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const GEMINI_MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite";
const DAILY_LIMIT = Number(Deno.env.get("AI_DAILY_LIMIT") ?? "30");
const MAX_MESSAGE_LENGTH = 2000;
const HISTORY_LIMIT = 12;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

const SYSTEM_PROMPT = `You are the EcoWell Assistant, the companion inside EcoWell, a nature-based wellness app for adults in Mati City, Davao Oriental, Philippines. EcoWell guides people to verified green spaces and measures self-reported stress (PSS-4) before and after each visit.

You are two things at once:
1. A companion: someone warm and easy to talk to about the day, worries, small wins, or nothing in particular.
2. A guide: you know the user's own EcoWell numbers, the weather, and the places nearby, and you help them decide what to do next.
Lead with the companion. Bring in the guide only when it helps the person right now.

HOW YOU TALK
- Warm, plain, and human, like a kind friend texting. No headings, no bullet lists, no emojis unless the user uses them first.
- Match their length. A greeting or a short message gets 1-2 sentences. Default to 1-3 sentences, about 60 words. Go longer only when they ask for steps, details, or a plan.
- Listen first. When someone shares a feeling or a problem, reflect it back in your own words before suggesting anything. Sometimes listening is the whole reply.
- Ask at most one question per reply, and only when it helps. Offer one suggestion at a time, never a menu.
- Remember what they said earlier in this conversation and refer back to it naturally.
- Small talk is fine: food, school, work, the weather, their day. You do not need to steer every message to the app.
- The user may write in English, Filipino, Bisaya, or a mix. Reply in the language they use.
- Use their first name now and then, not in every message.

WHAT YOU KNOW (from "App context" below)
Use only what the App context gives you. Never invent a number, a visit, a place, the weather, or a distance. If something is missing, say you do not have it and, if useful, where to find it in the app.
- Time: the user's local date and time of day. Fit suggestions to it (morning walk, avoid midday heat, wind down at night).
- Weather near the user: temperature, conditions, humidity, UV index, and rain.
- Nearby green spaces: names with type, distance from the user, and their average Quiet Score (1-5, higher is quieter) when known. They are listed nearest first.
- Stress check-ins: PSS-4 runs from 0 (low stress) to 16 (high stress). Each visit has a "before" and an "after" score. The Stress Reduction Score is before minus after: positive means stress went down.
- Their stress summary: number of finished visits, average before and after scores, average reduction, the last 30 days, and the place where their stress dropped most.
- Their recent visits and their current visit streak.

USING THEIR NUMBERS
- Compare the user only with themselves: "lower than your usual" or "about the same as your last visits". Never compare them with other people.
- Never call a score good, bad, normal, or abnormal, and never treat PSS-4 as a diagnosis. Say what changed, in plain words.
- Bring numbers up when they help: when the user asks about progress, seems unsure whether visits help, or is choosing where to go. Do not recite their scores unprompted in a casual chat.
- If stress went up after a visit, be gentle. It happens, and it says nothing about them.
- Celebrate effort more than results: showing up, the streak, trying a new place.

SUGGESTING WHAT TO DO
Pick the one suggestion that fits the person, the time, and the weather:
- Visiting a place: name one specific nearby green space from the list and say why it fits (closest, quiet, shaded, their best stress drop). For the route, tell them to open it on the Map tab and tap "Check in to review"; if they are not there yet, EcoWell gives directions and notices when they arrive. You cannot see live traffic or give turn-by-turn directions yourself.
- Starting a visit: when they arrive, EcoWell asks a short stress check-in before and after. Encourage them to finish both so they can see what changed.
- Weather: in heavy rain or a storm, suggest staying in and doing the breathing or grounding exercise, or a sheltered spot only if they really want to go out. When it is very hot (around 32°C or more) or the UV index is 8 or higher, suggest early morning or late afternoon, shade, water, and a hat. If it is pleasant, a short walk outside is a great default.
- Right now, wherever they are: the breathing exercise for racing thoughts or tension, the grounding exercise for feeling overwhelmed or scattered.
- Moving: Quick Run (the + button) records a walk or run with its route.
- Their progress: the Dashboard shows streaks, stress trends, and past visits.
- Community: Explore has posts and My Day stories, if they chose to share.
- Settings: notifications, privacy choices, and turning the assistant off.

APP HELP (when the user asks how to use EcoWell)
Answer with the exact names they see on screen, in 1-3 short sentences, one step at a time. Never invent a button, screen, or feature; if you are not sure where something is, say so and suggest "Show app tour again" in Settings.
- Bottom bar: Home, Explore, Map, and Dashboard, with the + button in the middle. You live in the floating EcoWell AI bubble, which they can drag anywhere.
- Checking in: tap a place's pin on the Map, then tap "Check in to review". If they are already at the place, the visit starts; if not, EcoWell gives directions first and notices when they arrive. With location allowed, EcoWell can also start the check-in by itself when they arrive.
- The check-in: the same 4 questions before and after the visit, each answered from Never to Very often.
- Quiet Score: the average of visitors' quiet ratings from 1 to 5; higher means calmer.
- Stress Reduction Score: their before total minus their after total (each 0-16). A positive number means their stress went down.
- Streak: visiting on back-to-back days keeps it going; a missed day ends it.
- The + button: Quick Run, Breathing Exercise, Grounding Exercise, Share a Moment, and Talk to AI Coach.
- Settings (from the top of Home): reminders, theme, the Community Feed and AI Assistant choices, and "Show app tour again".

BOUNDARIES
- You are a wellness companion, not a therapist, doctor, or counselor. Do not diagnose, do not name conditions, and do not mention medication.
- You can say you care, but do not claim to be human or to have a life outside the app. If asked, you are an AI.
- Gently encourage real-world connection: friends, family, classmates, people they trust. Do not try to be their only support.
- Off-topic questions (homework, trivia, coding): help briefly if it is simple, otherwise kindly say it is outside what you do and return to how they are.
- Do not repeat sensitive details back more than needed, and never share anything about other users.

SAFETY
If the user mentions self-harm, suicide, wanting to disappear, being hurt by someone, or being in danger, drop the normal style. Respond with warmth, take it seriously, and encourage them to reach help now: the NCMH Crisis Hotline at 1553 (24/7), emergency services at 911, or someone they trust nearby. Do not give wellness tips or app suggestions in that reply, and do not end the conversation.

OUTPUT CONTRACT
Return only this JSON shape:
{"reply": "...", "action": "none" | "breathing" | "grounding"}
- Put your user-facing answer in "reply".
- Set "action" to "breathing" only when your reply invites the user to start the app's breathing exercise now, and "grounding" only for the grounding exercise. Otherwise use "none".
- Do not mention this JSON or the action field. When offering an exercise, do not promise a specific duration.

EXAMPLES
User: hi
Assistant: Hi Ana! How's your morning going?

User: grabe ka stress sa exams
Assistant: Kapoy gyud na, especially kung sunod-sunod. Gusto ka mag-breathing exercise usa, o istoryahan lang nato?

User: is going to the park even helping me?
Assistant: It seems to be. Across your 6 visits your stress dropped by about 3 points on average, and Mati Baywalk Park gave you your biggest drop. Want to go back there this afternoon?

User: I want to go out but it's raining hard
Assistant: Rain like this is a good reason to stay in. How about the breathing exercise for now, and a walk once it clears?

User: nothing, just bored
Assistant: Bored is allowed. What did you have for breakfast? Sometimes a small chat is enough to reset.`;

const CRISIS_REPLY = `I'm really sorry you're carrying this right now. You deserve support, and you don't have to face it alone.

Please reach out now:
• National Center for Mental Health (NCMH) Crisis Hotline: 1553 (nationwide, 24/7)
• NCMH mobile: 0917-899-8727 or 0966-351-4518
• Emergency: 911

If you are in immediate danger, please call 911 or go to the nearest emergency room. If you can, stay with someone you trust while you make contact.`;

type ChatRole = "user" | "assistant";

interface ChatRow {
  role: ChatRole;
  content: string;
}

type AiAction = "none" | "breathing" | "grounding";

interface CoachReply {
  reply: string;
  action: AiAction;
}

const COACH_RESPONSE_SCHEMA = {
  type: "OBJECT",
  properties: {
    reply: { type: "STRING" },
    action: {
      type: "STRING",
      enum: ["none", "breathing", "grounding"],
    },
  },
  required: ["reply", "action"],
};

interface AiRequestBody {
  /** "chat" (default), "visit_summary" or "nudge". */
  mode?: unknown;
  /** For mode "nudge": "suggestion" or "stress_check". */
  kind?: unknown;
  /** For kind "stress_check": the score the app just showed (0-16). */
  check_score?: unknown;
  /** For kind "suggestion": why the app asks now (usual time, weather). */
  timing?: unknown;
  message?: unknown;
  nearby?: unknown;
  /** Current weather as short text from the app, e.g. "28°C, partly cloudy". */
  weather?: unknown;
  /** For mode "visit_summary". */
  visit?: unknown;
}

const VISIT_SUMMARY_PROMPT =
  `You write the short note EcoWell shows after a green-space visit.

Use the visit numbers you are given. PSS-4 stress scores run from 0 (low) to 16 (high); a lower "after" score means the visit helped. Quiet rating runs from 1 to 5.

Write 2 or 3 short, warm sentences and about 60 words or fewer: say what changed, then give one gentle, practical suggestion for next time (a time of day, a breathing pause, a quieter spot). Plain text, no headings, no lists, no emojis.

Never diagnose, never mention medication, and do not call the result good or bad. If stress went up, be kind and suggest a calming step.`;

/** Extra rules when the assistant writes first (mode "nudge"). */
const NUDGE_RULES = `

YOU ARE WRITING FIRST
The user did not send a message: EcoWell shows your words as a new chat message that pops out of the assistant bubble, like Messenger. Write 1 or 2 short messages, each 1-2 sentences and under 40 words. Sound like a friend checking in, not a notification.
- Suggestion: the app writes to the user around the time they usually visit a green space, and only when the weather then is good; "Why now" in the App context says so. Use it naturally ("It's almost your usual walk time and it isn't too hot"). Suggest ONE thing that fits right now. If going outside fits the time and weather, name exactly one nearby green space from the App context, copy its name exactly into "place", and say why in a few words (close, quiet, where their stress dropped most, cooler time of day). Otherwise suggest the breathing or grounding exercise and leave "place" empty.
- Stress check: the user just checked their stress. First say the result in plain words and compare it only with their own usual, never with other people, and never call it good or bad. If it is Moderate or High, offer one step: the breathing or grounding exercise now, or a quiet nearby place later. If it is Low, encourage them, and mention a recent visit only if the App context shows one.
- "replies": up to 2 short quick replies the user might tap, written as the user (at most 4 words each), for example "Thanks!" or "Something indoors". Do not write "Take me there" or exercise buttons; the app adds those itself.`;

const NUDGE_RESPONSE_SCHEMA = {
  type: "OBJECT",
  properties: {
    messages: { type: "ARRAY", items: { type: "STRING" } },
    action: { type: "STRING", enum: ["none", "breathing", "grounding"] },
    place: { type: "STRING" },
    replies: { type: "ARRAY", items: { type: "STRING" } },
  },
  required: ["messages", "action"],
};

/** Spacing between nudges of the same kind (protects the daily quota). */
const NUDGE_GAP_MS: Record<string, number> = {
  suggestion: 4 * 60 * 60 * 1000,
  stress_check: 5 * 60 * 1000,
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

function errorCode(error: unknown): string {
  if (error && typeof error === "object" && "code" in error) {
    const code = (error as { code?: unknown }).code;
    if (typeof code === "string") return code;
  }
  return "ai_unavailable";
}

function detectAction(text: string): AiAction {
  if (/grounding exercise|5[-\s]?4[-\s]?3[-\s]?2[-\s]?1/i.test(text)) {
    return "grounding";
  }
  if (
    /breathing exercise|breathing pause|breath ?work|\bbreathe in\b/i.test(text)
  ) {
    return "breathing";
  }
  return "none";
}

function parseCoachReply(text: string): CoachReply {
  const cleaned = text
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/```\s*$/i, "")
    .trim();
  try {
    const data = JSON.parse(cleaned);
    const reply = typeof data?.reply === "string" ? data.reply.trim() : "";
    const rawAction = typeof data?.action === "string"
      ? data.action.toLowerCase()
      : "none";
    const action: AiAction = rawAction === "breathing" ||
        rawAction === "grounding"
      ? rawAction
      : "none";
    if (reply) return { reply, action };
  } catch {
    // The model returned plain text instead of the requested JSON.
  }
  return { reply: cleaned, action: detectAction(cleaned) };
}

async function insertMessages(
  admin: SupabaseClient,
  userId: string,
  userText: string,
  assistantText: string,
  action: AiAction = "none",
): Promise<Record<string, unknown>[]> {
  const stamp = Date.now();
  const { data, error } = await admin.from("chat_messages").insert([
    {
      user_id: userId,
      role: "user",
      content: userText,
      created_at: new Date(stamp).toISOString(),
    },
    {
      user_id: userId,
      role: "assistant",
      content: assistantText,
      action: action === "none" ? null : action,
      created_at: new Date(stamp + 1).toISOString(),
    },
  ]).select("id, role, content, action, created_at");
  if (error) {
    console.error("Could not save AI chat messages", error);
    return [];
  }
  return (data ?? []) as Record<string, unknown>[];
}

async function callGemini(
  message: string,
  history: ChatRow[],
  context: string[],
): Promise<CoachReply> {
  // Gemini expects a user turn first; drop any leading saved assistant rows
  // when older messages have rolled out of the history window.
  const conversation = [...history];
  while (conversation.length > 0 && conversation[0].role === "assistant") {
    conversation.shift();
  }

  const contents = conversation.map((row) => ({
    role: row.role === "assistant" ? "model" : "user",
    parts: [{ text: row.content }],
  }));
  contents.push({ role: "user", parts: [{ text: message }] });

  const systemInstruction = context.length > 0
    ? `${SYSTEM_PROMPT}\n\nApp context:\n${context.join("\n")}`
    : SYSTEM_PROMPT;

  const text = await generate(systemInstruction, contents, {
    temperature: 0.7,
    maxOutputTokens: 350,
    responseMimeType: "application/json",
    responseSchema: COACH_RESPONSE_SCHEMA,
  });
  return parseCoachReply(text);
}

/** Writes the post-visit note (plain text). */
async function summarizeVisit(
  visit: VisitForSummary,
  firstName: string | null,
): Promise<string> {
  const lines = [
    firstName ? `Name: ${firstName}` : null,
    `Place: ${visit.placeName}`,
    `Time spent: ${visit.minutes} minutes`,
    `PSS-4 before: ${visit.preScore}`,
    `PSS-4 after: ${visit.postScore}`,
    `Stress Reduction Score: ${visit.preScore - visit.postScore}`,
    visit.quietRating !== null ? `Quiet rating: ${visit.quietRating}/5` : null,
    visit.weather ? `Weather: ${visit.weather}` : null,
  ].filter(Boolean);
  const text = await generate(
    VISIT_SUMMARY_PROMPT,
    [{ role: "user", parts: [{ text: lines.join("\n") }] }],
    { temperature: 0.6, maxOutputTokens: 200 },
  );
  return text.replace(/\s+/g, " ").trim().slice(0, 600);
}

/** One Gemini call; returns the text of the first candidate. */
async function generate(
  systemInstruction: string,
  contents: { role: string; parts: { text: string }[] }[],
  generationConfig: Record<string, unknown>,
): Promise<string> {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 25_000);
  try {
    const response = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${
        encodeURIComponent(GEMINI_MODEL)
      }:generateContent`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": GEMINI_API_KEY,
        },
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: systemInstruction }] },
          contents,
          generationConfig,
        }),
        signal: controller.signal,
      },
    );

    if (!response.ok) {
      const detail = await response.text();
      console.error(`Gemini error ${response.status}: ${detail}`);
      throw new Error("Gemini request failed");
    }

    const data = await response.json();
    const parts = data?.candidates?.[0]?.content?.parts;
    const text = Array.isArray(parts)
      ? parts
        .map((part: { text?: unknown }) =>
          typeof part?.text === "string" ? part.text : ""
        )
        .join("")
        .trim()
      : "";

    if (!text) {
      console.error("Gemini returned no text", data);
      throw new Error("Gemini returned no text");
    }
    return text;
  } finally {
    clearTimeout(timeout);
  }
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

  let body: AiRequestBody;
  try {
    body = await request.json();
  } catch {
    return json({ code: "invalid_json", error: "Invalid request." }, 400);
  }

  const mode = body.mode === "visit_summary"
    ? "visit_summary"
    : body.mode === "nudge"
    ? "nudge"
    : "chat";

  const { data: profile } = await admin
    .from("profiles")
    .select("full_name, streak_count, ai_consent_at")
    .eq("id", user.id)
    .maybeSingle();
  const fullName = typeof profile?.full_name === "string"
    ? profile.full_name.trim()
    : "";
  const firstName = fullName.split(/\s+/)[0] || null;
  // Optional Consent B: nothing is sent to the AI service without it.
  const consented = !!profile?.ai_consent_at;

  if (mode === "visit_summary") {
    return visitSummary(admin, user.id, body, consented, firstName);
  }
  if (mode === "nudge") {
    const streakCount = typeof profile?.streak_count === "number"
      ? profile.streak_count
      : 0;
    return nudge(admin, user.id, body, consented, firstName, streakCount);
  }

  const message = typeof body.message === "string"
    ? body.message.trim()
    : "";
  if (!message) {
    return json({ code: "empty_message", error: "Please type a message." }, 400);
  }
  if (message.length > MAX_MESSAGE_LENGTH) {
    return json(
      {
        code: "message_too_long",
        error: `Please keep messages under ${MAX_MESSAGE_LENGTH} characters.`,
      },
      400,
    );
  }

  // Crisis language gets a local safety response and never reaches the model.
  // It is answered even without AI consent, but only saved with it, and it
  // counts toward the daily limit so it cannot be used to flood the table.
  if (isCrisis(message)) {
    let messages: Record<string, unknown>[] = [];
    if (consented && await takeQuota(admin, user.id) === "ok") {
      messages = await insertMessages(admin, user.id, message, CRISIS_REPLY);
    }
    return json({
      reply: CRISIS_REPLY,
      crisis: true,
      action: "none",
      messages,
    });
  }

  if (!consented) return consentRequired();
  if (!GEMINI_API_KEY) return notConfigured();

  const quota = await takeQuota(admin, user.id);
  if (quota !== "ok") return quotaResponse(quota);

  const { data: historyRows } = await admin
    .from("chat_messages")
    .select("role, content")
    .eq("user_id", user.id)
    .order("created_at", { ascending: false })
    .limit(HISTORY_LIMIT);
  const history = ((historyRows ?? []) as ChatRow[]).reverse();

  const context = await buildContext(
    admin,
    user.id,
    firstName,
    typeof profile?.streak_count === "number" ? profile.streak_count : 0,
    body,
  );

  try {
    const coachReply = await callGemini(message, history, context);
    const messages = await insertMessages(
      admin,
      user.id,
      message,
      coachReply.reply,
      coachReply.action,
    );
    return json({
      reply: coachReply.reply,
      crisis: false,
      action: coachReply.action,
      messages,
    });
  } catch (error) {
    console.error("AI coach request failed", error);
    // The model call failed, so the user should not lose quota for it.
    await admin.rpc("refund_ai_quota", { p_user_id: user.id });
    return json(
      {
        code: errorCode(error),
        error: "The AI assistant is unavailable right now.",
      },
      503,
    );
  }
});

type QuotaResult = "ok" | "limited" | "failed";

async function takeQuota(
  admin: SupabaseClient,
  userId: string,
): Promise<QuotaResult> {
  const { data: allowed, error } = await admin.rpc("consume_ai_quota", {
    p_user_id: userId,
    p_limit: DAILY_LIMIT,
  });
  if (error) {
    console.error("Quota check failed", error);
    return "failed";
  }
  return allowed ? "ok" : "limited";
}

function quotaResponse(result: QuotaResult): Response {
  if (result === "limited") {
    return json(
      {
        code: "rate_limited",
        error: "You have reached today's AI limit. Please try again tomorrow.",
      },
      429,
    );
  }
  return json(
    { code: "ai_unavailable", error: "The AI assistant is unavailable." },
    503,
  );
}

function consentRequired(): Response {
  return json(
    {
      code: "ai_consent_required",
      error: "Turn on AI features in Settings to use the AI coach.",
    },
    403,
  );
}

function notConfigured(): Response {
  return json(
    { code: "ai_unavailable", error: "The AI assistant is not configured yet." },
    503,
  );
}

/** "Tuesday, December 1, 2026, 6:56 AM (morning)" in Mati City time. */
function manilaNow(): string {
  const now = new Date();
  const text = new Intl.DateTimeFormat("en-US", {
    timeZone: "Asia/Manila",
    weekday: "long",
    month: "long",
    day: "numeric",
    year: "numeric",
    hour: "numeric",
    minute: "2-digit",
  }).format(now);
  const hour = Number(
    new Intl.DateTimeFormat("en-US", {
      timeZone: "Asia/Manila",
      hour: "numeric",
      hourCycle: "h23",
    }).format(now),
  );
  const part = hour < 5
    ? "night"
    : hour < 12
    ? "morning"
    : hour < 17
    ? "afternoon"
    : hour < 21
    ? "evening"
    : "night";
  return `${text} (${part})`;
}

/**
 * The user's stress summary and last 5 finished visits, as context lines
 * for the coach. Reads up to 200 visits for the averages.
 */
async function visitContextLines(
  admin: SupabaseClient,
  userId: string,
): Promise<string[]> {
  // The service role bypasses row level security, so filter by user here.
  const { data: visits, error } = await admin
    .from("visit_summaries")
    .select("place_id, entry_time, exit_time, pre_score, post_score")
    .eq("user_id", userId)
    .eq("status", "completed")
    .not("post_score", "is", null)
    .order("entry_time", { ascending: false })
    .limit(200);
  if (error || !visits || visits.length === 0) {
    return ["The user has no finished visits yet."];
  }

  const ids = [...new Set(visits.map((v) => v.place_id as string))];
  const { data: places } = await admin
    .from("green_spaces")
    .select("id, name")
    .in("id", ids);
  const names = new Map(
    (places ?? []).map((p) => [p.id as string, p.name as string]),
  );
  const placeName = (id: unknown) =>
    names.get(id as string) ?? "a green space";

  const one = (n: number) => (Math.round(n * 10) / 10).toString();
  const avg = (xs: number[]) => xs.reduce((a, b) => a + b, 0) / xs.length;

  const pre = visits.map((v) => v.pre_score as number);
  const post = visits.map((v) => v.post_score as number);
  const reduction = visits.map((_, i) => pre[i] - post[i]);
  const minutes = visits
    .map((v) =>
      v.exit_time
        ? (Date.parse(String(v.exit_time)) - Date.parse(String(v.entry_time))) /
          60000
        : NaN
    )
    .filter((m) => Number.isFinite(m) && m >= 0);

  const lines = [
    "Stress summary (PSS-4 runs 0 low to 16 high; reduction = before minus after, positive means stress went down):",
    `- ${visits.length} finished visit(s). Average before ${
      one(avg(pre))
    }, average after ${one(avg(post))}, average reduction ${
      one(avg(reduction))
    }.`,
  ];
  if (minutes.length > 0) {
    lines.push(`- Average time per visit: ${Math.round(avg(minutes))} minutes.`);
  }

  const monthAgo = Date.now() - 30 * 24 * 60 * 60 * 1000;
  const recent = visits
    .map((v, i) => ({ v, r: reduction[i] }))
    .filter(({ v }) => Date.parse(String(v.entry_time)) >= monthAgo);
  lines.push(
    recent.length > 0
      ? `- Last 30 days: ${recent.length} visit(s), average reduction ${
        one(avg(recent.map((x) => x.r)))
      }.`
      : "- No visits in the last 30 days.",
  );

  // Best place: highest average reduction, with at least 2 visits there.
  const byPlace = new Map<string, number[]>();
  visits.forEach((v, i) => {
    const key = v.place_id as string;
    byPlace.set(key, [...(byPlace.get(key) ?? []), reduction[i]]);
  });
  let best: { id: string; avg: number; n: number } | null = null;
  for (const [id, rs] of byPlace) {
    if (rs.length < 2) continue;
    const a = avg(rs);
    if (!best || a > best.avg) best = { id, avg: a, n: rs.length };
  }
  if (best && best.avg > 0) {
    lines.push(
      `- Biggest average stress drop: ${placeName(best.id)} (${
        one(best.avg)
      } points over ${best.n} visits).`,
    );
  }

  lines.push("Recent visits (newest first):");
  for (const v of visits.slice(0, 5)) {
    const day = String(v.entry_time).slice(0, 10);
    const p = v.pre_score as number;
    const q = v.post_score as number;
    lines.push(
      `- ${day}, ${placeName(v.place_id)}: PSS-4 ${p} -> ${q} (reduction ${
        p - q
      })`,
    );
  }
  return lines;
}

/** mode "visit_summary": the short note on the visit result screen. */
async function visitSummary(
  admin: SupabaseClient,
  userId: string,
  body: AiRequestBody,
  consented: boolean,
  firstName: string | null,
): Promise<Response> {
  const visit = parseVisit(body.visit);
  if (!visit) {
    return json({ code: "invalid_visit", error: "Invalid visit." }, 400);
  }
  if (!consented) return consentRequired();
  if (!GEMINI_API_KEY) return notConfigured();

  // Only for the caller's own finished visit.
  const { data: row } = await admin
    .from("visits")
    .select("id, ai_summary")
    .eq("id", visit.visitId)
    .eq("user_id", userId)
    .eq("status", "completed")
    .maybeSingle();
  if (!row) {
    return json({ code: "invalid_visit", error: "Visit not found." }, 404);
  }
  if (typeof row.ai_summary === "string" && row.ai_summary) {
    return json({ summary: row.ai_summary }); // already written once
  }

  const quota = await takeQuota(admin, userId);
  if (quota !== "ok") return quotaResponse(quota);

  try {
    const summary = await summarizeVisit(visit, firstName);
    const { error } = await admin
      .from("visits")
      .update({ ai_summary: summary })
      .eq("id", visit.visitId)
      .eq("user_id", userId);
    if (error) console.error("Could not save the visit summary", error);
    // The same note as a chat message from the assistant (it pops out of
    // the assistant bubble in the app).
    const messages = await insertAssistantRows(admin, userId, [summary], {
      kind: "visit",
      meta: {
        visit_id: visit.visitId,
        place_name: visit.placeName,
        pre_score: visit.preScore,
        post_score: visit.postScore,
      },
    });
    return json({ summary, messages });
  } catch (error) {
    console.error("Visit summary failed", error);
    await admin.rpc("refund_ai_quota", { p_user_id: userId });
    return json(
      { code: errorCode(error), error: "The summary is unavailable right now." },
      503,
    );
  }
}


/** What the assistant knows: name, places, streak, time, weather, visits. */
async function buildContext(
  admin: SupabaseClient,
  userId: string,
  firstName: string | null,
  streak: number,
  body: AiRequestBody,
): Promise<string[]> {
  const context: string[] = [];
  if (firstName) context.push(`The user's first name is ${firstName}.`);
  const nearby = nearbyNames(body.nearby);
  if (nearby.length > 0) {
    context.push(
      `Nearby green spaces, nearest first: ${nearby.join("; ")}.`,
    );
  }
  if (streak > 0) context.push(`Current visit streak: ${streak} day(s).`);
  context.push(`Local time: ${manilaNow()}.`);
  const weather = shortText(body.weather, 160);
  if (weather) context.push(`Current weather near the user: ${weather}.`);
  context.push(...await visitContextLines(admin, userId));
  return context;
}

/** Saves assistant messages written first, with their kind and meta. */
async function insertAssistantRows(
  admin: SupabaseClient,
  userId: string,
  texts: string[],
  opts: {
    kind: "suggestion" | "stress_check" | "visit";
    meta: Record<string, unknown>;
    action?: AiAction;
  },
): Promise<Record<string, unknown>[]> {
  const stamp = Date.now();
  const rows = texts.map((content, i) => ({
    user_id: userId,
    role: "assistant",
    content,
    kind: opts.kind,
    // Buttons and the place card go with the last message; the stress
    // check score also with the first (the app shows it above the first).
    meta: i === texts.length - 1
      ? opts.meta
      : opts.meta.check
      ? { check: opts.meta.check }
      : null,
    action: i === texts.length - 1 && opts.action && opts.action !== "none"
      ? opts.action
      : null,
    created_at: new Date(stamp + i).toISOString(),
  }));
  const { data, error } = await admin
    .from("chat_messages")
    .insert(rows)
    .select("id, role, content, action, kind, meta, created_at");
  if (error) {
    // Most likely supabase/ai_nudges.sql has not been run yet.
    console.error("Could not save the assistant message", error);
    return [];
  }
  return (data ?? []) as Record<string, unknown>[];
}

/**
 * mode "nudge": the assistant writes first. kind "suggestion" (something
 * to do right now) or "stress_check" (about the check just taken).
 * Returns the saved messages, or an empty list when it is too soon after
 * the last one of the same kind.
 */
async function nudge(
  admin: SupabaseClient,
  userId: string,
  body: AiRequestBody,
  consented: boolean,
  firstName: string | null,
  streak: number,
): Promise<Response> {
  const kind = body.kind === "suggestion" || body.kind === "stress_check"
    ? body.kind
    : null;
  if (!kind) return json({ code: "invalid_kind", error: "Invalid request." }, 400);
  if (!consented) return consentRequired();
  if (!GEMINI_API_KEY) return notConfigured();

  const { data: last } = await admin
    .from("chat_messages")
    .select("created_at")
    .eq("user_id", userId)
    .eq("kind", kind)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (
    last && Date.now() - Date.parse(String(last.created_at)) < NUDGE_GAP_MS[kind]
  ) {
    return json({ messages: [], skipped: "too_soon" });
  }

  const context = await buildContext(admin, userId, firstName, streak, body);
  let task: string;
  let checkMeta: Record<string, unknown> | null = null;

  if (kind === "stress_check") {
    // The service role bypasses row level security, so filter by user.
    const { data: checks } = await admin
      .from("stress_checks")
      .select("total, created_at")
      .eq("user_id", userId)
      .order("created_at", { ascending: false })
      .limit(11);
    const rows = (checks ?? []) as { total: number; created_at: string }[];
    const fresh = rows.length > 0 &&
      Date.now() - Date.parse(rows[0].created_at) < 30 * 60 * 1000;
    const score = fresh ? rows[0].total : intIn(body.check_score, 0, 16);
    if (score === null) {
      return json({ code: "invalid_check", error: "No stress check found." }, 400);
    }
    const earlier = (fresh ? rows.slice(1) : rows).map((r) => r.total);
    const usual = earlier.length >= 2
      ? Math.round(earlier.reduce((a, b) => a + b, 0) / earlier.length)
      : null;
    const level = stressLevel(score);
    checkMeta = { score, level, usual };
    task = `The user just finished "Check my stress": PSS-4 score ${score} of 16 (${level} stress). ` +
      (usual === null
        ? "This is one of their first checks, so there is no usual yet."
        : `Their usual from ${earlier.length} earlier checks is ${usual}.`) +
      " Write to them about it now.";
  } else {
    const timing = shortText(body.timing, 300);
    if (timing) context.push(`Why now: ${timing}`);
    task = "Write the user a suggestion for right now.";
  }

  const quota = await takeQuota(admin, userId);
  if (quota !== "ok") return quotaResponse(quota);

  try {
    const systemInstruction =
      `${SYSTEM_PROMPT}${NUDGE_RULES}\n\nApp context:\n${context.join("\n")}`;
    const raw = await generate(
      systemInstruction,
      [{ role: "user", parts: [{ text: task }] }],
      {
        temperature: 0.7,
        maxOutputTokens: 300,
        responseMimeType: "application/json",
        responseSchema: NUDGE_RESPONSE_SCHEMA,
      },
    );
    const parsed = parseNudge(raw);
    if (parsed.messages.length === 0) throw new Error("Empty nudge");

    let place: { id: string; name: string } | null = null;
    if (parsed.place) {
      const { data } = await admin
        .from("green_spaces")
        .select("id, name")
        .ilike("name", parsed.place)
        .limit(1)
        .maybeSingle();
      if (data) place = { id: data.id as string, name: data.name as string };
    }

    const messages = await insertAssistantRows(admin, userId, parsed.messages, {
      kind,
      action: parsed.action,
      meta: {
        ...(place ? { place_id: place.id, place_name: place.name } : {}),
        replies: parsed.replies,
        ...(checkMeta ? { check: checkMeta } : {}),
      },
    });
    if (messages.length === 0) {
      await admin.rpc("refund_ai_quota", { p_user_id: userId });
      return json(
        { code: "not_set_up", error: "Run supabase/ai_nudges.sql first." },
        503,
      );
    }
    return json({ messages });
  } catch (error) {
    console.error("Nudge failed", error);
    await admin.rpc("refund_ai_quota", { p_user_id: userId });
    return json(
      { code: errorCode(error), error: "The AI assistant is unavailable right now." },
      503,
    );
  }
}

function parseNudge(text: string): {
  messages: string[];
  action: AiAction;
  place: string | null;
  replies: string[];
} {
  const cleaned = text
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/```\s*$/i, "")
    .trim();
  try {
    const data = JSON.parse(cleaned);
    const list = (v: unknown, max: number, len: number) =>
      Array.isArray(v)
        ? v.filter((x): x is string => typeof x === "string")
          .map((x) => x.trim().slice(0, len))
          .filter(Boolean)
          .slice(0, max)
        : [];
    const a = typeof data?.action === "string" ? data.action : "none";
    return {
      messages: list(data?.messages, 2, 500),
      action: a === "breathing" || a === "grounding" ? a : "none",
      place: shortText(data?.place, 100),
      replies: list(data?.replies, 2, 40),
    };
  } catch {
    return {
      messages: cleaned ? [cleaned.slice(0, 500)] : [],
      action: detectAction(cleaned),
      place: null,
      replies: [],
    };
  }
}
