-- WASL v20: المنشورات في الملف الشخصي (اختياري — لا يُشغَّل تلقائياً).
-- شغّله يدوياً من Supabase SQL Editor عند الموافقة. قبل ذلك يعرض التطبيق "المنشورات غير مفعّلة بعد".
-- يرى المنشور: صاحبه + من يتابعه (ما لم يكن هناك حظر). الصور تُرفع إلى bucket الأغلفة الحالي wasl-covers تحت مجلد المستخدم.

create table if not exists public.wasl_posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  body text not null default '' check (char_length(body) <= 1500),
  media_path text check (media_path is null or char_length(media_path) <= 300),
  created_at timestamptz not null default now(),
  check (char_length(btrim(body)) > 0 or media_path is not null)
);
create index if not exists wasl_posts_author_created_idx on public.wasl_posts (author_id, created_at desc);

alter table public.wasl_posts enable row level security;

drop policy if exists wasl_posts_select on public.wasl_posts;
create policy wasl_posts_select on public.wasl_posts for select to authenticated
using (
  author_id = auth.uid()
  or exists (select 1 from public.wasl_follows f where f.follower_id = auth.uid() and f.following_id = wasl_posts.author_id)
);

drop policy if exists wasl_posts_insert on public.wasl_posts;
create policy wasl_posts_insert on public.wasl_posts for insert to authenticated
with check (author_id = auth.uid() and (media_path is null or media_path like auth.uid()::text || '/%'));

drop policy if exists wasl_posts_delete on public.wasl_posts;
create policy wasl_posts_delete on public.wasl_posts for delete to authenticated
using (author_id = auth.uid());
