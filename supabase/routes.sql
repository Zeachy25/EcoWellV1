-- Daily directions limit for the `route` Edge Function (Google Routes API).
-- Same pattern as the AI limit in ai.sql. Safe to run again.

create table if not exists public.route_usage (
  user_id uuid not null references auth.users (id) on delete cascade,
  usage_date date not null default current_date,
  request_count integer not null default 0 check (request_count >= 0),
  primary key (user_id, usage_date)
);

alter table public.route_usage enable row level security;

-- Users may read their own usage. Only the Edge Function writes.
drop policy if exists "Users read own route usage" on public.route_usage;
create policy "Users read own route usage"
  on public.route_usage for select
  using (auth.uid() = user_id);

grant select on public.route_usage to authenticated;

-- ---------------------------------------------------------------------------
-- Quota helpers (service role only)
-- ---------------------------------------------------------------------------

create or replace function public.consume_route_quota(
  p_user_id uuid,
  p_limit integer default 150
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
  v_limit integer := greatest(coalesce(p_limit, 150), 1);
begin
  insert into public.route_usage (user_id, usage_date, request_count)
  values (p_user_id, current_date, 1)
  on conflict (user_id, usage_date)
  do update set request_count = public.route_usage.request_count + 1
  returning request_count into v_count;

  if v_count > v_limit then
    update public.route_usage
      set request_count = greatest(request_count - 1, 0)
      where user_id = p_user_id and usage_date = current_date;
    return false;
  end if;

  return true;
end;
$$;

create or replace function public.refund_route_quota(p_user_id uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update public.route_usage
    set request_count = greatest(request_count - 1, 0)
    where user_id = p_user_id and usage_date = current_date;
$$;

revoke all on function public.consume_route_quota(uuid, integer)
  from public, anon, authenticated;
revoke all on function public.refund_route_quota(uuid)
  from public, anon, authenticated;
grant execute on function public.consume_route_quota(uuid, integer)
  to service_role;
grant execute on function public.refund_route_quota(uuid) to service_role;
