-- WASL v21: قوائم المتابِعين/المتابَعين لأي حساب (مثل إنستغرام).
-- لا تُشغَّل تلقائياً. راجعها ثم شغّلها يدوياً بعد موافقتك الصريحة.
-- تغيّر الخصوصية: في v17 كانت القوائم خاصة بصاحبها (الأعداد فقط عامة). هذه الدالة تجعل القوائم مرئية لكل مستخدم مسجّل.
-- لا تلمس أي جدول أو سياسة موجودة؛ تضيف دالة واحدة فقط. تتطلب v17.

create or replace function public.wasl_follow_list(p_user uuid, p_kind text, p_limit integer default 200, p_offset integer default 0)
returns table (id uuid, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
declare v uuid := (select auth.uid());
begin
  if v is null then return; end if;
  if p_user is null or p_kind not in ('followers', 'following') then raise exception 'invalid arguments'; end if;
  -- لا قائمة بين شخصين بينهما حظر
  if exists (select 1 from public.wasl_user_blocks b
             where (b.user_id = v and b.blocked_user_id = p_user) or (b.user_id = p_user and b.blocked_user_id = v)) then return; end if;
  if p_kind = 'followers' then
    return query
      select f.follower_id, f.created_at from public.wasl_follows f
      where f.following_id = p_user
        and not exists (select 1 from public.wasl_user_blocks b
                        where (b.user_id = v and b.blocked_user_id = f.follower_id) or (b.user_id = f.follower_id and b.blocked_user_id = v))
      order by f.created_at desc
      limit greatest(1, least(coalesce(p_limit, 200), 500)) offset greatest(0, coalesce(p_offset, 0));
  else
    return query
      select f.following_id, f.created_at from public.wasl_follows f
      where f.follower_id = p_user
        and not exists (select 1 from public.wasl_user_blocks b
                        where (b.user_id = v and b.blocked_user_id = f.following_id) or (b.user_id = f.following_id and b.blocked_user_id = v))
      order by f.created_at desc
      limit greatest(1, least(coalesce(p_limit, 200), 500)) offset greatest(0, coalesce(p_offset, 0));
  end if;
end $$;

revoke all on function public.wasl_follow_list(uuid, text, integer, integer) from public, anon;
grant execute on function public.wasl_follow_list(uuid, text, integer, integer) to authenticated;
