-- Sharing runs and visits to the Explore feed.
-- Run this once in the Supabase SQL editor (Dashboard > SQL > New query),
-- AFTER post_shares.sql, runs.sql and place_reviews.sql.
-- Safe to run again (IF NOT EXISTS / OR REPLACE / DROP ... IF EXISTS).
--
-- What it does:
--   1. A post can carry a run: a copy of its numbers and its route (with the
--      start and finish already cut off by the app when the user keeps
--      "Hide start and finish" on), so the runs table itself stays private.
--   2. A run post does not need a place.
--   3. The quiet score on a post is now the poster's own quiet level from
--      that visit (quiet_ratings), not the place's average. A post without
--      a visit shows no quiet score.
--   4. create_run_post() and create_visit_post(): posts that carry a run or
--      one exact visit, with optional photos. (create_post stays as it is
--      for plain photo posts.)
--   5. get_post() returns the same JSON as the feed, run and quiet included.

-- ---------------------------------------------------------------------------
-- 1 + 2. Columns and rules
-- ---------------------------------------------------------------------------
alter table public.posts
  add column if not exists visit_id uuid,
  add column if not exists run_id uuid,
  add column if not exists run_type text,
  add column if not exists run_title text,
  add column if not exists run_distance_m double precision,
  add column if not exists run_duration_s integer,
  add column if not exists run_route jsonb;

-- Deleting the run later keeps the post (it holds its own copy).
alter table public.posts
  drop constraint if exists posts_run_id_fkey;
alter table public.posts
  add constraint posts_run_id_fkey
  foreign key (run_id) references public.runs (id) on delete set null;

alter table public.posts
  alter column place_id drop not null;

-- Every post still says what it is about: a place, a run, or a share.
alter table public.posts
  drop constraint if exists posts_place_or_run;
alter table public.posts
  add constraint posts_place_or_run
  check (
    place_id is not null
    or run_distance_m is not null
    or shared_post_id is not null
  );

alter table public.posts
  drop constraint if exists posts_run_type_check;
alter table public.posts
  add constraint posts_run_type_check
  check (run_type is null or run_type in ('walk', 'run'));

create index if not exists posts_run_id_idx on public.posts (run_id);

-- ---------------------------------------------------------------------------
-- 3. Feed JSON: + quiet_level (this visit's), + run
-- ---------------------------------------------------------------------------
create or replace function public.feed_post_json(
  p_id uuid,
  p_include_shared boolean default true
)
returns jsonb
language sql
security definer
set search_path = public
stable
as $$
  select jsonb_build_object(
    'id',               p.id,
    'caption',          p.caption,
    'created_at',       p.created_at,
    'author', jsonb_build_object(
      'id', pr.id,
      'name', pr.full_name,
      'avatar_url', pr.avatar_url
    ),
    'place_id',         p.place_id,
    'place_name',       g.name,
    'place_address',    g.address,
    -- The place's average (kept for older app versions; no longer shown
    -- on posts).
    'place_score',      gs.quiet_score_avg,
    -- The poster's own quiet level (1-5) from the visit in this post.
    'quiet_level', (
      select q.score
      from public.quiet_ratings q
      where p.visit_id is not null
        and q.visit_id = p.visit_id
      limit 1
    ),
    'photos', coalesce(
      (select jsonb_agg(m.storage_path order by m.sort_order)
       from public.post_media m where m.post_id = p.id), '[]'::jsonb),
    'like_count',    (select count(*) from public.post_likes l where l.post_id = p.id),
    'comment_count', (select count(*) from public.post_comments c where c.post_id = p.id),
    'liked_by_me',   exists (
      select 1 from public.post_likes l
      where l.post_id = p.id and l.user_id = auth.uid()
    ),
    'likers', coalesce(
      (select jsonb_agg(jsonb_build_object('name', lp.full_name, 'avatar_url', lp.avatar_url))
       from (
         select l.user_id
         from public.post_likes l
         where l.post_id = p.id
         order by l.created_at desc
         limit 3
       ) x
       join public.public_profiles lp on lp.id = x.user_id), '[]'::jsonb),
    'visit_minutes',    p.visit_minutes,
    'stress_reduction', p.stress_reduction,
    'run', case
      when p.run_distance_m is not null then jsonb_build_object(
        'type',       p.run_type,
        'title',      p.run_title,
        'distance_m', p.run_distance_m,
        'duration_s', p.run_duration_s,
        'route',      coalesce(p.run_route, '[]'::jsonb)
      )
      else null
    end,
    'shared_post_id',   p.shared_post_id,
    'shared_place_id',  p.shared_place_id,
    'shared_post', case
      when p_include_shared and p.shared_post_id is not null
        then public.feed_post_json(p.shared_post_id, false)
      else null
    end,
    'shared_place', case
      when p_include_shared and p.shared_place_id is not null
        then (
          select jsonb_build_object(
            'id',                 sg.id,
            'name',               sg.name,
            'description',        sg.description,
            'category',           sg.category,
            'address',            sg.address,
            'photo_url',          sg.photo_url,
            'lat',                st_y(sg.center::geometry),
            'lng',                st_x(sg.center::geometry),
            'boundary_geojson',   st_asgeojson(sg.boundary::geometry)::jsonb,
            'quiet_score_avg',    sgs.quiet_score_avg,
            'quiet_rating_count', sgs.quiet_rating_count
          )
          from public.green_spaces sg
          left join public.green_spaces_with_stats sgs on sgs.id = sg.id
          where sg.id = p.shared_place_id
        )
      else null
    end
  )
  from public.posts p
  join public.public_profiles pr on pr.id = p.user_id
  left join public.green_spaces g on g.id = p.place_id
  left join public.green_spaces_with_stats gs on gs.id = p.place_id
  where p.id = p_id;
