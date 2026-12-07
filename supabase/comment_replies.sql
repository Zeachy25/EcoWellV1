-- Replies to comments (Facebook-style, one level deep).
-- Run once in the Supabase SQL editor.

alter table public.post_comments
  add column if not exists parent_id uuid
  references public.post_comments(id) on delete cascade;

create index if not exists post_comments_parent_idx
  on public.post_comments(parent_id);

-- Tells the app which comments of a post are replies.
create or replace function public.get_comment_parents(p_post_id uuid)
returns table (id uuid, parent_id uuid)
language sql
stable
security definer
set search_path = public
as $$
  select c.id, c.parent_id
  from public.post_comments c
  where c.post_id = p_post_id
    and c.parent_id is not null;
$$;

grant execute on function public.get_comment_parents(uuid) to authenticated;
