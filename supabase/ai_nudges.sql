-- =====================================================================
-- EcoWell Assistant messages that start on their own ("nudges")
--
-- The assistant can now write first, like a Messenger chat:
--   kind 'suggestion'    a context-aware suggestion (a few times a day)
--   kind 'stress_check'  a message about a "Check my stress" result
--   kind 'visit'         the post-visit summary, also sent to the chat
-- meta holds what the app shows with the message: the suggested place,
-- quick replies and the stress check score.
--
-- Also: "Was this helpful?" on the visit summary's AI note.
--
-- Run in Supabase: SQL Editor -> New query -> paste -> Run. Safe to run
-- again. Needs ai.sql and privacy_ai.sql first. Then deploy the ai Edge
-- Function again (supabase functions deploy ai).
-- =====================================================================

alter table public.chat_messages
  add column if not exists kind text,
  add column if not exists meta jsonb;

alter table public.chat_messages
  drop constraint if exists chat_messages_kind_check;
alter table public.chat_messages
  add constraint chat_messages_kind_check
  check (kind is null or kind in ('suggestion', 'stress_check', 'visit'));

-- The newest message of a kind (the Edge Function spaces suggestions out).
create index if not exists chat_messages_user_kind_idx
  on public.chat_messages (user_id, kind, created_at desc)
  where kind is not null;

-- "Was this helpful?" on a visit's AI note: true, false or null (not rated).
alter table public.visits
  add column if not exists ai_summary_helpful boolean;

create or replace function public.rate_visit_summary(
  p_visit_id uuid,
  p_helpful boolean
)
returns void
language sql
security definer
set search_path = public
as $$
  update public.visits
     set ai_summary_helpful = p_helpful
   where id = p_visit_id
     and user_id = auth.uid();
$$;

revoke all on function public.rate_visit_summary(uuid, boolean) from public, anon;
grant execute on function public.rate_visit_summary(uuid, boolean) to authenticated;