$$;

revoke all on function public.feed_post_json(uuid, boolean)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. create_run_post
--   p_route: [[lat, lng], ...] as the app prepared it (start and finish cut
--   off when the user chose to hide them). At most 1000 points.
-- ---------------------------------------------------------------------------
create or replace function public.create_run_post(
  p_run_id uuid,
  p_caption text default '',
  p_photo_paths text[] default '{}',
  p_place_id uuid default null,
  p_title text default null,
  p_route jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_run public.runs%rowtype;
  v_id uuid := gen_random_uuid();
  v_path text;
  v_i integer := 0;
begin
  if v_user is null then
    raise exception 'Not signed in';
  end if;

  select * into v_run from public.runs where id = p_run_id;
  if not found or v_run.user_id <> v_user then
    raise exception 'Run not found';
  end if;

  if p_place_id is not null
     and not exists (select 1 from public.green_spaces where id = p_place_id)
  then
    raise exception 'Place not found';
  end if;

  if jsonb_typeof(coalesce(p_route, '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p_route, '[]'::jsonb)) > 1000
  then
    raise exception 'Invalid route';
  end if;

  if coalesce(array_length(p_photo_paths, 1), 0) > 4 then
    raise exception 'Too many photos';
  end if;

  insert into public.posts (
    id, user_id, place_id, caption, created_at,
    run_id, run_type, run_title, run_distance_m, run_duration_s, run_route
  ) values (
    v_id,
    v_user,
    p_place_id,
    left(coalesce(p_caption, ''), 500),
    now(),
    v_run.id,
    v_run.activity_type,
    left(nullif(trim(coalesce(p_title, '')), ''), 80),
    v_run.distance_m,
    v_run.duration_s,
    coalesce(p_route, '[]'::jsonb)
  );

  -- Photos must be the caller's own uploads (their folder in post-media).
  foreach v_path in array coalesce(p_photo_paths, '{}') loop
    if split_part(v_path, '/', 1) <> v_user::text then
      raise exception 'Invalid photo';
    end if;
    insert into public.post_media (post_id, storage_path, sort_order)
    values (v_id, v_path, v_i);
    v_i := v_i + 1;
  end loop;

  return v_id;
end;
$$;

grant execute on function public.create_run_post(uuid, text, text[], uuid, text, jsonb)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 4b. create_visit_post: a post about one finished visit of the caller.
--   The place, minutes and stress change come from the visit itself, so the
--   app cannot attach someone else's visit or change the numbers.
-- ---------------------------------------------------------------------------
create or replace function public.create_visit_post(
  p_visit_id uuid,
  p_caption text default '',
  p_photo_paths text[] default '{}'
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_visit record;
  v_id uuid := gen_random_uuid();
  v_path text;
  v_i integer := 0;
begin
  if v_user is null then
    raise exception 'Not signed in';
  end if;

  select vs.place_id, vs.entry_time, vs.exit_time, vs.stress_reduction_score
    into v_visit
  from public.visit_summaries vs
  where vs.visit_id = p_visit_id
    and vs.user_id = v_user
    and vs.status = 'completed'
    and vs.exit_time is not null;
  if not found then
    raise exception 'Visit not found';
  end if;

  if coalesce(array_length(p_photo_paths, 1), 0) > 4 then
    raise exception 'Too many photos';
  end if;

  insert into public.posts (
    id, user_id, place_id, caption, created_at,
    visit_id, visit_minutes, stress_reduction
  ) values (
    v_id,
    v_user,
    v_visit.place_id,
    left(coalesce(p_caption, ''), 500),
    now(),
    p_visit_id,
    greatest(0, floor(extract(epoch from (v_visit.exit_time - v_visit.entry_time)) / 60))::integer,
    v_visit.stress_reduction_score
  );

  foreach v_path in array coalesce(p_photo_paths, '{}') loop
    if split_part(v_path, '/', 1) <> v_user::text then
      raise exception 'Invalid photo';
    end if;
    insert into public.post_media (post_id, storage_path, sort_order)
    values (v_id, v_path, v_i);
    v_i := v_i + 1;
  end loop;

  return v_id;
end;
$$;

grant execute on function public.create_visit_post(uuid, text, text[])
  to authenticated;

-- ---------------------------------------------------------------------------
-- 5. get_post: one post, same JSON as the feed
-- ---------------------------------------------------------------------------
drop function if exists public.get_post(uuid);
create function public.get_post(p_id uuid)
returns jsonb
language sql
security definer
set search_path = public
stable
as $$
  select public.feed_post_json(p_id);
$$;

grant execute on function public.get_post(uuid) to authenticated;

notify pgrst, 'reload schema';
