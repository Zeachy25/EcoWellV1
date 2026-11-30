-- Privacy and Consent: Optional Consent A (Community Feed and MyDay) and
-- Optional Consent B (AI Wellness Assistant).
-- Run this once in the Supabase SQL editor, AFTER privacy_ai.sql,
-- post_shares.sql and activity_posts.sql. Safe to run again.
--
-- Consent B already exists as profiles.ai_consent_at (null = off); the
-- `ai` Edge Function already refuses Gemini requests without it.
-- This script adds:
--   - consent_a, consent_updated_at, consent_b_notice_seen on profiles
--   - sign-up saves consent A and B from the Privacy and Consent page
--   - with consent A off: no new posts, comments, likes or My Day, and the
--     user's existing ones are hidden from others (not deleted)

-- ---------------------------------------------------------------------------
-- Columns
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists consent_a boolean,
  add column if not exists consent_updated_at timestamptz,
  add column if not exists consent_b_notice_seen boolean not null default false;

-- People who agreed to the old policy agreed that their posts are visible
-- to other users, so they keep Consent A on. They are still asked once to
-- read the new policy and confirm (the app checks consent_version).
update public.profiles
  set consent_a = true
  where consent_a is null and consented_at is not null;
update public.profiles
  set consent_a = false
  where consent_a is null;

alter table public.profiles
  alter column consent_a set default false,
  alter column consent_a set not null;

-- consent_updated_at follows every change of A or B, whoever makes it.
create or replace function public.touch_consent_updated_at()
returns trigger
language plpgsql
as $$
begin
  if new.consent_a is distinct from old.consent_a
     or new.ai_consent_at is distinct from old.ai_consent_at
     or new.consent_version is distinct from old.consent_version
  then
    new.consent_updated_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_consent_updated_at on public.profiles;
create trigger profiles_consent_updated_at
  before update on public.profiles
  for each row execute function public.touch_consent_updated_at();

-- ---------------------------------------------------------------------------
-- Sign-up: copies consent A and B from the Privacy and Consent page
-- (raw_user_meta_data.consent_a / ai_consent). Same as before otherwise.
-- ---------------------------------------------------------------------------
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
     ai_consent_at, consent_a, consent_updated_at)
  values
    (new.id, uname, bdate, new.raw_user_meta_data->>'avatar_url',
     case when consent is null then null else now() end, consent,
     case when ai_ok then now() else null end,
     a_ok,
     case when consent is null then null else now() end);

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Consent A on the server
-- ---------------------------------------------------------------------------
-- True when this user shares their community content (Consent A).
create or replace function public.shares_community(p_user uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select coalesce(
    (select consent_a from public.profiles where id = p_user),
    false
  );
$$;

grant execute on function public.shares_community(uuid) to authenticated;

-- No new posts, comments, likes or My Day without Consent A. A trigger
-- (not only a policy) so it also covers the security-definer functions
-- that insert posts (create_post, create_run_post, share_post_to_feed...).
create or replace function public.enforce_community_consent()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.shares_community(new.user_id) then
    raise exception 'community_consent_required';
  end if;
  return new;
end;
$$;

drop trigger if exists posts_need_consent_a on public.posts;
create trigger posts_need_consent_a
  before insert on public.posts
  for each row execute function public.enforce_community_consent();

drop trigger if exists post_comments_need_consent_a on public.post_comments;
create trigger post_comments_need_consent_a
  before insert on public.post_comments
  for each row execute function public.enforce_community_consent();

drop trigger if exists post_likes_need_consent_a on public.post_likes;
create trigger post_likes_need_consent_a
  before insert on public.post_likes
  for each row execute function public.enforce_community_consent();

drop trigger if exists my_days_need_consent_a on public.my_days;
create trigger my_days_need_consent_a
  before insert on public.my_days
  for each row execute function public.enforce_community_consent();

-- With Consent A off, the user's posts, comments and My Day are hidden
-- from everyone else (they stay in the database and come back if the user
-- turns Consent A on again). Restrictive policies add this rule on top of
-- the existing ones without replacing them.
drop policy if exists "consent a: hide posts" on public.posts;
create policy "consent a: hide posts"
  on public.posts as restrictive for select
  to authenticated
  using (user_id = auth.uid() or public.shares_community(user_id));

drop policy if exists "consent a: hide comments" on public.post_comments;
create policy "consent a: hide comments"
  on public.post_comments as restrictive for select
  to authenticated
  using (user_id = auth.uid() or public.shares_community(user_id));

drop policy if exists "consent a: hide my day" on public.my_days;
create policy "consent a: hide my day"
  on public.my_days as restrictive for select
  to authenticated
  using (user_id = auth.uid() or public.shares_community(user_id));

-- The feed functions run with definer rights (they skip the policies
-- above), so they filter the same way here.
create or replace function public.get_feed(
  p_limit integer default 20,
  p_before timestamptz default null,
  p_following_only boolean default false
)
returns jsonb
language sql
security definer
set search_path = public
stable
as $$
  select coalesce(
    jsonb_agg(public.feed_post_json(p.id) order by p.created_at desc),
    '[]'::jsonb
  )
  from (
    select p.id, p.created_at
    from public.posts p
    where (p_before is null or p.created_at < p_before)
      and (p.user_id = auth.uid() or public.shares_community(p.user_id))
      and (
        not coalesce(p_following_only, false)
        or p.user_id = auth.uid()
        or exists (
          select 1
          from public.follows f
          where f.follower_id = auth.uid()
            and f.following_id = p.user_id
        )
      )
    order by p.created_at desc
    limit greatest(coalesce(p_limit, 20), 1)
  ) p;
$$;

create or replace function public.get_user_posts(p_user_id uuid)
returns jsonb
language sql
security definer
set search_path = public
stable
as $$
  select coalesce(
    jsonb_agg(public.feed_post_json(p.id) order by p.created_at desc),
    '[]'::jsonb
  )
  from (
    select id, created_at
    from public.posts
    where user_id = p_user_id
      and (p_user_id = auth.uid() or public.shares_community(p_user_id))
    order by created_at desc
    limit 50
  ) p;
$$;

drop function if exists public.get_post(uuid);
create function public.get_post(p_id uuid)
returns jsonb
language sql
security definer
set search_path = public
stable
as $$
  select public.feed_post_json(p.id)
  from public.posts p
  where p.id = p_id
    and (p.user_id = auth.uid() or public.shares_community(p.user_id));
$$;

grant execute on function public.get_feed(integer, timestamptz, boolean)
  to authenticated;
grant execute on function public.get_user_posts(uuid) to authenticated;
grant execute on function public.get_post(uuid) to authenticated;

notify pgrst, 'reload schema';
