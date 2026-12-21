-- Restrict privileged XP RPCs and use Baghdad-local calendar days for XP caps.
create or replace function public.wasl_xp_award_event(p_user_id uuid,p_activity_key text,p_source_key text)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare v_rule public.wasl_xp_rules%rowtype;v_count integer;v_day_start timestamptz;
begin
 if p_user_id is null or p_source_key is null or length(p_source_key)=0 then return; end if;
 select * into v_rule from public.wasl_xp_rules where activity_key=p_activity_key;
 if not found or not v_rule.enabled or v_rule.points<=0 then return; end if;
 insert into public.wasl_xp_stats(user_id) values(p_user_id) on conflict(user_id) do nothing;
 perform 1 from public.wasl_xp_stats where user_id=p_user_id for update;
 if exists(select 1 from public.wasl_xp_ledger where user_id=p_user_id and activity_key=p_activity_key and source_key=p_source_key) then return; end if;
 v_day_start:=((now() at time zone 'Asia/Baghdad')::date::timestamp at time zone 'Asia/Baghdad');
 if v_rule.daily_limit>0 then
  select count(*)::integer into v_count from public.wasl_xp_ledger
  where user_id=p_user_id and activity_key=p_activity_key and created_at>=v_day_start;
  if v_count>=v_rule.daily_limit then return; end if;
 end if;
 insert into public.wasl_xp_ledger(user_id,activity_key,points,source_key)
 values(p_user_id,p_activity_key,v_rule.points,p_source_key)
 on conflict(user_id,activity_key,source_key) do nothing;
end; $$;

create or replace function public.wasl_xp_daily_checkin()
returns integer language plpgsql security definer set search_path=public,pg_temp as $$
declare v_user uuid:=auth.uid();v_total integer;
begin
 if v_user is null then raise exception 'authentication required'; end if;
 if not coalesce(public.wasl_is_sanctioned(v_user),false) then
  perform public.wasl_xp_award_event(v_user,'daily_login',to_char(now() at time zone 'Asia/Baghdad','YYYY-MM-DD'));
 end if;
 select total_xp into v_total from public.wasl_xp_stats where user_id=v_user;
 return coalesce(v_total,0);
end; $$;

revoke all on function public.wasl_xp_admin_set_rule(text,integer,integer,boolean) from public,anon;
revoke all on function public.wasl_xp_admin_set_threshold(integer) from public,anon;
revoke all on function public.wasl_xp_admin_adjust(uuid,integer,text) from public,anon;
grant execute on function public.wasl_xp_admin_set_rule(text,integer,integer,boolean) to authenticated;
grant execute on function public.wasl_xp_admin_set_threshold(integer) to authenticated;
grant execute on function public.wasl_xp_admin_adjust(uuid,integer,text) to authenticated;
