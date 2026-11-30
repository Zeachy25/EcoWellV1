-- =====================================================================
-- EcoWell | Place reviews: overall stars + quiet level, one per person
-- Run in Supabase: SQL Editor -> New query -> paste -> Run
-- Safe to run more than once.
--
-- * place_reviews: one row per (place, user). Only people with a completed
--   visit at the place can write or update it.
-- * Old quiet_ratings are copied in once (latest visit per person) as the
--   quiet level, with no stars, so places keep their current Quiet Score.
-- * get_green_spaces() now also returns rating_avg and review_count, and its
--   quiet_score_avg / quiet_rating_count come from these reviews.
-- * get_place_review_summary() and get_place_reviews() feed the place page.
-- * place_comments is no longer used by the app. Its data is kept.
-- =====================================================================

create table if not exists public.place_reviews (
  id          uuid not null default gen_random_uuid() primary key,
  place_id    uuid not null references public.green_spaces (id) on delete cascade,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  visit_id    uuid references public.visits (id) on delete set null,
  rating      smallint check (rating between 1 and 5),        -- overall stars
  quiet_level smallint not null check (quiet_level between 1 and 5),
  tags        text[] not null default '{}'
              check (tags <@ array['birdsong', 'shade', 'not_crowded',
                                   'clean', 'fresh_air', 'benches']::text[]),
  body        text check (body is null or char_length(body) between 1 and 500),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint place_reviews_one_per_user unique (place_id, user_id)
);

create index if not exists place_reviews_place_updated_idx
  on public.place_reviews (place_id, updated_at desc);

-- updated_at follows every edit (used for "updated" and for sorting).
create or replace function public.place_reviews_touch()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  new.created_at := old.created_at;
  return new;
end;
$$;

drop trigger if exists place_reviews_touch on public.place_reviews;
create trigger place_reviews_touch
  before update on public.place_reviews
  for each row execute function public.place_reviews_touch();

-- ---------------------------------------------------------------------------
-- RLS: everyone signed in can read; only visitors can write their own.
-- ---------------------------------------------------------------------------
alter table public.place_reviews enable row level security;

create or replace function public.has_completed_visit(p_place_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.visits v
    where v.user_id = auth.uid()
      and v.place_id = p_place_id
      and v.status = 'completed'
  );
$$;

grant execute on function public.has_completed_visit(uuid) to authenticated;

drop policy if exists "place_reviews select" on public.place_reviews;
create policy "place_reviews select"
  on public.place_reviews for select
  to authenticated
  using (true);

drop policy if exists "place_reviews insert visitor" on public.place_reviews;
create policy "place_reviews insert visitor"
  on public.place_reviews for insert
  to authenticated
  with check (user_id = auth.uid() and public.has_completed_visit(place_id));

drop policy if exists "place_reviews update visitor" on public.place_reviews;
create policy "place_reviews update visitor"
  on public.place_reviews for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and public.has_completed_visit(place_id));

