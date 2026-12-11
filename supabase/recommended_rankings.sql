-- =====================================================================
-- Recommended green spaces: four simple rankings (replaces the weighted
-- "Good place score" in recommended_places.sql).
--
-- No weights and no combined score. For every green space this returns
-- plain totals, and the app ranks places by ONE of them at a time:
--   Most calming   average Stress Reduction Score (PSS-4 before minus
--                  after) of completed visits in the last 180 days
--   Quietest       the place's Quiet Score (average from visitors)
--   Top rated      average star rating in reviews
--   Most visited   number of completed visits in the last 180 days
--
-- The app only ranks a place by a value once it has at least 3 visits /
-- ratings behind that value, so one visitor cannot put a place on top.
--
-- Visits are private (RLS: own rows only), so this runs as definer and
-- returns ONLY totals per place. Never who visited or when.
--
-- Run in Supabase: SQL Editor -> New query -> paste -> Run, AFTER
-- recommended_places.sql. Safe to run again. Same function name and
-- argument, so the app needs no other change on the server.
-- =====================================================================

create or replace function public.get_recommended_places(
  p_min_ratings integer default 3 -- kept for older app versions; unused
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with v as (
    select place_id,
           count(*)                                      as n,
           count(stress_reduction_score)                 as scored,
           avg(stress_reduction_score)                   as reduction,
           count(*) filter (where entry_time >= now() - interval '30 days')
                                                         as recent
    from public.visit_summaries
    where status = 'completed'
      and entry_time >= now() - interval '180 days'
    group by place_id
  ),
  r as (
    select place_id,
           count(*)        as n,
           avg(rating)     as rating,
           count(rating)   as rating_n,
           avg(quiet_level) as quiet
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
  )
  select coalesce(jsonb_agg(item order by name), '[]'::jsonb)
  from (
    select
      g.name,
      jsonb_build_object(
        'visit_count',    coalesce(v.n, 0),
        'scored_visits',  coalesce(v.scored, 0),
        'recent_visits',  coalesce(v.recent, 0),
        'avg_reduction',  round(v.reduction, 1),
        'rating_avg',     round(r.rating, 1),
        'rating_count',   coalesce(r.rating_n, 0),
        'quiet_avg',      round(r.quiet, 1),
        'review_count',   coalesce(r.n, 0),
        'top_tags',       coalesce(to_jsonb(t.tags), '[]'::jsonb),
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
    from public.green_spaces g
    left join v on v.place_id = g.id
    left join r on r.place_id = g.id
    left join t on t.place_id = g.id
    left join public.green_spaces_with_stats gs on gs.id = g.id
  ) places;
$$;

revoke all on function public.get_recommended_places(integer) from public, anon;
grant execute on function public.get_recommended_places(integer) to authenticated;
