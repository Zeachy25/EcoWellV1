-- Separate name fields (first, middle initial, last, suffix) from sign-up.
-- full_name stays the joined name the whole app shows ("Juan S. Dela Cruz
-- Jr."), so nothing else changes. Run after consents.sql (it replaces
-- handle_new_user from there). Safe to run more than once.

alter table public.profiles
  add column if not exists first_name text,
  add column if not exists middle_initial text,
  add column if not exists last_name text,
  add column if not exists suffix text;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'profiles_middle_initial_len'
  ) then
    alter table public.profiles
      add constraint profiles_middle_initial_len
      check (middle_initial is null or char_length(middle_initial) <= 3);
  end if;
end
$$;

-- Same as consents.sql, plus the name parts from the sign-up form.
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
  a_ok     boolean := coalesce((new.raw_user_meta_data->>'consent_a')::boolean,
                               false);
  fname    text := nullif(trim(new.raw_user_meta_data->>'first_name'), '');
  minit    text := left(nullif(trim(new.raw_user_meta_data->>'middle_initial'), ''), 3);
  lname    text := nullif(trim(new.raw_user_meta_data->>'last_name'), '');
  sfx      text := nullif(trim(new.raw_user_meta_data->>'suffix'), '');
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
     ai_consent_at, consent_a, consent_updated_at,
     first_name, middle_initial, last_name, suffix)
  values
    (new.id, uname, bdate, new.raw_user_meta_data->>'avatar_url',
     case when consent is null then null else now() end, consent,
     case when ai_ok then now() else null end,
     a_ok,
     case when consent is null then null else now() end,
     fname, minit, lname, sfx);

  return new;
end;
$$;
