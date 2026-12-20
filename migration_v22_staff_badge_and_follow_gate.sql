-- WASL v22: شارة «مدير وَصْل» العامة + أساس شرط المتابعة قبل المراسلة على مستوى قاعدة البيانات.
-- لا تُشغَّل تلقائياً. راجعها ثم شغّلها يدوياً بعد موافقتك الصريحة.
-- لا تلمس أي جدول أو سياسة أو بيانات موجودة؛ تضيف دالتين جديدتين فقط (القسم 3 اقتراح تعديل يدوي).
-- تحقق من أسماء الجداول والأعمدة (wasl_admin_roles / wasl_follows / wasl_members / wasl_conversations) على قاعدتك قبل التشغيل.

begin;

-- 1) أي مستخدم مسجّل يستطيع معرفة أيٍّ من المعرّفات المعطاة يملك صلاحية إدارة فعلية.
--    تُرجع المعرّفات فقط (بدون نوع الدور)، وهي الأساس الذي تقرأه الواجهة لإظهار شارة «مدير وَصْل» للزوار.
create or replace function public.wasl_staff_ids(p_ids uuid[])
returns setof uuid
language sql stable security definer set search_path = '' as $$
  select r.user_id
  from public.wasl_admin_roles r
  where (select auth.uid()) is not null
    and r.user_id = any (p_ids[1:200]);
$$;
revoke all on function public.wasl_staff_ids(uuid[]) from public, anon;
grant execute on function public.wasl_staff_ids(uuid[]) to authenticated;

-- 2) هل يحق للمستخدم الحالي بدء/استخدام محادثة خاصة مع p_other؟
--    نعم إذا كان يتابعه، أو توجد أصلاً محادثة خاصة بينهما (حتى لا تتأثر المحادثات القائمة).
create or replace function public.wasl_can_start_direct(p_other uuid)
returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null
     and p_other is not null
     and (
       exists (select 1 from public.wasl_follows f
               where f.follower_id = (select auth.uid()) and f.following_id = p_other)
       or exists (select 1
                  from public.wasl_conversations c
                  join public.wasl_members a on a.conversation_id = c.id and a.user_id = (select auth.uid())
                  join public.wasl_members b on b.conversation_id = c.id and b.user_id = p_other
                  where not c.is_group)
     );
$$;
revoke all on function public.wasl_can_start_direct(uuid) from public, anon;
grant execute on function public.wasl_can_start_direct(uuid) to authenticated;

commit;

-- 3) التطبيق الفعلي للشرط (يدوي): دالة wasl_start_direct الحيّة غير موجودة في ملفات المشروع،
--    لذلك لا أستبدلها بدون رؤية نصّها الحالي. افتحها من Supabase (SQL Editor: select pg_get_functiondef('public.wasl_start_direct(uuid)'::regprocedure))
--    وأضف في أول جسمها السطرين التاليين فقط، ثم أعد إنشاءها بنفس بقية النص:
--
--    if not public.wasl_can_start_direct(other) then
--      raise exception 'follow_required';
--    end if;
--
-- الواجهة تفهم رسالة follow_required وتعرض تنبيه «يجب متابعة الحساب أولاً».
