-- WASL XP points and automated verification eligibility. Additive-only schema.
create table if not exists public.wasl_xp_config (
 id boolean primary key default true check(id=true),
 verification_threshold integer not null default 150 check(verification_threshold between 1 and 100000),
 updated_at timestamptz not null default now(),
 updated_by uuid references public.wasl_profiles(id)
);
insert into public.wasl_xp_config(id,verification_threshold) values(true,150) on conflict(id) do nothing;

create table if not exists public.wasl_xp_rules (
 activity_key text primary key,label text not null,
 points integer not null default 0 check(points between 0 and 1000),
 daily_limit integer not null default 0 check(daily_limit between 0 and 10000),
 enabled boolean not null default true,updated_at timestamptz not null default now(),
 updated_by uuid references public.wasl_profiles(id)
);
insert into public.wasl_xp_rules(activity_key,label,points,daily_limit,enabled) values
('daily_login','أول نشاط يومي',2,1,true),('message','رسالة مقبولة',1,10,true),
('post','نشر منشور',3,2,true),('comment','كتابة تعليق',1,5,true),
('story','نشر قصة',2,1,true),('post_like','التفاعل مع منشور',1,3,true),
('story_reaction','التفاعل مع قصة',1,3,true)
on conflict(activity_key) do nothing;

create table if not exists public.wasl_xp_stats (
 user_id uuid primary key references public.wasl_profiles(id) on delete cascade,
 total_xp integer not null default 0 check(total_xp>=0),updated_at timestamptz not null default now(),
 verification_request_sent_at timestamptz
);
create table if not exists public.wasl_xp_ledger (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.wasl_profiles(id) on delete cascade,
 activity_key text not null,points integer not null,source_key text not null,
 details jsonb not null default '{}'::jsonb,created_at timestamptz not null default now(),
 unique(user_id,activity_key,source_key)
);
create index if not exists wasl_xp_ledger_user_created_idx on public.wasl_xp_ledger(user_id,created_at desc);
create index if not exists wasl_xp_ledger_daily_cap_idx on public.wasl_xp_ledger(user_id,activity_key,created_at desc);

alter table public.wasl_xp_config enable row level security;
alter table public.wasl_xp_rules enable row level security;
alter table public.wasl_xp_stats enable row level security;
alter table public.wasl_xp_ledger enable row level security;
drop policy if exists wasl_xp_config_staff_read on public.wasl_xp_config;
create policy wasl_xp_config_staff_read on public.wasl_xp_config for select to authenticated using(public.wasl_is_staff());
drop policy if exists wasl_xp_rules_staff_read on public.wasl_xp_rules;
create policy wasl_xp_rules_staff_read on public.wasl_xp_rules for select to authenticated using(public.wasl_is_staff());
drop policy if exists wasl_xp_stats_authenticated_read on public.wasl_xp_stats;
create policy wasl_xp_stats_authenticated_read on public.wasl_xp_stats for select to authenticated using(auth.uid() is not null);
drop policy if exists wasl_xp_ledger_owner_or_staff_read on public.wasl_xp_ledger;
create policy wasl_xp_ledger_owner_or_staff_read on public.wasl_xp_ledger for select to authenticated using(user_id=auth.uid() or public.wasl_is_staff());
grant select on public.wasl_xp_config,public.wasl_xp_rules,public.wasl_xp_stats,public.wasl_xp_ledger to authenticated;
revoke insert,update,delete on public.wasl_xp_config,public.wasl_xp_rules,public.wasl_xp_stats,public.wasl_xp_ledger from anon,authenticated;

create or replace function public.wasl_xp_ensure_stats() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin insert into public.wasl_xp_stats(user_id) values(new.id) on conflict(user_id) do nothing; return new; end; $$;
insert into public.wasl_xp_stats(user_id) select id from public.wasl_profiles on conflict(user_id) do nothing;
drop trigger if exists wasl_xp_profile_stats on public.wasl_profiles;
create trigger wasl_xp_profile_stats after insert on public.wasl_profiles for each row execute function public.wasl_xp_ensure_stats();

create or replace function public.wasl_xp_auto_verification() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare v_threshold integer;v_verified boolean;
begin
 select verification_threshold into v_threshold from public.wasl_xp_config where id=true;
 if v_threshold is null or new.total_xp<v_threshold or new.verification_request_sent_at is not null then return new; end if;
 select coalesce(is_verified,false) into v_verified from public.wasl_profiles where id=new.user_id;
 if coalesce(v_verified,false) then return new; end if;
 if exists(select 1 from public.wasl_verification_requests where user_id=new.user_id and status in('pending','approved')) then
  update public.wasl_xp_stats set verification_request_sent_at=now() where user_id=new.user_id and verification_request_sent_at is null;return new;
 end if;
 insert into public.wasl_verification_requests(user_id,reason,evidence_path)
 values(new.user_id,'تأهل تلقائياً بنظام XP بعد بلوغ '||v_threshold||' نقطة.',null);
 update public.wasl_xp_stats set verification_request_sent_at=now() where user_id=new.user_id and verification_request_sent_at is null;
 return new;
