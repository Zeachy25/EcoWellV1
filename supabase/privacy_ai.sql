-- EcoWell: AI consent, AI visit summaries, and a privacy fix for views.
-- Run once in the Supabase SQL Editor (safe to run again).
-- Used by: Settings (AI consent switch), the `ai` Edge Function (consent
-- check and post-visit summary) and the `delete-account` Edge Function.

-- 10.2 Optional Consent B: the time the user allowed chat data to be sent
-- to the AI service. NULL = not allowed; the `ai` function refuses (403).
alter table public.profiles
  add column if not exists ai_consent_at timestamptz;

-- Sign-up copies the optional AI consent from the sign-up form
-- (raw_user_meta_data.ai_consent = true). Same as before otherwise.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  provider text := coalesce(new.raw_app_meta_data->>'provider', 'email');
  bdate    date := nullif(new.raw_user_meta_data->>'birthdate', '')::date;
  uname    text := coalesce(new.raw_user_meta_data->>'full_name',
                            new.raw_user_meta_data->>'name', '');
  consent  text := nullif(new.raw_user_meta_data->>'consent_version', '');
  ai_ok    boolean := coalesce((new.raw_user_meta_data->>'ai_consent')::boolean,
                               false);
begin
  -- Email sign-ups must provide an eligible birthdate AND consent
  if provider = 'email' then
    if bdate is null or date_part('year', age(bdate)) not between 18 and 60 then
      raise exception 'EcoWell is only available to users aged 18 to 60';
    end if;
    if consent is null then
      raise exception 'You must accept the Privacy Policy to create an account';
    end if;
  end if;

  insert into public.profiles
    (id, full_name, birthdate, avatar_url, consented_at, consent_version,
     ai_consent_at)
  values
    (new.id, uname, bdate, new.raw_user_meta_data->>'avatar_url',
     case when consent is null then null else now() end, consent,
     case when ai_ok then now() else null end);

  return new;
end;
$$;

-- 10.1 The short AI summary shown on a finished visit's result screen.
alter table public.visits
  add column if not exists ai_summary text;

-- Privacy: get_dashboard() reads visit_summaries without a user filter and
-- relies on row level security. A view runs with its owner's rights unless
-- security_invoker is on, and the owner (postgres) bypasses RLS, so make
-- the view apply the caller's RLS on visits and assessments.
-- (public_profiles and green_spaces_with_stats stay as they are: they are
-- meant to show other users' names and everyone's ratings.)
alter view public.visit_summaries set (security_invoker = true);

notify pgrst, 'reload schema';
