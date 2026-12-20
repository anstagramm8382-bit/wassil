-- WASL v17: المتابعة (follow/followers) + الحسابات المقترحة للمستخدمين الجدد.
-- لا تُشغَّل تلقائياً. راجعها ثم شغّلها يدوياً بعد موافقتك الصريحة.
-- لا تلمس أي جدول أو سياسة موجودة؛ تضيف جدولين ودوال جديدة فقط.

-- 1) المتابعة: (المتابِع -> المتابَع)
create table if not exists public.wasl_follows (
  follower_id  uuid not null references auth.users(id) on delete cascade,
  following_id uuid not null references auth.users(id) on delete cascade,
  created_at   timestamptz not null default now(),
  primary key (follower_id, following_id),
  check (follower_id <> following_id)
);
create index if not exists wasl_follows_following_idx on public.wasl_follows (following_id, created_at desc);
alter table public.wasl_follows enable row level security;
revoke all on table public.wasl_follows from anon, authenticated;
grant select on table public.wasl_follows to authenticated;
drop policy if exists wasl_follows_own_read on public.wasl_follows;
-- كل مستخدم يرى فقط صفوف المتابعة التي تخصه (قائمتك أنت). لا insert/update/delete مباشر: الكتابة عبر الدوال أدناه.
create policy wasl_follows_own_read on public.wasl_follows for select to authenticated
  using (follower_id = (select auth.uid()) or following_id = (select auth.uid()));

create or replace function public.wasl_follow(p_target uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := (select auth.uid());
begin
  if v is null then raise exception 'not authenticated'; end if;
  if p_target is null or p_target = v then raise exception 'invalid target'; end if;
  if not exists (select 1 from public.wasl_public_profiles where id = p_target) then raise exception 'user not found'; end if;
  if exists (select 1 from public.wasl_user_blocks
             where (user_id = v and blocked_user_id = p_target) or (user_id = p_target and blocked_user_id = v))
  then raise exception 'blocked'; end if;
  insert into public.wasl_follows (follower_id, following_id) values (v, p_target) on conflict do nothing;
end $$;

create or replace function public.wasl_unfollow(p_target uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := (select auth.uid());
begin
  if v is null then raise exception 'not authenticated'; end if;
  delete from public.wasl_follows where follower_id = v and following_id = p_target;
end $$;

create or replace function public.wasl_remove_follower(p_follower uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid := (select auth.uid());
begin
  if v is null then raise exception 'not authenticated'; end if;
  delete from public.wasl_follows where follower_id = p_follower and following_id = v;
end $$;

-- الأعداد عامة (مثل إنستغرام)، أما القوائم نفسها فتبقى خاصة بصاحبها.
create or replace function public.wasl_follow_stats(p_user uuid)
returns table (followers bigint, following bigint, i_follow boolean, follows_me boolean)
language sql stable security definer set search_path = '' as $$
  select
    (select count(*) from public.wasl_follows where following_id = p_user),
    (select count(*) from public.wasl_follows where follower_id  = p_user),
    exists (select 1 from public.wasl_follows where follower_id = (select auth.uid()) and following_id = p_user),
    exists (select 1 from public.wasl_follows where follower_id = p_user and following_id = (select auth.uid()))
  where (select auth.uid()) is not null;
$$;

-- 2) حسابات مقترحة (تحددها الإدارة)
create table if not exists public.wasl_suggested_accounts (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  position   integer not null default 100,
  created_at timestamptz not null default now()
);
alter table public.wasl_suggested_accounts enable row level security;
revoke all on table public.wasl_suggested_accounts from anon, authenticated;
grant select on table public.wasl_suggested_accounts to authenticated;
drop policy if exists wasl_suggested_read on public.wasl_suggested_accounts;
create policy wasl_suggested_read on public.wasl_suggested_accounts for select to authenticated using (true);

create or replace function public.wasl_admin_set_suggested(p_target uuid, p_on boolean, p_position integer default 100)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(public.wasl_staff_role(), '') not in ('super_admin', 'admin') then raise exception 'forbidden'; end if;
  if p_on then
    insert into public.wasl_suggested_accounts (user_id, position) values (p_target, coalesce(p_position, 100))
    on conflict (user_id) do update set position = excluded.position;
  else
    delete from public.wasl_suggested_accounts where user_id = p_target;
  end if;
end $$;

-- ترجع معرّفات الحسابات المقترحة التي لا تتابعها بعد وغير محظورة بينكما.
create or replace function public.wasl_get_suggested_accounts(p_limit integer default 10)
returns table (id uuid) language plpgsql stable security definer set search_path = '' as $$
declare v uuid := (select auth.uid());
begin
  if v is null then return; end if;
  return query
    select s.user_id from public.wasl_suggested_accounts s
    where s.user_id <> v
      and not exists (select 1 from public.wasl_follows f where f.follower_id = v and f.following_id = s.user_id)
      and not exists (select 1 from public.wasl_user_blocks b
                      where (b.user_id = v and b.blocked_user_id = s.user_id) or (b.user_id = s.user_id and b.blocked_user_id = v))
    order by s.position, random()
    limit greatest(1, least(coalesce(p_limit, 10), 30));
end $$;

-- صلاحيات التنفيذ: للمسجلين فقط
revoke all on function public.wasl_follow(uuid), public.wasl_unfollow(uuid), public.wasl_remove_follower(uuid),
  public.wasl_follow_stats(uuid), public.wasl_admin_set_suggested(uuid, boolean, integer),
  public.wasl_get_suggested_accounts(integer) from public, anon;
grant execute on function public.wasl_follow(uuid), public.wasl_unfollow(uuid), public.wasl_remove_follower(uuid),
  public.wasl_follow_stats(uuid), public.wasl_admin_set_suggested(uuid, boolean, integer),
  public.wasl_get_suggested_accounts(integer) to authenticated;

-- بعد التشغيل: اجعل حسابك الأساسي مقترحاً (بدّل YOUR_USERNAME)، أو استخدم زر «اقتراح الحساب» في لوحة الإدارة:
-- insert into public.wasl_suggested_accounts (user_id, position)
--   select id, 1 from public.wasl_public_profiles where username = 'YOUR_USERNAME'
--   on conflict (user_id) do update set position = 1;