end; $$;
drop trigger if exists wasl_xp_auto_verification_trigger on public.wasl_xp_stats;
create trigger wasl_xp_auto_verification_trigger after update of total_xp on public.wasl_xp_stats
for each row when(new.total_xp>old.total_xp) execute function public.wasl_xp_auto_verification();

create or replace function public.wasl_xp_apply_ledger() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 insert into public.wasl_xp_stats(user_id) values(new.user_id) on conflict(user_id) do nothing;
 update public.wasl_xp_stats set total_xp=greatest(0,total_xp+new.points),updated_at=now() where user_id=new.user_id;
 return new;
end; $$;
drop trigger if exists wasl_xp_ledger_apply_trigger on public.wasl_xp_ledger;
create trigger wasl_xp_ledger_apply_trigger after insert on public.wasl_xp_ledger for each row execute function public.wasl_xp_apply_ledger();

create or replace function public.wasl_xp_award_event(p_user_id uuid,p_activity_key text,p_source_key text)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare v_rule public.wasl_xp_rules%rowtype;v_count integer;
begin
 if p_user_id is null or p_source_key is null or length(p_source_key)=0 then return; end if;
 select * into v_rule from public.wasl_xp_rules where activity_key=p_activity_key;
 if not found or not v_rule.enabled or v_rule.points<=0 then return; end if;
 insert into public.wasl_xp_stats(user_id) values(p_user_id) on conflict(user_id) do nothing;
 perform 1 from public.wasl_xp_stats where user_id=p_user_id for update;
 if exists(select 1 from public.wasl_xp_ledger where user_id=p_user_id and activity_key=p_activity_key and source_key=p_source_key) then return; end if;
 if v_rule.daily_limit>0 then
  select count(*)::integer into v_count from public.wasl_xp_ledger
  where user_id=p_user_id and activity_key=p_activity_key and created_at>=date_trunc('day',now());
  if v_count>=v_rule.daily_limit then return; end if;
 end if;
 insert into public.wasl_xp_ledger(user_id,activity_key,points,source_key)
 values(p_user_id,p_activity_key,v_rule.points,p_source_key) on conflict(user_id,activity_key,source_key) do nothing;
end; $$;

create or replace function public.wasl_xp_daily_checkin() returns integer language plpgsql security definer set search_path=public,pg_temp as $$
declare v_user uuid:=auth.uid();v_total integer;
begin
 if v_user is null then raise exception 'authentication required'; end if;
 if not coalesce(public.wasl_is_sanctioned(v_user),false) then
  perform public.wasl_xp_award_event(v_user,'daily_login',to_char(now() at time zone 'UTC','YYYY-MM-DD'));
 end if;
 select total_xp into v_total from public.wasl_xp_stats where user_id=v_user;return coalesce(v_total,0);
end; $$;
revoke all on function public.wasl_xp_daily_checkin() from public,anon;
grant execute on function public.wasl_xp_daily_checkin() to authenticated;
revoke all on function public.wasl_xp_award_event(uuid,text,text) from public,anon,authenticated;

create or replace function public.wasl_xp_admin_set_rule(p_activity_key text,p_points integer,p_daily_limit integer,p_enabled boolean)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is null or coalesce(public.wasl_staff_role(),'') not in('super_admin','admin') then raise exception 'forbidden'; end if;
 if p_points is null or p_points<0 or p_points>1000 or p_daily_limit is null or p_daily_limit<0 or p_daily_limit>10000 then raise exception 'invalid rule values'; end if;
 update public.wasl_xp_rules set points=p_points,daily_limit=p_daily_limit,enabled=coalesce(p_enabled,false),updated_at=now(),updated_by=auth.uid() where activity_key=p_activity_key;
 if not found then raise exception 'unknown activity'; end if;
end; $$;
create or replace function public.wasl_xp_admin_set_threshold(p_threshold integer)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is null or coalesce(public.wasl_staff_role(),'') not in('super_admin','admin') then raise exception 'forbidden'; end if;
 if p_threshold is null or p_threshold<1 or p_threshold>100000 then raise exception 'invalid threshold'; end if;
 update public.wasl_xp_config set verification_threshold=p_threshold,updated_at=now(),updated_by=auth.uid() where id=true;
 update public.wasl_xp_stats set total_xp=total_xp where total_xp>=p_threshold;
