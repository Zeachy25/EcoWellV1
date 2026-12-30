-- =====================================================================
-- EcoWell | Discovered by the community
--
-- Recommends places that are NOT registered green spaces, using the posts
-- of users. Run in Supabase: SQL Editor -> New query -> paste -> Run,
-- AFTER optional_place.sql and consents.sql. Safe to run again.
--
-- How a place gets recommended
--   1. A user posts at a place that is not registered and answers "How
--      calming is this place?" (and maybe "How quiet was it?").
--   2. Posts near each other are grouped into one place. The grouping is
--      based on P-DBSCAN (Kisilevich, Mansmann and Keim, 2010): a post is
--      a "core" when enough DIFFERENT USERS posted within the radius, and
--      cores near each other join into one place. The adaptive density
--      step of the paper is left out (the community is still small).
--   3. The place is shown when at least min_users different users rated it
--      and MORE THAN HALF of them said "Very calming" or "Calming"
--      (top-two-box). No weights and no combined score.
--   4. Order: most different users first, then the newest post.
--
-- One user counts once per place: only their newest rating there is used.
--
-- What is here
--   community_place_rules()   the numbers (change them in one place)
--   user_place_ratings        one rating per post
--   user_place_reports        "Report this place"
--   create_rated_post()       saves the post and its rating together
--   get_community_places()    the recommended places
--   report_user_place()       reports a place
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. The rules. To test 2, 3 and 5 users, change min_users and run ONLY
--    this function again.
-- ---------------------------------------------------------------------
create or replace function public.community_place_rules()
returns table (min_users integer, radius_m double precision, max_reports integer)
language sql
immutable
as $$
  select 3,                      -- different users needed for a place
         30::double precision,   -- posts within this many metres group
         3;                      -- this many reporters hide a place
$$;

revoke all on function public.community_place_rules() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2. Ratings: the predefined answers given in a post
-- ---------------------------------------------------------------------
create table if not exists public.user_place_ratings (
  post_id         uuid primary key
                  references public.posts (id) on delete cascade,
  user_id         uuid not null
                  references auth.users (id) on delete cascade,
  user_place_id   uuid not null
                  references public.user_places (id) on delete cascade,
  calm            text not null check (calm in
                  ('very_calming', 'calming', 'okay', 'not_calming', 'not_nature')),
  quiet_level     smallint check (quiet_level between 1 and 5),
  -- Where the location came from: the photo file, the phone's GPS when the
  -- photo was taken in EcoWell, or added by hand. All three count; it is
  -- kept so hand-added ones can be studied (or left out) later.
  location_source text not null check (location_source in
                  ('photo', 'camera', 'manual')),
  lat             double precision not null check (lat between -85 and 85),
  lng             double precision not null check (lng between -180 and 180),
  geog            geography(Point, 4326) generated always as
                  (st_setsrid(st_makepoint(lng, lat), 4326)::geography) stored,
  created_at      timestamptz not null default now()
);

create index if not exists user_place_ratings_geog_idx
  on public.user_place_ratings using gist (geog);
create index if not exists user_place_ratings_place_idx
  on public.user_place_ratings (user_place_id);
create index if not exists user_place_ratings_user_idx
  on public.user_place_ratings (user_id);

-- People can read only their own ratings. Others see totals only, through
-- get_community_places(). Writing goes through create_rated_post().
alter table public.user_place_ratings enable row level security;

drop policy if exists "Users read their own place ratings"
  on public.user_place_ratings;
create policy "Users read their own place ratings"
  on public.user_place_ratings for select to authenticated
  using (user_id = auth.uid());

revoke all on public.user_place_ratings from anon, authenticated;
grant select on public.user_place_ratings to authenticated;

-- ---------------------------------------------------------------------
-- 3. Reports: hidden at once for the person who reported, and for
--    everyone when max_reports different users reported the place.
-- ---------------------------------------------------------------------
create table if not exists public.user_place_reports (
  user_place_id uuid not null
                references public.user_places (id) on delete cascade,
  user_id       uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  reason        text not null check (reason in
                ('private', 'not_nature', 'unsafe', 'wrong_location')),
  created_at    timestamptz not null default now(),
  primary key (user_place_id, user_id)
);

alter table public.user_place_reports enable row level security;

drop policy if exists "Users read their own place reports"
  on public.user_place_reports;
create policy "Users read their own place reports"
  on public.user_place_reports for select to authenticated
  using (user_id = auth.uid());

revoke all on public.user_place_reports from anon, authenticated;
grant select on public.user_place_reports to authenticated;

