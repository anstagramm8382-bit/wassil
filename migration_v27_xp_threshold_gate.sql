-- Allow authenticated users to read only the threshold through a safe RPC.
create or replace function public.wasl_xp_get_threshold()
returns integer language sql stable security definer set search_path=public,pg_temp
as $$ select coalesce((select verification_threshold from public.wasl_xp_config where id=true),150); $$;
revoke all on function public.wasl_xp_get_threshold() from public,anon;
grant execute on function public.wasl_xp_get_threshold() to authenticated;

-- Re-evaluate balances when the administrator lowers the threshold.
drop trigger if exists wasl_xp_auto_verification_trigger on public.wasl_xp_stats;
create trigger wasl_xp_auto_verification_trigger after update of total_xp on public.wasl_xp_stats
for each row execute function public.wasl_xp_auto_verification();

-- Users cannot create a verification request before reaching the current XP threshold.
drop policy if exists wasl_verification_requests_insert on public.wasl_verification_requests;
create policy wasl_verification_requests_insert on public.wasl_verification_requests
for insert to authenticated with check (
 user_id=auth.uid() and status='pending' and reviewed_by is null and reviewed_at is null
 and exists(select 1 from public.wasl_xp_stats s join public.wasl_xp_config c on c.id=true
            where s.user_id=auth.uid() and s.total_xp>=c.verification_threshold)
);