end; $$;
create or replace function public.wasl_xp_admin_adjust(p_target uuid,p_points integer,p_reason text)
returns integer language plpgsql security definer set search_path=public,pg_temp as $$
declare v_current integer;v_delta integer;
begin
 if auth.uid() is null or coalesce(public.wasl_staff_role(),'') not in('super_admin','admin') then raise exception 'forbidden'; end if;
 if p_target is null or p_points is null or p_points=0 or abs(p_points)>100000 or length(trim(coalesce(p_reason,'')))<3 or length(p_reason)>500 then raise exception 'invalid adjustment'; end if;
 insert into public.wasl_xp_stats(user_id) values(p_target) on conflict(user_id) do nothing;
 select total_xp into v_current from public.wasl_xp_stats where user_id=p_target for update;
 v_delta:=p_points;if v_delta<0 then v_delta:=-least(v_current,abs(v_delta));end if;if v_delta=0 then return v_current;end if;
 insert into public.wasl_xp_ledger(user_id,activity_key,points,source_key,details)
 values(p_target,'admin_adjustment',v_delta,gen_random_uuid()::text,jsonb_build_object('reason',trim(p_reason),'actor_id',auth.uid()));
 insert into public.wasl_audit_log(actor,action,target)
 values(auth.uid(),case when v_delta>0 then 'xp_grant' else 'xp_deduct' end,jsonb_build_object('user_id',p_target,'points',v_delta,'reason',trim(p_reason)));
 select total_xp into v_current from public.wasl_xp_stats where user_id=p_target;return v_current;
end; $$;
grant execute on function public.wasl_xp_admin_set_rule(text,integer,integer,boolean) to authenticated;
grant execute on function public.wasl_xp_admin_set_threshold(integer) to authenticated;
grant execute on function public.wasl_xp_admin_adjust(uuid,integer,text) to authenticated;

create or replace function public.wasl_xp_on_message() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin if new.moderation_status='approved' and (length(trim(coalesce(new.body,'')))>0 or new.media_path is not null) then perform public.wasl_xp_award_event(new.sender_id,'message',new.id::text);end if;return new;end; $$;
create or replace function public.wasl_xp_on_post() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin if length(trim(coalesce(new.body,'')))>0 or new.media_path is not null then perform public.wasl_xp_award_event(new.author_id,'post',new.id::text);end if;return new;end; $$;
create or replace function public.wasl_xp_on_comment() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin if length(trim(coalesce(new.body,'')))>0 then perform public.wasl_xp_award_event(new.author_id,'comment',new.id::text);end if;return new;end; $$;
create or replace function public.wasl_xp_on_post_like() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare v_author uuid;begin select author_id into v_author from public.wasl_posts where id=new.post_id;
if v_author is not null and v_author<>new.user_id then perform public.wasl_xp_award_event(new.user_id,'post_like',new.post_id::text||':'||new.user_id::text);end if;return new;end; $$;
create or replace function public.wasl_xp_on_story() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin if new.moderation_status='approved' then perform public.wasl_xp_award_event(new.user_id,'story',new.id::text);end if;return new;end; $$;
create or replace function public.wasl_xp_on_story_reaction() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare v_owner uuid;begin select user_id into v_owner from public.wasl_stories where id=new.story_id;
if v_owner is not null and v_owner<>new.user_id then perform public.wasl_xp_award_event(new.user_id,'story_reaction',new.story_id::text||':'||new.user_id::text);end if;return new;end; $$;
drop trigger if exists wasl_xp_message_award on public.wasl_messages;
create trigger wasl_xp_message_award after insert or update of moderation_status on public.wasl_messages for each row execute function public.wasl_xp_on_message();
drop trigger if exists wasl_xp_post_award on public.wasl_posts;
create trigger wasl_xp_post_award after insert on public.wasl_posts for each row execute function public.wasl_xp_on_post();
drop trigger if exists wasl_xp_comment_award on public.wasl_post_comments;
create trigger wasl_xp_comment_award after insert on public.wasl_post_comments for each row execute function public.wasl_xp_on_comment();
drop trigger if exists wasl_xp_post_like_award on public.wasl_post_likes;
create trigger wasl_xp_post_like_award after insert on public.wasl_post_likes for each row execute function public.wasl_xp_on_post_like();
drop trigger if exists wasl_xp_story_award on public.wasl_stories;
create trigger wasl_xp_story_award after insert or update of moderation_status on public.wasl_stories for each row execute function public.wasl_xp_on_story();
drop trigger if exists wasl_xp_story_reaction_award on public.wasl_story_reactions;
create trigger wasl_xp_story_reaction_award after insert on public.wasl_story_reactions for each row execute function public.wasl_xp_on_story_reaction();
