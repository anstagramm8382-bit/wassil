-- WASL V6: moderation queue, admin-controlled verification, timed review.
-- Additive WASL-only migration. It does not alter any b9_* object.
begin;
alter table public.wasl_profiles
  add column if not exists is_verified boolean not null default false,
  add column if not exists verified_at timestamptz,
  add column if not exists verified_by uuid references public.wasl_profiles(id) on delete set null;
alter table public.wasl_public_profiles add column if not exists is_verified boolean not null default false;
alter table public.wasl_messages add column if not exists moderation_status text not null default 'approved';
alter table public.wasl_stories add column if not exists moderation_status text not null default 'approved';
alter table public.wasl_profiles drop constraint if exists wasl_profiles_username_check;
alter table public.wasl_profiles add constraint wasl_profiles_username_check check (username ~ '^[a-z0-9]{4,20}$');
create table if not exists public.wasl_moderation_terms (
  id uuid primary key default gen_random_uuid(), term text not null unique,
  category text not null check (category in ('profanity','harassment','political','religious','other')),
  active boolean not null default true, created_by uuid references public.wasl_profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint wasl_moderation_terms_term_length check (char_length(trim(term)) between 2 and 80)
);
create table if not exists public.wasl_moderation_queue (
  id uuid primary key default gen_random_uuid(), content_type text not null check (content_type in ('message','story')),
  content_id uuid not null, sender_id uuid references public.wasl_profiles(id) on delete set null,
  conversation_id uuid references public.wasl_conversations(id) on delete set null, reason text not null,
  matched_terms text[] not null default '{}', status text not null default 'pending' check (status in ('pending','approved','removed')),
  created_at timestamptz not null default now(), reviewed_at timestamptz,
  reviewed_by uuid references public.wasl_profiles(id) on delete set null, admin_note text,
  unique(content_type,content_id)
);
create index if not exists wasl_moderation_queue_pending_idx on public.wasl_moderation_queue(status,created_at desc);
create index if not exists wasl_moderation_queue_sender_idx on public.wasl_moderation_queue(sender_id,created_at desc);
alter table public.wasl_moderation_terms enable row level security;
alter table public.wasl_moderation_queue enable row level security;
revoke all on public.wasl_moderation_terms,public.wasl_moderation_queue from anon,public;
grant select on public.wasl_moderation_terms,public.wasl_moderation_queue to authenticated;
drop policy if exists wasl_moderation_terms_staff_read on public.wasl_moderation_terms;
create policy wasl_moderation_terms_staff_read on public.wasl_moderation_terms for select to authenticated using (public.wasl_is_staff());
drop policy if exists wasl_moderation_queue_staff_read on public.wasl_moderation_queue;
create policy wasl_moderation_queue_staff_read on public.wasl_moderation_queue for select to authenticated using (public.wasl_is_staff());
create or replace function public.wasl_sync_public_profile()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  insert into public.wasl_public_profiles(id,username,display_name,bio,avatar_url,cover_url,created_at,is_verified)
  values(new.id,new.username,new.display_name,new.bio,new.avatar_url,new.cover_url,new.created_at,new.is_verified)
  on conflict(id) do update set username=excluded.username,display_name=excluded.display_name,bio=excluded.bio,
    avatar_url=excluded.avatar_url,cover_url=excluded.cover_url,created_at=excluded.created_at,is_verified=excluded.is_verified;
  return new;
end; $$;
drop trigger if exists wasl_sync_public_profile_trigger on public.wasl_profiles;
create trigger wasl_sync_public_profile_trigger after insert or update of username,display_name,bio,avatar_url,cover_url,is_verified
on public.wasl_profiles for each row execute function public.wasl_sync_public_profile();
create or replace function public.wasl_protect_profile_verified_fields()
returns trigger language plpgsql set search_path=public as $$
begin
  if (new.is_verified is distinct from old.is_verified or new.verified_at is distinct from old.verified_at
      or new.verified_by is distinct from old.verified_by)
     and coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin') then
    raise exception 'verification is admin-managed';
  end if;
  return new;
