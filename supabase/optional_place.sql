-- Optional place for posts ("Share a moment") and My Day stories.
-- Run this once in the Supabase SQL editor (Dashboard > SQL > New query).
-- Safe to run again.
--
-- 0. user_places: places people add themselves (like Facebook's "custom
--    place"): a name and a pin. Shared, so the next person nearby can pick
--    it. Not verified green spaces: no visits or stress checks there.
-- 1. My Day: place_id and place_name may be empty; user_place_id links a
--    user place.
-- 2. Posts: user_place_id, and place_label for a typed name with no pin
--    ("Lola's backyard"). A plain photo post may have no place at all.
-- 3. create_post() takes the optional user place or typed name.
-- 4. feed_post_json() sends a user place's or typed place's name as
--    place_name, and the user place (with its pin) as user_place.
--
-- The app sends the new parameters only when they are used, so posts at a
-- green space keep working even before this file has been run.

-- ---------------------------------------------------------------------------
-- 0. User places
-- ---------------------------------------------------------------------------
create table if not exists public.user_places (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (char_length(name) between 1 and 60),
  lat        double precision not null check (lat between -90 and 90),
  lng        double precision not null check (lng between -180 and 180),
  created_by uuid not null default auth.uid()
             references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

create index if not exists user_places_lat_lng_idx
  on public.user_places (lat, lng);

-- Found through Google search ("Add a place"): the same Google place is
-- saved once and reused by everyone. Null for "add at my current location".
alter table public.user_places add column if not exists google_place_id text;
alter table public.user_places add column if not exists address text;
create unique index if not exists user_places_google_place_id_key
  on public.user_places (google_place_id)
  where google_place_id is not null;

-- Saves a user place, or returns the one already saved for that Google
-- place (so nobody makes duplicates).
create or replace function public.save_user_place(
  p_name text,
  p_lat double precision,
  p_lng double precision,
  p_google_place_id text default null,
  p_address text default null
)
returns public.user_places
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row  public.user_places;
  v_name text := left(regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g'), 60);
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  if v_name = '' then
    raise exception 'Add a name';
  end if;
  if p_google_place_id is not null then
    select * into v_row from public.user_places
    where google_place_id = p_google_place_id;
    if found then
      return v_row;
    end if;
  end if;
  insert into public.user_places
    (name, lat, lng, created_by, google_place_id, address)
  values
    (v_name, p_lat, p_lng, auth.uid(), nullif(trim(p_google_place_id), ''),
     nullif(left(trim(coalesce(p_address, '')), 200), ''))
  on conflict (google_place_id) where google_place_id is not null
  do update set name = public.user_places.name
  returning * into v_row;
  return v_row;
end;
$$;

revoke all on function public.save_user_place(text, double precision, double precision, text, text)
  from public, anon;
grant execute on function public.save_user_place(text, double precision, double precision, text, text)
  to authenticated;

alter table public.user_places enable row level security;

drop policy if exists "Signed-in users can see user places" on public.user_places;
create policy "Signed-in users can see user places"
  on public.user_places for select to authenticated
  using (true);

drop policy if exists "Users add their own places" on public.user_places;
create policy "Users add their own places"
  on public.user_places for insert to authenticated
  with check (created_by = auth.uid());

drop policy if exists "Users delete their own places" on public.user_places;
create policy "Users delete their own places"
  on public.user_places for delete to authenticated
  using (created_by = auth.uid());

-- User places near a point, nearest first (about p_radius_m metres).
create or replace function public.nearby_user_places(
  p_lat double precision,
  p_lng double precision,
  p_radius_m double precision default 3000
)
returns setof public.user_places
language sql
stable
set search_path = public
as $$
  select up.*
  from public.user_places up
  where up.lat between p_lat - p_radius_m / 111320.0
                   and p_lat + p_radius_m / 111320.0
    and up.lng between p_lng - p_radius_m / (111320.0 * cos(radians(p_lat)))
                   and p_lng + p_radius_m / (111320.0 * cos(radians(p_lat)))
  order by power(up.lat - p_lat, 2)
         + power((up.lng - p_lng) * cos(radians(p_lat)), 2)
  limit 30;
$$;

grant execute on function public.nearby_user_places(double precision, double precision, double precision)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 1. My Day
-- ---------------------------------------------------------------------------
alter table public.my_days alter column place_id drop not null;
alter table public.my_days alter column place_name drop not null;
alter table public.my_days
  add column if not exists user_place_id uuid
  references public.user_places (id) on delete set null;

-- ---------------------------------------------------------------------------
-- 2. Posts
-- ---------------------------------------------------------------------------
alter table public.posts add column if not exists place_label text;
alter table public.posts
  add column if not exists user_place_id uuid
  references public.user_places (id) on delete set null;

alter table public.posts drop constraint if exists posts_place_label_length;
alter table public.posts
  add constraint posts_place_label_length
  check (place_label is null or char_length(place_label) between 1 and 60);

-- A plain photo post no longer needs a place (it always has a photo:
-- create_post checks that).
alter table public.posts drop constraint if exists posts_place_or_run;

-- ---------------------------------------------------------------------------
-- 3. create_post (same as before, plus p_place_label and p_user_place_id;
--    the place is optional)
-- ---------------------------------------------------------------------------
drop function if exists public.create_post(uuid, text, text[], uuid);
drop function if exists public.create_post(uuid, text, text[], uuid, text);

create or replace function public.create_post(
  p_place_id uuid default null,
  p_caption text default '',
  p_photo_paths text[] default '{}',
  p_visit_id uuid default null,
  p_place_label text default null,
  p_user_place_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id        uuid;
  v_minutes   int;
  v_reduction int;
  v_path      text;
  v_i         int := 0;
  v_label     text;
  v_user_place uuid;
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  if coalesce(array_length(p_photo_paths, 1), 0) = 0 then
    raise exception 'Add at least one photo';
  end if;
  if array_length(p_photo_paths, 1) > 4 then
    raise exception 'You can add up to 4 photos';
  end if;
  if char_length(coalesce(p_caption, '')) > 500 then
    raise exception 'The caption is too long';
  end if;
  if p_place_id is not null
     and not exists (select 1 from public.green_spaces where id = p_place_id)
  then
    raise exception 'Place not found';
  end if;

  -- A user place, or else a typed name, only when no green space was picked.
  if p_place_id is null and p_user_place_id is not null then
    if not exists (select 1 from public.user_places where id = p_user_place_id)
    then
      raise exception 'Place not found';
    end if;
    v_user_place := p_user_place_id;
  elsif p_place_id is null then
    v_label := nullif(
      left(regexp_replace(trim(coalesce(p_place_label, '')), '\s+', ' ', 'g'), 60),
      ''
    );
  end if;

  if p_visit_id is not null then
    select round(extract(epoch from (v.exit_time - v.entry_time)) / 60)::int,
           s.stress_reduction_score
      into v_minutes, v_reduction
    from public.visits v
    join public.visit_summaries s on s.visit_id = v.id
    where v.id = p_visit_id and v.user_id = auth.uid() and v.status = 'completed';
  end if;

  insert into public.posts
    (user_id, place_id, user_place_id, place_label, caption, visit_id,
     visit_minutes, stress_reduction)
  values
    (auth.uid(), p_place_id, v_user_place, v_label,
     nullif(trim(coalesce(p_caption, '')), ''),
     case when v_minutes is null and v_reduction is null then null else p_visit_id end,
     v_minutes, v_reduction)
  returning id into v_id;

  foreach v_path in array p_photo_paths loop
    if split_part(v_path, '/', 1) <> auth.uid()::text then
      raise exception 'Invalid photo path';
    end if;
    insert into public.post_media (post_id, storage_path, sort_order)
    values (v_id, v_path, v_i);
    v_i := v_i + 1;
  end loop;

  return v_id;
end;
$$;

revoke all on function public.create_post(uuid, text, text[], uuid, text, uuid)
  from public, anon;
grant execute on function public.create_post(uuid, text, text[], uuid, text, uuid)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Feed JSON: place_name falls back to the typed place
--    (copied from activity_posts.sql; place_name, user_place and the
--    user_places join are new)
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
    -- A green space's name, else a user place's, else a typed name.
    'place_name',       coalesce(g.name, up.name, p.place_label),
    'user_place',       case when up.id is null then null else
                          jsonb_build_object('id', up.id, 'name', up.name,
                                             'lat', up.lat, 'lng', up.lng)
                        end,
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
  left join public.user_places up on up.id = p.user_place_id
  where p.id = p_id;
$$;

revoke all on function public.feed_post_json(uuid, boolean)
  from public, anon, authenticated;
