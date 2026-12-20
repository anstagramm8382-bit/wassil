-- WASL v18: استعادة كلمة المرور بموافقة الإدارة.
-- لا تُشغَّل تلقائياً. راجعها ثم شغّلها يدوياً بعد موافقتك الصريحة، ثم انشر الدالة supabase/functions/wasl-admin-accounts.
-- لا تلمس أي جدول أو سياسة موجودة؛ تضيف جدولاً ودالتين جديدتين فقط.

create table if not exists public.wasl_password_reset_requests (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  username    text not null,
  code_hash   text not null,                 -- بصمة رمز الطلب فقط؛ الرمز نفسه لا يُخزَّن
  ip_hash     text,
  status      text not null default 'pending' check (status in ('pending','approved','rejected','used','expired')),
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null default (now() + interval '3 days'),  -- بعد الموافقة تصير 24 ساعة
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  admin_note  text,
  used_at     timestamptz
);
create index if not exists wasl_pwreset_user_idx on public.wasl_password_reset_requests (user_id, created_at desc);
create index if not exists wasl_pwreset_username_idx on public.wasl_password_reset_requests (username, created_at desc);
create index if not exists wasl_pwreset_ip_idx on public.wasl_password_reset_requests (ip_hash, created_at desc);

alter table public.wasl_password_reset_requests enable row level security;
revoke all on table public.wasl_password_reset_requests from anon, authenticated;
-- الإدارة تقرأ الأعمدة الآمنة فقط (بدون code_hash ولا ip_hash). لا كتابة مباشرة من العميل أبداً.
grant select (id, user_id, username, status, created_at, expires_at, reviewed_by, reviewed_at, admin_note, used_at)
  on table public.wasl_password_reset_requests to authenticated;
drop policy if exists wasl_pwreset_staff_read on public.wasl_password_reset_requests;
create policy wasl_pwreset_staff_read on public.wasl_password_reset_requests for select to authenticated
  using (public.wasl_is_staff());

-- قرار الإدارة: موافقة (تفتح نافذة 24 ساعة) أو رفض. حسابات الإدارة محمية.
create or replace function public.wasl_admin_review_password_reset(p_id uuid, p_decision text, p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.wasl_password_reset_requests%rowtype;
begin
  if coalesce(public.wasl_staff_role(), '') not in ('super_admin', 'admin') then raise exception 'forbidden'; end if;
  if p_decision not in ('approve', 'reject') then raise exception 'bad decision'; end if;
  select * into r from public.wasl_password_reset_requests where id = p_id for update;
  if not found then raise exception 'request not found'; end if;
  if r.status <> 'pending' or r.expires_at <= now() then raise exception 'request is not pending'; end if;
  if exists (select 1 from public.wasl_admin_roles where user_id = r.user_id) then raise exception 'staff accounts are protected'; end if;
  update public.wasl_password_reset_requests set
    status      = case when p_decision = 'approve' then 'approved' else 'rejected' end,
    reviewed_by = (select auth.uid()),
    reviewed_at = now(),
    admin_note  = nullif(left(coalesce(p_note, ''), 300), ''),
    expires_at  = case when p_decision = 'approve' then now() + interval '24 hours' else expires_at end
  where id = p_id;
  insert into public.wasl_audit_log (actor, action, target)
  values ((select auth.uid()), 'password_reset_' || p_decision,
          jsonb_build_object('request', p_id, 'user', r.user_id, 'username', r.username));
end $$;

-- تُستدعى من الدالة الطرفية فقط (service_role) بعد تغيير كلمة المرور لإنهاء الجلسات القديمة.
create or replace function public.wasl_revoke_user_sessions(p_user uuid) returns void
language sql security definer set search_path = '' as $$
  delete from auth.sessions where user_id = p_user;
$$;

revoke all on function public.wasl_admin_review_password_reset(uuid, text, text) from public, anon;
grant execute on function public.wasl_admin_review_password_reset(uuid, text, text) to authenticated;
revoke all on function public.wasl_revoke_user_sessions(uuid) from public, anon, authenticated;
grant execute on function public.wasl_revoke_user_sessions(uuid) to service_role;
