-- =====================================================================
-- EcoWell | Explore redesign
--   1. Likes on post comments (the hearts in the Discussion screen)
--   2. get_comments returns each comment's like count and your like
--   3. get_trending_places: "Trending green spaces this week"
--   4. get_post_likers: the "Liked by" list of a post
-- Run in Supabase: SQL Editor -> New query -> paste -> Run.
-- Safe to run again.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. post_comment_likes: one row per (comment, user). Removed with the
--    comment or the account.
-- ---------------------------------------------------------------------
create table if not exists public.post_comment_likes (
  comment_id  uuid not null references public.post_comments (id) on delete cascade,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (comment_id, user_id)
);

create index if not exists post_comment_likes_user_idx
  on public.post_comment_likes (user_id);

alter table public.post_comment_likes enable row level security;

-- Same visibility as the comments themselves (any signed-in user).
drop policy if exists "comment_likes_read" on public.post_comment_likes;
create policy "comment_likes_read"
  on public.post_comment_likes for select
  to authenticated
  using (true);

drop policy if exists "comment_likes_insert" on public.post_comment_likes;
create policy "comment_likes_insert"
  on public.post_comment_likes for insert
  to authenticated
  with check (user_id = auth.uid());

drop policy if exists "comment_likes_delete" on public.post_comment_likes;
create policy "comment_likes_delete"
  on public.post_comment_likes for delete
  to authenticated
  using (user_id = auth.uid());

-- ---------------------------------------------------------------------
-- 2. get_comments: same shape as before plus like_count and liked_by_me.
--    Older app versions ignore the two new keys.
-- ---------------------------------------------------------------------
create or replace function public.get_comments(p_post_id uuid)
returns jsonb
language sql
stable
as $$
  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id',            c.id,
      'body',          c.body,
      'created_at',    c.created_at,
      'user_id',       c.user_id,
      'author_name',   pr.full_name,
      'author_avatar', pr.avatar_url,
      'like_count',    (select count(*) from public.post_comment_likes l
                        where l.comment_id = c.id),
      'liked_by_me',   exists (select 1 from public.post_comment_likes l
                               where l.comment_id = c.id
                                 and l.user_id = auth.uid())
    ) order by c.created_at
  ), '[]'::jsonb)
  from public.post_comments c
  join public.public_profiles pr on pr.id = c.user_id
  where c.post_id = p_post_id;
$$;

grant execute on function public.get_comments(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- 3. get_trending_places: green spaces with the most completed visits in
--    the last p_days days. Visits are private (RLS: own rows only), so
--    this runs as definer and returns ONLY totals per place: number of
--    visits, number of different visitors and the average Stress
--    Reduction Score. Never who visited or when.
-- ---------------------------------------------------------------------
create or replace function public.get_trending_places(
  p_days  integer default 7,
  p_limit integer default 10
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(t.item order by t.visit_count desc,
                                          t.avg_reduction desc nulls last,
                                          t.name), '[]'::jsonb)
  from (
    select
      g.name,
      count(*)                               as visit_count,
      round(avg(vs.stress_reduction_score), 1) as avg_reduction,
      jsonb_build_object(
        'visit_count',   count(*),
        'visitor_count', count(distinct vs.user_id),
        'avg_reduction', round(avg(vs.stress_reduction_score), 1),
        'place', jsonb_build_object(
          'id',                 g.id,
          'name',               g.name,
          'description',        g.description,
          'category',           g.category,
          'address',            g.address,
          'photo_url',          g.photo_url,
          'lat',                st_y(g.center::geometry),
          'lng',                st_x(g.center::geometry),
          'boundary_geojson',   st_asgeojson(g.boundary::geometry)::jsonb,
          'quiet_score_avg',    gs.quiet_score_avg,
          'quiet_rating_count', gs.quiet_rating_count
        )
      ) as item
    from public.visit_summaries vs
    join public.green_spaces g on g.id = vs.place_id
    left join public.green_spaces_with_stats gs on gs.id = g.id
    where vs.status = 'completed'
      and vs.entry_time >= now() - make_interval(days => least(greatest(coalesce(p_days, 7), 1), 90))
    group by g.id, g.name, g.description, g.category, g.address,
             g.photo_url, g.center, g.boundary,
             gs.quiet_score_avg, gs.quiet_rating_count
    order by count(*) desc
    limit least(greatest(coalesce(p_limit, 10), 1), 30)
  ) t;
$$;

revoke all on function public.get_trending_places(integer, integer) from public, anon;
grant execute on function public.get_trending_places(integer, integer) to authenticated;

-- ---------------------------------------------------------------------
-- 4. get_post_likers: everyone who liked a post, newest first, for the
--    "Liked by" list. Visible to every signed-in user (post likes are
--    already readable by them). Pages with p_before = the liked_at of
--    the last row shown. `following` = the caller follows that person.
-- ---------------------------------------------------------------------
create or replace function public.get_post_likers(
  p_post_id uuid,
  p_limit   integer default 30,
  p_before  timestamptz default null
)
returns jsonb
language sql
stable
as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.liked_at desc, x.id), '[]'::jsonb)
  from (
    select pr.id,
           pr.full_name  as name,
           pr.avatar_url,
           l.created_at  as liked_at,
           exists (
             select 1 from public.follows f
             where f.follower_id = auth.uid() and f.following_id = pr.id
           ) as following
    from public.post_likes l
    join public.public_profiles pr on pr.id = l.user_id
    where l.post_id = p_post_id
      and (p_before is null or l.created_at < p_before)
    order by l.created_at desc, pr.id
    limit least(greatest(coalesce(p_limit, 30), 1), 100)
  ) x;
$$;

grant execute on function public.get_post_likers(uuid, integer, timestamptz) to authenticated;
