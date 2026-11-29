# EcoWell Supabase setup

The live database is the source of truth: the scripts here add or change parts of it, but they do not create the base tables (profiles, green spaces, visits, assessments, posts, follows, stories). `schema.json` at the repo root is an export of the live schema (tables, policies, functions, grants); the plan's Phase 2 turns it into reproducible migrations.

## Apply the SQL scripts

Run these in the Supabase SQL Editor, in this order. Each one is safe to run again.

| Order | Script | What it adds |
| --- | --- | --- |
| 1 | `user_profile.sql` | Bio, cover photo, avatar and cover buckets, `get_profile` |
| 2 | `place_social.sql` | Place likes and comments, `get_place_social` |
| 3 | `user_posts.sql` | `get_following_profiles`, `get_user_posts` |
| 4 | `post_shares.sql` | Shared posts and places in the feed (replaces `get_user_posts`) |
| 5 | `runs.sql` | Quick Run history |
| 6 | `announcements.sql` | In-app announcements |
| 7 | `ai.sql` | AI chat history and the daily AI limit |
| 8 | `replace_green_spaces.sql` | `get_green_spaces` |
| 9 | `privacy_ai.sql` | AI consent, AI visit summaries, sign-up trigger, view privacy fix |

`privacy_ai.sql` is needed by the Settings screen, the sign-up AI checkbox and the visit summary.

## Edge Functions

| Function | Secrets | JWT check |
| --- | --- | --- |
| `ai` | `GEMINI_API_KEY` (optional: `GEMINI_MODEL`, `AI_DAILY_LIMIT`) | Gateway and code |
| `greeting-clip` | `ELEVENLABS_API_KEY`, `ELEVENLABS_VOICE_ID` | Code only (`verify_jwt = false`) |
| `delete-account` | none (uses the built-in service role) | Gateway and code |

```sh
supabase secrets set GEMINI_API_KEY=...
supabase secrets set ELEVENLABS_API_KEY=... ELEVENLABS_VOICE_ID=...
supabase functions deploy ai
supabase functions deploy greeting-clip
supabase functions deploy delete-account
```

Secrets stay on the server; never put them in the app or in this repository.

## Test the functions

```sh
deno test supabase/functions
```

The tests cover the input checks (`ai/input.ts`, `greeting-clip/name.ts`). Type-check a function with `deno check supabase/functions/ai/index.ts`.