drop policy if exists "place_reviews delete own" on public.place_reviews;
create policy "place_reviews delete own"
  on public.place_reviews for delete
  to authenticated
  using (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- One-time copy of old quiet ratings (latest completed visit per person).
-- ---------------------------------------------------------------------------
insert into public.place_reviews
  (place_id, user_id, visit_id, quiet_level, created_at, updated_at)
select distinct on (v.place_id, q.user_id)
       v.place_id,
       q.user_id,
       q.visit_id,
       q.score,
       coalesce(v.exit_time, v.entry_time),
       coalesce(v.exit_time, v.entry_time)
from public.quiet_ratings q
join public.visits v on v.id = q.visit_id
where q.score between 1 and 5
  and v.status = 'completed'
order by v.place_id, q.user_id, v.entry_time desc
on conflict (place_id, user_id) do nothing;

-- ---------------------------------------------------------------------------
-- get_green_spaces(): same columns as before + rating_avg, review_count.
-- ---------------------------------------------------------------------------
drop function if exists public.get_green_spaces();

create function public.get_green_spaces()
returns table (
  id                 uuid,
  name               text,
  description        text,
  category           text,
  address            text,
  photo_url          text,
  lat                double precision,
  lng                double precision,
  boundary_geojson   jsonb,
  quiet_score_avg    numeric,
  quiet_rating_count bigint,
  rating_avg         numeric,
  review_count       bigint
)
language sql
stable
as $$
  select g.id,
         g.name,
         g.description,
         g.category,
         g.address,
         g.photo_url,
         st_y(g.center::geometry),
         st_x(g.center::geometry),
         st_asgeojson(g.boundary::geometry)::jsonb,
         round(r.quiet_avg, 2),
         coalesce(r.review_count, 0),
         round(r.rating_avg, 2),
         coalesce(r.review_count, 0)
  from public.green_spaces g
  left join (
    select place_id,
           avg(quiet_level)::numeric as quiet_avg,
           avg(rating)::numeric      as rating_avg,
           count(*)                  as review_count
    from public.place_reviews
    group by place_id
  ) r on r.place_id = g.id
  order by g.name;
$$;

grant execute on function public.get_green_spaces() to anon, authenticated;

-- ---------------------------------------------------------------------------
-- get_place_review_summary(place): averages, 5..1 star counts, tag counts
-- and the signed-in user's own review.
-- ---------------------------------------------------------------------------
create or replace function public.get_place_review_summary(p_place_id uuid)
returns jsonb
language sql
stable
set search_path = public
as $$
  select jsonb_build_object(
    'review_count', (select count(*) from place_reviews where place_id = p_place_id),
    'rating_avg',   (select round(avg(rating)::numeric, 2)
                     from place_reviews where place_id = p_place_id),
    'quiet_avg',    (select round(avg(quiet_level)::numeric, 2)
                     from place_reviews where place_id = p_place_id),
    'stars', (
      select jsonb_agg(
               (select count(*) from place_reviews
                where place_id = p_place_id and rating = s)
               order by s)
      from generate_series(1, 5) s
    ),
    'tags', coalesce((
      select jsonb_agg(jsonb_build_object('tag', t.tag, 'count', t.n)
                       order by t.n desc, t.tag)
      from (
        select unnest(tags) as tag, count(*) as n
        from place_reviews
        where place_id = p_place_id
        group by 1
      ) t
    ), '[]'::jsonb),
    'mine', (
      select to_jsonb(r) - 'visit_id'
      from place_reviews r
      where r.place_id = p_place_id and r.user_id = auth.uid()
    )
  );
$$;

grant execute on function public.get_place_review_summary(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- get_place_reviews(place, limit, before): newest first, with the author.
-- p_before = updated_at of the last review already shown (for "Load more").
-- ---------------------------------------------------------------------------
create or replace function public.get_place_reviews(
  p_place_id uuid,
  p_limit    int default 20,
  p_before   timestamptz default null
)
returns jsonb
language sql
stable
set search_path = public
as $$
  select coalesce(jsonb_agg(page.item order by page.ts desc), '[]'::jsonb)
  from (
    select r.updated_at as ts,
           jsonb_build_object(
             'id',            r.id,
             'place_id',      r.place_id,
             'user_id',       r.user_id,
             'rating',        r.rating,
             'quiet_level',   r.quiet_level,
             'tags',          r.tags,
             'body',          r.body,
             'created_at',    r.created_at,
             'updated_at',    r.updated_at,
             'author_name',   pr.full_name,
             'author_avatar', pr.avatar_url
           ) as item
    from place_reviews r
    left join public_profiles pr on pr.id = r.user_id
    where r.place_id = p_place_id
      and (p_before is null or r.updated_at < p_before)
    order by r.updated_at desc
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
  ) page;
$$;

grant execute on function public.get_place_reviews(uuid, int, timestamptz) to authenticated;
