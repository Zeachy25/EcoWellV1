-- Visit times.
--
-- 1. The time in nature runs from the Start tap (entry_time) to the End
--    visit tap (exit_time). finish_visit used to close every visit at
--    now(): a visit finished offline was closed when the phone synced
--    (hours or days later), so its time in nature and the dashboard total
--    grew by that much, and its streak day was the sync day. The app now
--    sends when the visit really ended (p_exit_time) and when it began
--    (p_entry_time).
-- 2. arrived_at / departed_at: when the geofence saw the user arrive at and
--    leave the place. Shown in the visit details; they do not change the
--    time in nature. Either can be null (visit started by hand, location
--    off, or the user has not left yet). The app writes them itself after
--    the visit is finished (users may update their own visits).
--
-- Safe to run again. Until it is run, the app closes the visit the old way
-- and then corrects entry_time/exit_time itself (only the streak day can be
-- off for late-synced visits), and keeps arrival/departure on the phone.

alter table public.visits add column if not exists arrived_at  timestamptz;
alter table public.visits add column if not exists departed_at timestamptz;


drop function if exists public.finish_visit(uuid, integer, integer, integer, integer, integer);

create or replace function public.finish_visit(
  p_visit_id       uuid,
  p_q1             integer,
  p_q2             integer,
  p_q3             integer,
  p_q4             integer,
  p_quiet_rating   integer,
  p_exit_time      timestamptz default null,
  p_entry_time     timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v          public.visits%rowtype;
  prof       public.profiles%rowtype;
  v_entry    timestamptz;
  v_exit     timestamptz;
  v_day      date;
  pre_s      int;
  post_s     int;
  new_streak int;
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;

  -- The visit must belong to the caller and still be open
  select * into v
  from public.visits
  where id = p_visit_id and user_id = auth.uid()
  for update;

  if not found then
    raise exception 'Visit not found';
  end if;
  if v.status <> 'in_progress' then
    raise exception 'This visit is already closed';
  end if;

  -- The "before" assessment must exist
  select a.total_score into pre_s
  from public.assessments a
  where a.visit_id = p_visit_id and a.type = 'pre';

  if pre_s is null then
    raise exception 'The first assessment is missing';
  end if;

  -- The real times, never in the future and never ending before they start
  v_entry := least(coalesce(p_entry_time, v.entry_time), now());
  v_exit  := greatest(least(coalesce(p_exit_time, now()), now()), v_entry);
  v_day   := (v_exit at time zone 'Asia/Manila')::date;

  -- "After" assessment + Quiet Score (checks on 0-4 and 1-5 come from the tables)
  insert into public.assessments (visit_id, user_id, type, q1, q2, q3, q4)
  values (p_visit_id, auth.uid(), 'post', p_q1, p_q2, p_q3, p_q4);

  select a.total_score into post_s
  from public.assessments a
  where a.visit_id = p_visit_id and a.type = 'post';

  insert into public.quiet_ratings (user_id, place_id, visit_id, score)
  values (auth.uid(), v.place_id, p_visit_id, p_quiet_rating);

  -- Close the visit
  update public.visits
  set status = 'completed', entry_time = v_entry, exit_time = v_exit
  where id = p_visit_id;

  -- Streak: a day counts when at least one visit is completed that day.
  -- The day is the day the visit ended, not the day it was synced.
  select * into prof from public.profiles where id = auth.uid() for update;

  if prof.last_visit_date is null then
    new_streak := 1;
  elsif v_day < prof.last_visit_date then
    -- An older visit synced late: a newer day already counted.
    new_streak := prof.streak_count;
  elsif prof.last_visit_date = v_day then
    new_streak := greatest(prof.streak_count, 1);
  elsif prof.last_visit_date = v_day - 1 then
    new_streak := prof.streak_count + 1;
  else
    new_streak := 1;
  end if;

  update public.profiles
  set streak_count    = new_streak,
      longest_streak  = greatest(longest_streak, new_streak),
      last_visit_date = greatest(coalesce(last_visit_date, v_day), v_day)
  where id = auth.uid();

  return jsonb_build_object(
    'visit_id',               p_visit_id,
    'pre_score',              pre_s,
    'post_score',             post_s,
    'stress_reduction_score', pre_s - post_s,
    'streak_count',           new_streak,
    'longest_streak',         greatest(prof.longest_streak, new_streak)
  );
end;
$function$;

revoke all on function public.finish_visit(uuid, integer, integer, integer, integer, integer, timestamptz, timestamptz) from public;
grant execute on function public.finish_visit(uuid, integer, integer, integer, integer, integer, timestamptz, timestamptz) to authenticated;
