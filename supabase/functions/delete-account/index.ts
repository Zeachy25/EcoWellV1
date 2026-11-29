// EcoWell delete-account Edge Function (Data Privacy Act: right to erasure).
//
// The app calls this with the signed-in user's JWT after the user typed
// DELETE. It removes the user's files from Storage, then deletes the auth
// user. Every table row goes with the auth user through ON DELETE CASCADE
// (profiles, visits, assessments, quiet ratings, runs, posts, comments,
// likes, follows, My Day stories, chat messages, AI usage).

import {
  createClient,
  type SupabaseClient,
} from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

/** Buckets where every file of a user lives under "<user id>/". */
const USER_BUCKETS = ["avatars", "covers", "post-media"];

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

/** Deletes every file in bucket/<userId>/, 100 at a time. */
async function emptyUserFolder(
  admin: SupabaseClient,
  bucket: string,
  userId: string,
): Promise<number> {
  let removed = 0;
  // Always read the first page: removed files no longer appear in it.
  for (let round = 0; round < 1000; round++) {
    const { data: files, error } = await admin.storage
      .from(bucket)
      .list(userId, { limit: 100 });
    if (error) throw new Error(`list ${bucket}: ${error.message}`);
    if (!files || files.length === 0) break;
    const paths = files.map((f) => `${userId}/${f.name}`);
    const { error: removeError } = await admin.storage
      .from(bucket)
      .remove(paths);
    if (removeError) throw new Error(`remove ${bucket}: ${removeError.message}`);
    removed += paths.length;
  }
  return removed;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return json({ code: "method_not_allowed", error: "Use POST." }, 405);
  }

  const token = (req.headers.get("Authorization") ?? "")
    .replace(/^Bearer\s+/i, "")
    .trim();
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

  // A second check against mistakes: the app sends the word the user typed.
  const body = await req.json().catch(() => ({}));
  if (body?.confirm !== "DELETE") {
    return json(
      { code: "not_confirmed", error: "Type DELETE to confirm." },
      400,
    );
  }

  try {
    let files = 0;
    for (const bucket of USER_BUCKETS) {
      files += await emptyUserFolder(admin, bucket, user.id);
    }
    const { error } = await admin.auth.admin.deleteUser(user.id);
    if (error) throw new Error(`delete user: ${error.message}`);
    console.log(`Deleted account ${user.id} and ${files} file(s)`);
    return json({ deleted: true });
  } catch (e) {
    console.error("Account deletion failed", e);
    return json(
      {
        code: "delete_failed",
        error: "Your account could not be deleted. Please try again.",
      },
      500,
    );
  }
});
