-- WASL password recovery requests.
-- The same schema is already applied to the connected Supabase project.
create table if not exists public.wasl_password_reset_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.wasl_profiles(id) on delete cascade,
  username text not null,
  code_hash text not null,
  status text not null default 'pending'
    check (status in ('pending','approved','used','rejected','expired')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '7 days'),
  reviewed_at timestamptz,
  reviewed_by uuid references public.wasl_profiles(id) on delete set null,
  admin_note text,
  used_at timestamptz
);

create index if not exists wasl_password_reset_requests_status_created_idx
  on public.wasl_password_reset_requests(status, created_at desc);
create index if not exists wasl_password_reset_requests_user_created_idx
  on public.wasl_password_reset_requests(user_id, created_at desc);

alter table public.wasl_password_reset_requests enable row level security;

drop policy if exists wasl_password_reset_admin_read
  on public.wasl_password_reset_requests;
create policy wasl_password_reset_admin_read
  on public.wasl_password_reset_requests
  for select to authenticated
  using (
    exists (
      select 1 from public.wasl_admin_roles r
      where r.user_id = (select auth.uid())
        and r.role in ('super_admin','admin')
    )
  );

grant select on public.wasl_password_reset_requests to authenticated;
revoke all on public.wasl_password_reset_requests from anon;
revoke insert, update, delete on public.wasl_password_reset_requests
  from authenticated, anon;

create or replace function public.wasl_admin_review_password_reset(
  p_id uuid,
  p_decision text,
  p_note text default null
) returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_role text;
  v_status text;
  v_expires timestamptz;
begin
  select role into v_role
  from public.wasl_admin_roles
  where user_id = auth.uid();

  if coalesce(v_role, '') not in ('super_admin','admin') then
    raise exception 'forbidden';
  end if;
  if p_decision not in ('approve','reject') then
    raise exception 'invalid_decision';
  end if;

  select status, expires_at into v_status, v_expires
  from public.wasl_password_reset_requests
  where id = p_id
  for update;

  if not found then raise exception 'request_not_found'; end if;
  if v_status <> 'pending' then raise exception 'request_not_pending'; end if;

  if v_expires <= now() then
    update public.wasl_password_reset_requests
      set status = 'expired'
      where id = p_id;
    raise exception 'request_expired';
  end if;

  update public.wasl_password_reset_requests
  set status = case when p_decision = 'approve' then 'approved' else 'rejected' end,
      expires_at = case when p_decision = 'approve' then now() + interval '24 hours' else expires_at end,
      reviewed_at = now(),
      reviewed_by = auth.uid(),
      admin_note = nullif(left(coalesce(p_note, ''), 1000), '')
  where id = p_id;
end;
$$;

revoke all on function public.wasl_admin_review_password_reset(uuid,text,text)
  from public, anon;
grant execute on function public.wasl_admin_review_password_reset(uuid,text,text)
  to authenticated;
