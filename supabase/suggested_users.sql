-- =====================================================================
-- "People to follow": who is suggested, and in what order.
--
-- Replaces the old version, which only sorted everyone by follower count.
-- Same function name, argument and returned fields (id, name, avatar_url,
-- followers), so the app and its design do not change.
--
-- Algorithms, applied in this priority order (no weights):
--
--   1. Common Neighbors (link prediction, "friends of friends")
--        score = how many of the people you follow also follow them
--        Liben-Nowell & Kleinberg (2007), The link-prediction problem
--        for social networks.
--
--   2. k-Nearest Neighbors with Jaccard similarity (shared green spaces)
--        similarity = places you both visited
--                     / places either of you visited       (0 to 1)
--        The k = p_limit most similar users are suggested.
--
--   3. Popularity-based fallback (cold start)
--        most followers first, for users the first two cannot rank
--        (for example a new user with no follows or visits yet).
--
-- Ties: the next step decides, then name.
--
-- Never suggested: yourself, people you already follow, and users with
-- Community sharing (Consent A) off, whose posts others cannot see.
--
-- Privacy: visits are private (RLS: own rows only), so this runs as
-- definer, but it returns ONLY id, name, photo and follower count. It
-- never returns which places anyone visited, or when.
--
-- Run in Supabase: SQL Editor -> New query -> paste -> Run. Needs
-- consents.sql (shares_community). Safe to run again.
-- =====================================================================

create or replace function public.get_suggested_users(
  p_limit integer default 10
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with me as (
    select auth.uid() as id
  ),

  -- Who may be suggested at all.
  candidates as (
    select pr.id, pr.full_name, pr.avatar_url
    from public.public_profiles pr
    cross join me
    where me.id is not null
      and pr.id <> me.id
      and not exists (
        select 1 from public.follows f
        where f.follower_id = me.id and f.following_id = pr.id
      )
      and public.shares_community(pr.id)
  ),

  -- 1. Common Neighbors: people I follow (f1) who follow the candidate (f2).
  common_neighbors as (
    select f2.following_id as id,
           count(distinct f1.following_id) as common
    from public.follows f1
    join public.follows f2 on f2.follower_id = f1.following_id
    cross join me
    where f1.follower_id = me.id
    group by f2.following_id
  ),

  -- 2. Jaccard similarity of visited green spaces.
  places as (
    select distinct user_id, place_id
    from public.visits
    where status = 'completed'
  ),
  my_places as (
    select p.place_id
    from places p
    cross join me
    where p.user_id = me.id
  ),
  my_count as (
    select count(*) as n from my_places
  ),
  their_count as (
    select user_id, count(*) as n from places group by user_id
  ),
  shared as (
    select p.user_id, count(*) as n
    from places p
    join my_places m on m.place_id = p.place_id
    group by p.user_id
  ),
  jaccard as (
    select s.user_id as id,
           -- |A and B| / |A or B| = shared / (mine + theirs - shared)
           s.n::numeric / nullif(mc.n + t.n - s.n, 0) as similarity
    from shared s
    join their_count t on t.user_id = s.user_id
    cross join my_count mc
  ),

  -- 3. Popularity (fallback).
  follower_counts as (
    select following_id as id, count(*) as n
    from public.follows
    group by following_id
  ),

  ranked as (
    select c.id,
           c.full_name,
           c.avatar_url,
           coalesce(fc.n, 0)          as followers,
           coalesce(cn.common, 0)     as common,
           coalesce(j.similarity, 0)  as similarity
    from candidates c
    left join common_neighbors cn on cn.id = c.id
    left join jaccard j on j.id = c.id
    left join follower_counts fc on fc.id = c.id
    order by common desc, similarity desc, followers desc, c.full_name, c.id
    limit least(greatest(coalesce(p_limit, 10), 1), 30)
  )

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id',         id,
        'name',       full_name,
        'avatar_url', avatar_url,
        'followers',  followers
      )
      order by common desc, similarity desc, followers desc, full_name, id
    ),
    '[]'::jsonb
  )
  from ranked;
$$;

-- Signed-in users only (the old version could also be called without
-- signing in, which listed every user's name and photo).
revoke all on function public.get_suggested_users(integer) from public, anon;
grant execute on function public.get_suggested_users(integer) to authenticated;
