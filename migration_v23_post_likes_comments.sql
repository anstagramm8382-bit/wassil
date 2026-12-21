-- WASL v23: إعجابات وتعليقات المنشورات (إضافة جدولين فقط — لا يغيّر أي جدول أو سياسة موجودة).
-- شغّله يدوياً من Supabase SQL Editor. يتطلب وجود wasl_posts (migration_v20). قبل تشغيله تُخفي الواجهة أزرار الإعجاب والتعليق تلقائياً.
-- من يرى المنشور (صاحبه + من يتابعه) هو وحده من يعجب ويعلّق ويرى الإعجابات والتعليقات، لأن الشرط يمر عبر سياسة wasl_posts نفسها.

begin;

create table if not exists public.wasl_post_likes (
  post_id uuid not null references public.wasl_posts(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);
create index if not exists wasl_post_likes_post_idx on public.wasl_post_likes (post_id);
alter table public.wasl_post_likes enable row level security;

drop policy if exists wasl_post_likes_select on public.wasl_post_likes;
create policy wasl_post_likes_select on public.wasl_post_likes for select to authenticated
using (exists (select 1 from public.wasl_posts p where p.id = post_id));

drop policy if exists wasl_post_likes_insert on public.wasl_post_likes;
create policy wasl_post_likes_insert on public.wasl_post_likes for insert to authenticated
with check (user_id = auth.uid() and exists (select 1 from public.wasl_posts p where p.id = post_id));

drop policy if exists wasl_post_likes_delete on public.wasl_post_likes;
create policy wasl_post_likes_delete on public.wasl_post_likes for delete to authenticated
using (user_id = auth.uid());

create table if not exists public.wasl_post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.wasl_posts(id) on delete cascade,
  author_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists wasl_post_comments_post_idx on public.wasl_post_comments (post_id, created_at);
alter table public.wasl_post_comments enable row level security;

drop policy if exists wasl_post_comments_select on public.wasl_post_comments;
create policy wasl_post_comments_select on public.wasl_post_comments for select to authenticated
using (exists (select 1 from public.wasl_posts p where p.id = post_id));

drop policy if exists wasl_post_comments_insert on public.wasl_post_comments;
create policy wasl_post_comments_insert on public.wasl_post_comments for insert to authenticated
with check (author_id = auth.uid() and exists (select 1 from public.wasl_posts p where p.id = post_id));

-- يحذف التعليق كاتبه أو صاحب المنشور
drop policy if exists wasl_post_comments_delete on public.wasl_post_comments;
create policy wasl_post_comments_delete on public.wasl_post_comments for delete to authenticated
using (author_id = auth.uid() or exists (select 1 from public.wasl_posts p where p.id = post_id and p.author_id = auth.uid()));

-- أعداد الإعجابات والتعليقات وحالة إعجابي (SECURITY INVOKER: تحترم RLS)
create or replace function public.wasl_post_counts(p_ids uuid[])
returns table (post_id uuid, likes bigint, comments bigint, liked boolean)
language sql stable security invoker set search_path = public
as $$
  select p.id,
    (select count(*) from public.wasl_post_likes l where l.post_id = p.id),
    (select count(*) from public.wasl_post_comments c where c.post_id = p.id),
    exists (select 1 from public.wasl_post_likes l where l.post_id = p.id and l.user_id = auth.uid())
  from public.wasl_posts p where p.id = any(p_ids);
$$;
revoke all on function public.wasl_post_counts(uuid[]) from public, anon;
grant execute on function public.wasl_post_counts(uuid[]) to authenticated;

grant select, insert, delete on public.wasl_post_likes to authenticated;
grant select, insert, delete on public.wasl_post_comments to authenticated;

commit;
