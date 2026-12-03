-- "Check my stress": the same 4 PSS-4 questions as a visit, answered
-- anytime. Kept apart from visits, so the visit Stress Reduction Score does
-- not change. Only the owner can read or add their checks.
-- Run in the Supabase SQL editor. Safe to run more than once.

create table if not exists public.stress_checks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  q1 smallint not null check (q1 between 0 and 4),
  q2 smallint not null check (q2 between 0 and 4),
  q3 smallint not null check (q3 between 0 and 4),
  q4 smallint not null check (q4 between 0 and 4),
  -- Same scoring as visits: items 2 and 3 reversed, 0-16, lower = calmer.
  total smallint generated always as (q1 + (4 - q2) + (4 - q3) + q4) stored,
  created_at timestamptz not null default now()
);

create index if not exists stress_checks_user_time
  on public.stress_checks (user_id, created_at desc);

alter table public.stress_checks enable row level security;

drop policy if exists "Own stress checks: read" on public.stress_checks;
create policy "Own stress checks: read"
  on public.stress_checks for select
  to authenticated
  using (user_id = auth.uid());

drop policy if exists "Own stress checks: add" on public.stress_checks;
create policy "Own stress checks: add"
  on public.stress_checks for insert
  to authenticated
  with check (user_id = auth.uid());

drop policy if exists "Own stress checks: delete" on public.stress_checks;
create policy "Own stress checks: delete"
  on public.stress_checks for delete
  to authenticated
  using (user_id = auth.uid());
