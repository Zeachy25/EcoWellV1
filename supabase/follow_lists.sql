-- Followers / Following lists, removing a follower, and live follower
-- counts. Run in the Supabase SQL editor after explore.sql and consents.sql.
-- Safe to run more than once.

-- 1. Live counts: Realtime for the follows table. Deletes (unfollow) only
--    carry the old row's columns when the replica identity is FULL.
alter table public.follows replica identity full;

do $$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'follows'
  ) then
    alter publication supabase_realtime add table public.follows;
  end if;
end
$$;

-- Realtime only sends a new follow to people allowed to read it. Follows
-- are already public through the counts and lists, so signed-in users may
-- read them (added only if the table has no such policy yet).
do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'follows' and cmd = 'SELECT'
  ) then
    create policy "Signed-in users can see follows"
      on public.follows for select
      to authenticated
      using (true);
  end if;
end
$$;

-- 2. One page of someone's followers or the people they follow.
--    p_kind: 'followers' or 'following'. People who turned Community
--    sharing (Consent A) off are left out, the same as in the feed.
create or replace function public.get_follow_list(
  p_user uuid,
  p_kind text,
  p_search text default null,
  p_limit int default 50,
  p_offset int default 0
)
returns table (
  id uuid,
  full_name text,
  avatar_url text,
  follows_me boolean,
  i_follow boolean
)
language sql
security definer
set search_path = public
stable
as $$
  select
    pr.id,
    pr.full_name,
    pr.avatar_url,
    exists (
      select 1 from public.follows x
      where x.follower_id = pr.id and x.following_id = auth.uid()
    ) as follows_me,
    exists (
      select 1 from public.follows x
      where x.follower_id = auth.uid() and x.following_id = pr.id
    ) as i_follow
  from public.follows f
  join public.profiles pr
    on pr.id = case when p_kind = 'followers'
                    then f.follower_id else f.following_id end
  where auth.uid() is not null
    and p_kind in ('followers', 'following')
    and (case when p_kind = 'followers'
              then f.following_id else f.follower_id end) = p_user
    and (pr.id = auth.uid() or public.shares_community(pr.id))
    and (
      coalesce(trim(p_search), '') = ''
      or pr.full_name ilike '%' || trim(p_search) || '%'
    )
  order by pr.full_name
  limit least(greatest(coalesce(p_limit, 50), 1), 100)
  offset greatest(coalesce(p_offset, 0), 0);
$$;

grant execute on function public.get_follow_list(uuid, text, text, int, int)
  to authenticated;

-- 3. Remove someone from your own followers. They are not told.
create or replace function public.remove_follower(p_follower uuid)
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.follows
  where follower_id = p_follower
    and following_id = auth.uid();
$$;

grant execute on function public.remove_follower(uuid) to authenticated;
