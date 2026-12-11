-- Notifications (item 10): hearts, comments and follows, plus hearts on
-- My Day. Run after consents.sql, explore.sql and follow_lists.sql.
--
-- The notifications table is filled only by the triggers below (security
-- definer), so the app can read and mark its own rows but never insert.

-- ---------------------------------------------------------------------------
-- 1. Hearts on My Day. my_day_id uses the same type as my_days.id.
-- ---------------------------------------------------------------------------
do $$
declare
  id_type text;
begin
  select format_type(a.atttypid, a.atttypmod) into id_type
  from pg_attribute a
  where a.attrelid = 'public.my_days'::regclass
    and a.attname = 'id';

  execute format($f$
    create table if not exists public.my_day_likes (
      my_day_id  %s not null references public.my_days (id) on delete cascade,
      user_id    uuid not null default auth.uid()
                 references auth.users (id) on delete cascade,
      created_at timestamptz not null default now(),
      primary key (my_day_id, user_id)
    )$f$, id_type);
end $$;

alter table public.my_day_likes enable row level security;

-- You see your own hearts, and the hearts on your own My Day.
drop policy if exists "my day likes: read" on public.my_day_likes;
create policy "my day likes: read"
  on public.my_day_likes for select
  to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.my_days d
      where d.id = my_day_id and d.user_id = auth.uid()
    )
  );

-- You can heart a My Day you can see (the my_days policies decide that).
drop policy if exists "my day likes: add" on public.my_day_likes;
create policy "my day likes: add"
  on public.my_day_likes for insert
  to authenticated
  with check (
    user_id = auth.uid()
    and exists (select 1 from public.my_days d where d.id = my_day_id)
  );

drop policy if exists "my day likes: remove" on public.my_day_likes;
create policy "my day likes: remove"
  on public.my_day_likes for delete
  to authenticated
  using (user_id = auth.uid());

drop trigger if exists my_day_likes_need_consent_a on public.my_day_likes;
create trigger my_day_likes_need_consent_a
  before insert on public.my_day_likes
  for each row execute function public.enforce_community_consent();

-- ---------------------------------------------------------------------------
-- 2. The notifications table.
-- ---------------------------------------------------------------------------
do $$
declare
  id_type text;
begin
  select format_type(a.atttypid, a.atttypmod) into id_type
  from pg_attribute a
  where a.attrelid = 'public.my_days'::regclass
    and a.attname = 'id';

  execute format($f$
    create table if not exists public.notifications (
      id          uuid primary key default gen_random_uuid(),
      user_id     uuid not null references auth.users (id) on delete cascade,
      actor_id    uuid not null references auth.users (id) on delete cascade,
      kind        text not null check (kind in (
                    'post_like', 'post_comment', 'comment_like',
                    'my_day_like', 'follow')),
      post_id     uuid references public.posts (id) on delete cascade,
      comment_id  uuid references public.post_comments (id) on delete cascade,
      my_day_id   %s references public.my_days (id) on delete cascade,
      snippet     text,
      read_at     timestamptz,
      created_at  timestamptz not null default now()
    )$f$, id_type);
end $$;

create index if not exists notifications_user_time_idx
  on public.notifications (user_id, created_at desc);

alter table public.notifications enable row level security;

drop policy if exists "notifications: read own" on public.notifications;
create policy "notifications: read own"
  on public.notifications for select
  to authenticated
  using (user_id = auth.uid());

drop policy if exists "notifications: update own" on public.notifications;
create policy "notifications: update own"
  on public.notifications for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "notifications: delete own" on public.notifications;
create policy "notifications: delete own"
  on public.notifications for delete
  to authenticated
  using (user_id = auth.uid());

-- The app may only change read_at.
revoke insert, update on public.notifications from anon, authenticated;
grant select, delete on public.notifications to authenticated;
grant update (read_at) on public.notifications to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Triggers that add (and remove) notifications.
-- ---------------------------------------------------------------------------

