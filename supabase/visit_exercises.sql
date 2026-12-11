-- Visit summary: which exercises were used during a visit.
-- Run once in the Supabase SQL editor. Safe to run again.
--
-- The visit screen calls record_visit_exercise() when Start is tapped on
-- Breathing or Grounding; the visit summary shows the counts. The PSS-4
-- answers it shows are already in public.assessments.

alter table public.visits
  add column if not exists breathing_count int not null default 0;
alter table public.visits
  add column if not exists grounding_count int not null default 0;

create or replace function public.record_visit_exercise(
  p_visit_id uuid,
  p_exercise text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  if p_exercise = 'breathing' then
    update public.visits set breathing_count = breathing_count + 1
    where id = p_visit_id and user_id = auth.uid();
  elsif p_exercise = 'grounding' then
    update public.visits set grounding_count = grounding_count + 1
    where id = p_visit_id and user_id = auth.uid();
  else
    raise exception 'Unknown exercise';
  end if;
end;
$$;

revoke all on function public.record_visit_exercise(uuid, text) from public, anon;
grant execute on function public.record_visit_exercise(uuid, text) to authenticated;