end; $$;
drop trigger if exists wasl_protect_profile_verified_fields_trigger on public.wasl_profiles;
create trigger wasl_protect_profile_verified_fields_trigger before update on public.wasl_profiles
for each row execute function public.wasl_protect_profile_verified_fields();
create or replace function public.wasl_scan_message_for_moderation()
returns trigger language plpgsql security definer set search_path=public as $$
declare v_terms text[]; v_reason text;
begin
  if tg_op='UPDATE' and new.moderation_status is distinct from old.moderation_status
     and coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin','moderator') then
    raise exception 'moderation status is staff-managed';
  end if;
  if tg_op='INSERT' or new.body is distinct from old.body or new.kind is distinct from old.kind then
    select coalesce(array_agg(t.term),'{}') into v_terms from public.wasl_moderation_terms t
    where t.active and position(lower(t.term) in lower(coalesce(new.body,'')))>0;
    v_reason:=concat_ws(',',case when cardinality(v_terms)>0 then 'blocked_term' end,
      case when new.kind in ('image','video') then 'media_review' end);
    if v_reason<>'' then
      new.moderation_status:='pending';
      insert into public.wasl_moderation_queue(content_type,content_id,sender_id,conversation_id,reason,matched_terms)
      values('message',new.id,new.sender_id,new.conversation_id,v_reason,v_terms)
      on conflict(content_type,content_id) do update set reason=excluded.reason,matched_terms=excluded.matched_terms,
        status='pending',reviewed_at=null,reviewed_by=null,admin_note=null;
    end if;
  end if;
  return new;
end; $$;
drop trigger if exists wasl_scan_message_for_moderation_trigger on public.wasl_messages;
create trigger wasl_scan_message_for_moderation_trigger before insert or update of body,kind,moderation_status
on public.wasl_messages for each row execute function public.wasl_scan_message_for_moderation();
create or replace function public.wasl_scan_story_for_moderation()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if tg_op='UPDATE' and new.moderation_status is distinct from old.moderation_status
     and coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin','moderator') then raise exception 'moderation status is staff-managed'; end if;
  if tg_op='INSERT' then
    new.moderation_status:='pending';
    insert into public.wasl_moderation_queue(content_type,content_id,sender_id,reason)
    values('story',new.id,new.user_id,'media_review')
    on conflict(content_type,content_id) do update set status='pending',reviewed_at=null,reviewed_by=null,admin_note=null;
  end if;
  return new;
end; $$;
drop trigger if exists wasl_scan_story_for_moderation_trigger on public.wasl_stories;
create trigger wasl_scan_story_for_moderation_trigger before insert or update of moderation_status
on public.wasl_stories for each row execute function public.wasl_scan_story_for_moderation();
create or replace function public.wasl_admin_review_content(p_queue_id uuid,p_decision text,p_note text default null)
returns void language plpgsql security definer set search_path=public as $$
declare q public.wasl_moderation_queue;
begin
  if auth.uid() is null or coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin','moderator') then raise exception 'forbidden'; end if;
  if p_decision not in ('approved','removed') then raise exception 'invalid decision'; end if;
  select * into q from public.wasl_moderation_queue where id=p_queue_id for update;
  if q.id is null or q.status<>'pending' then raise exception 'item unavailable'; end if;
  if q.content_type='message' then update public.wasl_messages set moderation_status=p_decision where id=q.content_id;
  elsif q.content_type='story' then update public.wasl_stories set moderation_status=p_decision where id=q.content_id; end if;
  update public.wasl_moderation_queue set status=p_decision,reviewed_at=now(),reviewed_by=auth.uid(),
    admin_note=left(coalesce(p_note,''),1000) where id=p_queue_id;
  insert into public.wasl_audit_log(actor,action,target) values(auth.uid(),'moderation_'||p_decision,
    jsonb_build_object('queue_id',p_queue_id,'content_type',q.content_type,'content_id',q.content_id,'sender_id',q.sender_id));
end; $$;
create or replace function public.wasl_admin_get_moderation_content(p_queue_id uuid)
returns jsonb language plpgsql security definer set search_path=public as $$
declare q public.wasl_moderation_queue; result jsonb;
begin
  if auth.uid() is null or coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin','moderator') then raise exception 'forbidden'; end if;
  select * into q from public.wasl_moderation_queue where id=p_queue_id;
  if q.id is null then raise exception 'not found'; end if;
  if q.content_type='message' then
    select jsonb_build_object('content_type','message','body',m.body,'kind',m.kind,'media_path',m.media_path,
      'media_name',m.media_name,'media_mime',m.media_mime,'media_bucket','wasl-chat-media') into result
      from public.wasl_messages m where m.id=q.content_id;
  else
    select jsonb_build_object('content_type','story','caption',s.caption,'media_path',s.media_path,
      'media_type',s.media_type,'media_bucket','wasl-stories') into result from public.wasl_stories s where s.id=q.content_id;
  end if;
  return coalesce(result,'{}'::jsonb);
