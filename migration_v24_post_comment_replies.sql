-- WASL migration v24: one-level replies to post comments
alter table public.wasl_post_comments
  add column if not exists parent_comment_id uuid
  references public.wasl_post_comments(id) on delete cascade;

create index if not exists wasl_post_comments_parent_idx
  on public.wasl_post_comments(parent_comment_id, created_at);

create or replace function public.wasl_validate_post_comment_parent()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  parent_post uuid;
  parent_parent uuid;
begin
  if new.parent_comment_id is null then return new; end if;
  select post_id, parent_comment_id into parent_post, parent_parent
    from public.wasl_post_comments where id = new.parent_comment_id;
  if parent_post is null or parent_post <> new.post_id then
    raise exception 'comment_parent_must_belong_to_same_post';
  end if;
  if parent_parent is not null then
    raise exception 'comment_replies_can_only_be_one_level';
  end if;
  return new;
end;
$$;

drop trigger if exists wasl_post_comments_validate_parent on public.wasl_post_comments;
create trigger wasl_post_comments_validate_parent
before insert or update of parent_comment_id, post_id
on public.wasl_post_comments
for each row execute function public.wasl_validate_post_comment_parent();