-- Adds one notification; a repeat (like, unlike, like again) replaces the
-- old one instead of piling up. Nothing for your own actions.
create or replace function public.add_notification(
  p_user uuid,
  p_actor uuid,
  p_kind text,
  p_post uuid default null,
  p_comment uuid default null,
  p_my_day text default null,
  p_snippet text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_user is null or p_actor is null or p_user = p_actor then
    return;
  end if;
  if p_kind <> 'post_comment' then
    delete from public.notifications n
    where n.user_id = p_user
      and n.actor_id = p_actor
      and n.kind = p_kind
      and n.post_id is not distinct from p_post
      and n.comment_id is not distinct from p_comment
      and n.my_day_id::text is not distinct from p_my_day;
  end if;
  execute
    'insert into public.notifications
       (user_id, actor_id, kind, post_id, comment_id, my_day_id, snippet)
     select $1, $2, $3, $4, $5, d.id, $7
     from (select 1) one
     left join public.my_days d on d.id::text = $6'
  using p_user, p_actor, p_kind, p_post, p_comment, p_my_day,
        left(p_snippet, 140);
end;
$$;

revoke all on function public.add_notification(uuid, uuid, text, uuid, uuid, text, text)
  from public, anon, authenticated;

-- Removes the notification when the heart or follow is taken back.
create or replace function public.remove_notification(
  p_actor uuid,
  p_kind text,
  p_post uuid default null,
  p_comment uuid default null,
  p_my_day text default null,
  p_user uuid default null
)
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.notifications n
  where n.actor_id = p_actor
    and n.kind = p_kind
    and (p_post is null or n.post_id = p_post)
    and (p_comment is null or n.comment_id = p_comment)
    and (p_my_day is null or n.my_day_id::text = p_my_day)
    and (p_user is null or n.user_id = p_user);
$$;

revoke all on function public.remove_notification(uuid, text, uuid, uuid, text, uuid)
  from public, anon, authenticated;

-- Post hearts
create or replace function public.notify_post_like()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    perform public.add_notification(
      (select p.user_id from public.posts p where p.id = new.post_id),
      new.user_id, 'post_like', new.post_id);
    return new;
  end if;
  perform public.remove_notification(old.user_id, 'post_like', old.post_id);
  return old;
end;
$$;

drop trigger if exists post_likes_notify on public.post_likes;
create trigger post_likes_notify
  after insert or delete on public.post_likes
  for each row execute function public.notify_post_like();

-- Comments
create or replace function public.notify_post_comment()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.add_notification(
    (select p.user_id from public.posts p where p.id = new.post_id),
    new.user_id, 'post_comment', new.post_id, new.id, null, new.body);
  return new;
end;
$$;

drop trigger if exists post_comments_notify on public.post_comments;
create trigger post_comments_notify
  after insert on public.post_comments
  for each row execute function public.notify_post_comment();

-- Hearts on comments
create or replace function public.notify_comment_like()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  c record;
begin
  if tg_op = 'INSERT' then
    select pc.user_id, pc.post_id, pc.body into c
    from public.post_comments pc where pc.id = new.comment_id;
    if found then
      perform public.add_notification(
        c.user_id, new.user_id, 'comment_like', c.post_id, new.comment_id,
        null, c.body);
    end if;
    return new;
  end if;
  perform public.remove_notification(
    old.user_id, 'comment_like', null, old.comment_id);
  return old;
end;
$$;

drop trigger if exists post_comment_likes_notify on public.post_comment_likes;
create trigger post_comment_likes_notify
  after insert or delete on public.post_comment_likes
  for each row execute function public.notify_comment_like();

-- Hearts on My Day
create or replace function public.notify_my_day_like()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    perform public.add_notification(
      (select d.user_id from public.my_days d where d.id = new.my_day_id),
      new.user_id, 'my_day_like', null, null, new.my_day_id::text);
    return new;
  end if;
  perform public.remove_notification(
    old.user_id, 'my_day_like', null, null, old.my_day_id::text);
  return old;
end;
$$;

drop trigger if exists my_day_likes_notify on public.my_day_likes;
create trigger my_day_likes_notify
  after insert or delete on public.my_day_likes
  for each row execute function public.notify_my_day_like();

-- Follows
create or replace function public.notify_follow()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    perform public.add_notification(new.following_id, new.follower_id, 'follow');
    return new;
  end if;
  perform public.remove_notification(
    old.follower_id, 'follow', null, null, null, old.following_id);
  return old;
end;
$$;

drop trigger if exists follows_notify on public.follows;
create trigger follows_notify
  after insert or delete on public.follows
  for each row execute function public.notify_follow();

-- ---------------------------------------------------------------------------
-- 4. Reading: newest first, with who did it and a picture. People who
--    turned off Consent A are left out, like everywhere else.
-- ---------------------------------------------------------------------------
create or replace function public.get_notifications(p_limit integer default 60)
returns jsonb
language sql
security definer
set search_path = public
stable
as $$
  select coalesce(jsonb_agg(row_json order by created_at desc), '[]'::jsonb)
  from (
    select n.created_at, jsonb_build_object(
      'id', n.id,
      'kind', n.kind,
      'created_at', n.created_at,
      'read_at', n.read_at,
      'post_id', n.post_id,
      'comment_id', n.comment_id,
      'my_day_id', n.my_day_id::text,
      'snippet', n.snippet,
      'actor', jsonb_build_object(
        'id', pr.id, 'name', pr.full_name, 'avatar_url', pr.avatar_url),
      'photo_path', coalesce(
        (select m.storage_path from public.post_media m
         where m.post_id = n.post_id
         order by m.sort_order limit 1),
        (select d.photo_path from public.my_days d where d.id = n.my_day_id)),
      'i_follow', exists (
        select 1 from public.follows f
        where f.follower_id = auth.uid() and f.following_id = n.actor_id)
    ) as row_json
    from public.notifications n
    join public.public_profiles pr on pr.id = n.actor_id
    where n.user_id = auth.uid()
      and public.shares_community(n.actor_id)
    order by n.created_at desc
    limit greatest(1, least(p_limit, 200))
  ) t;
$$;

revoke all on function public.get_notifications(integer) from public, anon;
grant execute on function public.get_notifications(integer) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Live updates: the app listens for new rows for the signed-in user.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'notifications'
  ) then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;