end; $$;
create or replace function public.wasl_admin_set_verified(p_target uuid,p_verified boolean)
returns void language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin') then raise exception 'forbidden'; end if;
  update public.wasl_profiles set is_verified=p_verified,verified_at=case when p_verified then now() else null end,
    verified_by=case when p_verified then auth.uid() else null end where id=p_target;
  if not found then raise exception 'user not found'; end if;
  insert into public.wasl_audit_log(actor,action,target) values(auth.uid(),
    case when p_verified then 'verify_user' else 'unverify_user' end,jsonb_build_object('user_id',p_target));
end; $$;
create or replace function public.wasl_admin_add_moderation_term(p_term text,p_category text)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_id uuid; v_term text;
begin
  if auth.uid() is null or coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin') then raise exception 'forbidden'; end if;
  v_term:=lower(trim(coalesce(p_term,'')));
  if char_length(v_term) not between 2 and 80 then raise exception 'invalid term'; end if;
  if p_category not in ('profanity','harassment','political','religious','other') then raise exception 'invalid category'; end if;
  insert into public.wasl_moderation_terms(term,category,created_by) values(v_term,p_category,auth.uid())
  on conflict(term) do update set category=excluded.category,active=true returning id into v_id;
  insert into public.wasl_audit_log(actor,action,target) values(auth.uid(),'add_moderation_term',
    jsonb_build_object('term',v_term,'category',p_category)); return v_id;
end; $$;
create or replace function public.wasl_admin_remove_moderation_term(p_id uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin') then raise exception 'forbidden'; end if;
  delete from public.wasl_moderation_terms where id=p_id;
  insert into public.wasl_audit_log(actor,action,target) values(auth.uid(),'remove_moderation_term',jsonb_build_object('term_id',p_id));
end; $$;
create or replace function public.wasl_admin_stats()
returns jsonb language plpgsql security definer set search_path=public as $$
begin
  if not public.wasl_is_staff() then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'users',(select count(*) from public.wasl_profiles),
    'online_5m',(select count(*) from public.wasl_profiles where last_seen>now()-interval '5 minutes'),
    'suspended',(select count(distinct user_id) from public.wasl_sanctions where lifted_at is null and (until is null or until>now())),
    'messages',(select count(*) from public.wasl_messages),'stories',(select count(*) from public.wasl_stories),
    'groups',(select count(*) from public.wasl_conversations where is_group),
    'new_reports',(select count(*) from public.wasl_reports where status='new'),
    'pending_moderation',(select count(*) from public.wasl_moderation_queue where status='pending'),
    'verified',(select count(*) from public.wasl_profiles where is_verified),
    'signups_7d',(select count(*) from public.wasl_profiles where created_at>now()-interval '7 days'));
end; $$;
revoke all on function public.wasl_admin_review_content(uuid,text,text) from public,anon;
revoke all on function public.wasl_admin_get_moderation_content(uuid) from public,anon;
revoke all on function public.wasl_admin_set_verified(uuid,boolean) from public,anon;
revoke all on function public.wasl_admin_add_moderation_term(text,text) from public,anon;
revoke all on function public.wasl_admin_remove_moderation_term(uuid) from public,anon;
grant execute on function public.wasl_admin_review_content(uuid,text,text) to authenticated;
grant execute on function public.wasl_admin_get_moderation_content(uuid) to authenticated;
grant execute on function public.wasl_admin_set_verified(uuid,boolean) to authenticated;
grant execute on function public.wasl_admin_add_moderation_term(text,text) to authenticated;
grant execute on function public.wasl_admin_remove_moderation_term(uuid) to authenticated;
drop policy if exists wasl_storage_staff_review_read on storage.objects;
create policy wasl_storage_staff_review_read on storage.objects for select to authenticated
using (bucket_id in ('wasl-chat-media','wasl-stories') and public.wasl_is_staff());
commit;