-- ---------------------------------------------------------------------
-- 4. create_rated_post: the post and its rating, both or neither. The
--    post itself is made by the existing create_post().
-- ---------------------------------------------------------------------
create or replace function public.create_rated_post(
  p_user_place_id   uuid,
  p_caption         text,
  p_photo_paths     text[],
  p_calm            text,
  p_quiet_level     integer default null,
  p_location_source text default 'manual',
  p_lat             double precision default null,
  p_lng             double precision default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_post  uuid;
  v_place public.user_places;
  v_lat   double precision;
  v_lng   double precision;
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;

  select * into v_place from public.user_places where id = p_user_place_id;
  if not found then
    raise exception 'Place not found';
  end if;

  v_post := public.create_post(
    p_caption       => p_caption,
    p_photo_paths   => p_photo_paths,
    p_user_place_id => p_user_place_id
  );

  -- Where the photo was taken. A place added by hand uses the place's pin,
  -- and so does a photo spot that is not near the tagged place.
  v_lat := v_place.lat;
  v_lng := v_place.lng;
  if p_location_source in ('photo', 'camera')
     and p_lat between -85 and 85 and p_lng between -180 and 180
     and st_dwithin(
           st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography,
           st_setsrid(st_makepoint(v_place.lng, v_place.lat), 4326)::geography,
           200)
  then
    v_lat := p_lat;
    v_lng := p_lng;
  end if;

  insert into public.user_place_ratings
    (post_id, user_id, user_place_id, calm, quiet_level, location_source,
     lat, lng)
  values
    (v_post, auth.uid(), p_user_place_id, p_calm,
     -- "Not a nature spot" has no quiet answer.
     case when p_calm = 'not_nature' then null else p_quiet_level end,
     p_location_source, v_lat, v_lng);

  return v_post;
end;
$$;

revoke all on function public.create_rated_post(uuid, text, text[], text, integer, text, double precision, double precision)
  from public, anon;
grant execute on function public.create_rated_post(uuid, text, text[], text, integer, text, double precision, double precision)
  to authenticated;

-- ---------------------------------------------------------------------
-- 5. get_community_places: the recommended places, best first.
--    Returns totals only, never who gave which answer.
-- ---------------------------------------------------------------------
create or replace function public.get_community_places(p_limit integer default 10)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  with rules as (
    select * from public.community_place_rules()
  ),
  -- Ratings that count: the user still shares community content (Consent
  -- A), and the spot is not inside a registered green space (10 m
  -- tolerance, or 50 m around the center of a place with no boundary).
  pts as materialized (
    select r.post_id, r.user_id, r.user_place_id, r.calm, r.quiet_level,
           r.created_at, r.lat, r.lng
    from public.user_place_ratings r
    where public.shares_community(r.user_id)
      and not exists (
        select 1
        from public.green_spaces g
        where case
          when g.boundary is not null
            then st_dwithin(g.boundary::geography, r.geog, 10)
          else st_dwithin(g.center::geography, r.geog, 60)
        end
      )
  ),
  -- Posts within the radius of each other (found with the map index on
  -- user_place_ratings, so it stays fast as posts grow).
  pairs as materialized (
    select a.post_id, a.user_id, b.post_id as near_post, b.user_id as near_user,
           st_distance(a.geog, b.geog) as metres
    from public.user_place_ratings a
    join public.user_place_ratings b
      on st_dwithin(a.geog, b.geog,
                    (select radius_m from public.community_place_rules()))
    where a.post_id in (select post_id from pts)
      and b.post_id in (select post_id from pts)
  ),
  -- P-DBSCAN "core": at least (min_users - 1) OTHER users posted within
  -- the radius. More posts from the same user do not help.
  core as (
    select p.post_id, p.lat, p.lng
    from pts p
    join (
      select post_id, count(distinct near_user)
               filter (where near_user <> user_id) as others
      from pairs
      group by post_id
    ) c on c.post_id = p.post_id
    where c.others >= (select min_users from rules) - 1
  ),
  -- Map metres are stretched away from the equator, so the radius is
  -- stretched the same way (by the middle latitude of the posts).
  stretch as (
    select 1 / cos(radians(coalesce(
             percentile_cont(0.5) within group (order by lat), 0))) as k
    from core
  ),
  -- Cores near each other become one place.
  core_groups as (
    select c.post_id,
           st_clusterdbscan(
             st_transform(st_setsrid(st_makepoint(c.lng, c.lat), 4326), 3857),
             eps := (select radius_m from rules) * (select k from stretch),
             minpoints := 1
           ) over () as grp
    from core c
  ),
  -- Every other post joins the group of the nearest core in the radius.
  grouped as (
    select distinct on (p.post_id) p.*, cg.grp
    from pts p
    join pairs on pairs.post_id = p.post_id
    join core_groups cg on cg.post_id = pairs.near_post
    order by p.post_id, pairs.metres, cg.grp
  ),
  -- One rating per user per place: the newest.
  latest as (
    select distinct on (grp, user_id) *
    from grouped
    order by grp, user_id, created_at desc, post_id
  ),
  totals as (
    select grp,
           count(*)                                        as users,
           count(*) filter (where calm = 'very_calming')   as very_calming,
           count(*) filter (where calm = 'calming')        as calming,
           count(*) filter (where calm = 'okay')           as okay,
           count(*) filter (where calm = 'not_calming')    as not_calming,
           count(*) filter (where calm = 'not_nature')     as not_nature,
           round(avg(quiet_level), 1)                      as quiet_avg,
           count(quiet_level)                              as quiet_count,
           max(created_at)                                 as last_at
    from latest
    group by grp
  ),
  -- The name and pin people used most (a real name before the fallback
  -- "Photo location").
  named as (
    select distinct on (g.grp) g.grp, up.id, up.name, up.address, up.lat, up.lng
    from (
      select grp, user_place_id, count(distinct user_id) as n,
             max(created_at) as last_at
      from grouped
      group by grp, user_place_id
    ) g
    join public.user_places up on up.id = g.user_place_id
    order by g.grp, (up.name = 'Photo location'), g.n desc, g.last_at desc, up.id
  ),
  -- The photo: first photo of the most liked post there, newest if tied.
  photo as (
    select distinct on (x.grp) x.grp, x.post_id, x.storage_path, x.user_id
    from (
      select g.grp, g.post_id, g.user_id, g.created_at, m.storage_path,
             (select count(*) from public.post_likes l
              where l.post_id = g.post_id) as likes
      from grouped g
      cross join lateral (
        select pm.storage_path from public.post_media pm
        where pm.post_id = g.post_id
        order by pm.sort_order
        limit 1
      ) m
      where g.calm <> 'not_nature'
    ) x
    order by x.grp, x.likes desc, x.created_at desc, x.post_id
  ),
  reports as (
    select g.grp,
           count(distinct rp.user_id)            as reporters,
           bool_or(rp.user_id = auth.uid())      as by_me
    from (select distinct grp, user_place_id from grouped) g
    join public.user_place_reports rp on rp.user_place_id = g.user_place_id
    group by g.grp
  ),
  shown as (
    select t.*, n.id, n.name, n.address, n.lat, n.lng,
           ph.post_id as photo_post_id, ph.storage_path as photo_path,
           pr.full_name as photo_by
    from totals t
    cross join rules
    join named n on n.grp = t.grp
    join photo ph on ph.grp = t.grp
    left join public.public_profiles pr on pr.id = ph.user_id
    left join reports rp on rp.grp = t.grp
    where auth.uid() is not null
      and t.users >= rules.min_users
      -- More than half say it is calming.
      and (t.very_calming + t.calming) * 2 > t.users
      and coalesce(rp.reporters, 0) < rules.max_reports
      and not coalesce(rp.by_me, false)
    order by t.users desc, t.last_at desc, n.id
    limit least(greatest(coalesce(p_limit, 10), 1), 50)
  )
  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id',            s.id,
      'name',          s.name,
      'address',       s.address,
      'lat',           s.lat,
      'lng',           s.lng,
      'user_count',    s.users,
      'very_calming',  s.very_calming,
      'calming',       s.calming,
      'okay',          s.okay,
      'not_calming',   s.not_calming,
      'not_nature',    s.not_nature,
      'quiet_avg',     s.quiet_avg,
      'quiet_count',   s.quiet_count,
      'photo_path',    s.photo_path,
      'photo_post_id', s.photo_post_id,
      'photo_by',      s.photo_by
    ) order by s.users desc, s.last_at desc, s.id
  ), '[]'::jsonb)
  from shown s;
$$;

revoke all on function public.get_community_places(integer) from public, anon;
grant execute on function public.get_community_places(integer) to authenticated;

-- ---------------------------------------------------------------------
-- 6. report_user_place: one report per user per place (a new reason
--    replaces the old one).
-- ---------------------------------------------------------------------
create or replace function public.report_user_place(
  p_user_place_id uuid,
  p_reason        text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Not signed in';
  end if;
  insert into public.user_place_reports (user_place_id, user_id, reason)
  values (p_user_place_id, auth.uid(), p_reason)
  on conflict (user_place_id, user_id)
  do update set reason = excluded.reason, created_at = now();
end;
$$;

revoke all on function public.report_user_place(uuid, text) from public, anon;
grant execute on function public.report_user_place(uuid, text) to authenticated;
