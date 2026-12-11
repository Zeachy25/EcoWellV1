-- =====================================================================
-- Recommended green spaces ("Good place score")
--
-- Places are recommended because they are GOOD for de-stressing, not
-- because they are busy. For every green space this returns a score from
-- 0 to 100:
--   40%  stress relief  how much visitors' stress went down (PSS-4 before
--                       minus after, completed visits, last 180 days)
--   25%  rating         average star rating in reviews
--   20%  quiet          average quiet level in reviews
--   15%  comfort        how many good tags reviews give (shade, clean, ...)
--
-- Number of visits does NOT raise the score. It only decides how much the
-- score can be trusted: each part is pulled toward the middle (50%) until
-- there are enough visits / reviews (3 "pretend" average entries), so one
-- 5-star review cannot put a place on top. A place needs p_min_ratings
-- visits + reviews in total before it is recommended ("enough").
--
-- Visits are private (RLS: own rows only), so this runs as definer and
-- returns ONLY totals per place. Never who visited or when.
--
-- Run in Supabase: SQL Editor -> New query -> paste -> Run. Safe to run
-- again. Needs place_reviews.sql and explore.sql (visit_summaries) first.
-- =====================================================================

create or replace function public.get_recommended_places(
  p_min_ratings integer default 3
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with v as (
    select place_id,
           count(*)                                   as n,
           avg(stress_reduction_score)                as reduction,
           count(*) filter (where entry_time >= now() - interval '30 days')
                                                      as recent
    from public.visit_summaries
    where status = 'completed'
      and entry_time >= now() - interval '180 days'
    group by place_id
  ),
  r as (
    select place_id,
           count(*)                                   as n,
           avg(rating)                                as rating,
           count(rating)                              as rating_n,
           avg(quiet_level)                           as quiet,
           avg(least(cardinality(tags), 3)) / 3.0     as comfort
    from public.place_reviews
    group by place_id
  ),
  t as (
    select place_id, (array_agg(tag order by c desc, tag))[1:2] as tags
    from (
      select place_id, unnest(tags) as tag, count(*) as c
      from public.place_reviews
      group by 1, 2
    ) x
    group by place_id
  ),
  parts as (
    select
      g.id,
      coalesce(v.n, 0)        as visit_n,
      coalesce(v.recent, 0)   as recent,
      v.reduction,
      coalesce(r.n, 0)        as review_n,
      coalesce(r.rating_n, 0) as rating_n,
      r.rating, r.quiet,
      t.tags,
      -- each part 0..1, pulled toward 0.5 while there is little data
      (coalesce(v.n, 0) * greatest(0, least(1, (coalesce(v.reduction, 0) / 4 + 1) / 2)) + 3 * 0.5)
        / (coalesce(v.n, 0) + 3)                                    as relief_p,
      (coalesce(r.rating_n, 0) * coalesce((r.rating - 1) / 4.0, 0.5) + 3 * 0.5)
        / (coalesce(r.rating_n, 0) + 3)                             as rating_p,
      (coalesce(r.n, 0) * coalesce((r.quiet - 1) / 4.0, 0.5) + 3 * 0.5)
        / (coalesce(r.n, 0) + 3)                                    as quiet_p,
      (coalesce(r.n, 0) * coalesce(r.comfort, 0.5) + 3 * 0.5)
        / (coalesce(r.n, 0) + 3)                                    as comfort_p
    from public.green_spaces g
    left join v on v.place_id = g.id
    left join r on r.place_id = g.id
    left join t on t.place_id = g.id
  )
  select coalesce(jsonb_agg(item order by enough desc, score desc, name), '[]'::jsonb)
  from (
    select
      g.name,
      round(100 * (0.40 * p.relief_p + 0.25 * p.rating_p
                 + 0.20 * p.quiet_p + 0.15 * p.comfort_p))::int     as score,
      (p.visit_n + p.review_n) >= greatest(coalesce(p_min_ratings, 3), 1)
                                                                    as enough,
      jsonb_build_object(
        'score',          round(100 * (0.40 * p.relief_p + 0.25 * p.rating_p
                                     + 0.20 * p.quiet_p + 0.15 * p.comfort_p))::int,
        'enough',         (p.visit_n + p.review_n) >= greatest(coalesce(p_min_ratings, 3), 1),
        'visit_count',    p.visit_n,
        'recent_visits',  p.recent,
        'avg_reduction',  round(p.reduction, 1),
        'rating_avg',     round(p.rating, 1),
        'rating_count',   p.rating_n,
        'quiet_avg',      round(p.quiet, 1),
        'review_count',   p.review_n,
        'top_tags',       coalesce(to_jsonb(p.tags), '[]'::jsonb),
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
    from parts p
    join public.green_spaces g on g.id = p.id
    left join public.green_spaces_with_stats gs on gs.id = g.id
  ) ranked;
$$;

revoke all on function public.get_recommended_places(integer) from public, anon;
grant execute on function public.get_recommended_places(integer) to authenticated;
