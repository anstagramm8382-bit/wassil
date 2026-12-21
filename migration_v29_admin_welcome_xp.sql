-- WASL v29: admin direct messaging, welcome chat for new profiles, and compact XP UI support.
alter table public.wasl_conversations add column if not exists is_system boolean not null default false;
create or replace function public.wasl_start_direct(other uuid) returns uuid language plpgsql security definer set search_path=public,pg_temp as $function$
declare cid uuid;
begin
 if auth.uid() is null then raise exception 'authentication required'; end if;
 if other is null or other=auth.uid() then raise exception 'invalid recipient'; end if;
 if not exists(select 1 from public.wasl_profiles where id=other) then raise exception 'user not found'; end if;
 if not coalesce(public.wasl_is_staff(),false) and not exists(select 1 from public.wasl_follows f where f.follower_id=auth.uid() and f.following_id=other) then
  raise exception 'follow_required: تابع هذا الحساب أولاً حتى تتمكن من مراسلته';
 end if;
 select c.id into cid from public.wasl_conversations c where not c.is_group and not coalesce(c.is_system,false)
  and exists(select 1 from public.wasl_members m where m.conversation_id=c.id and m.user_id=auth.uid())
  and exists(select 1 from public.wasl_members m where m.conversation_id=c.id and m.user_id=other)
  and (select count(*) from public.wasl_members m where m.conversation_id=c.id)=2 limit 1;
 if cid is null then
  insert into public.wasl_conversations(created_by) values(auth.uid()) returning id into cid;
  insert into public.wasl_members(conversation_id,user_id) values(cid,auth.uid()),(cid,other);
 end if;
 return cid;
end $function$;
create or replace function public.wasl_xp_on_message() returns trigger language plpgsql security definer set search_path=public,pg_temp as $function$
begin
 if exists(select 1 from public.wasl_conversations c where c.id=new.conversation_id and coalesce(c.is_system,false)) then return new; end if;
 if new.moderation_status='approved' and (length(trim(coalesce(new.body,'')))>0 or new.media_path is not null) then
  perform public.wasl_xp_award_event(new.sender_id,'message',new.id::text);
 end if;
 return new;
end; $function$;
create or replace function public.wasl_create_welcome_chat() returns trigger language plpgsql security definer set search_path=public,pg_temp as $function$
declare v_sender uuid; v_conversation uuid;
begin
 select user_id into v_sender from public.wasl_admin_roles where role='super_admin' order by created_at asc limit 1;
 if v_sender is null then select user_id into v_sender from public.wasl_admin_roles order by created_at asc limit 1; end if;
 if v_sender is null then raise warning 'WASL welcome chat skipped: no system sender/admin role exists'; return new; end if;
 insert into public.wasl_conversations(is_group,name,description,created_by,is_system)
 values(true,'نظام وَصْل','رسائل ترحيب وتنبيهات من نظام وَصْل',v_sender,true) returning id into v_conversation;
 insert into public.wasl_members(conversation_id,user_id,role) values(v_conversation,new.id,'member');
 insert into public.wasl_messages(conversation_id,sender_id,body,kind) values(
  v_conversation,v_sender,
  'هلا وغلا بيك بـ وَصْل! 💙' || E'\n' ||
  'نورتنا وصرت واحد من أهل التطبيق. نتمنى تقضي وقت حلو، تتعرف على ناس طيبة، وتبقى على تواصل ويه أحبابك.' || E'\n' ||
  'كمّل ملفك وابدأ شارك لحظاتك… والمكان مكانك 🌟' || E'\n' || 'أهلاً بيك بيناتنا!','text');
 return new;
end; $function$;
drop trigger if exists wasl_welcome_chat_on_signup on public.wasl_profiles;
create trigger wasl_welcome_chat_on_signup after insert on public.wasl_profiles for each row execute function public.wasl_create_welcome_chat();
create or replace function public.wasl_block_system_chat_messages() returns trigger language plpgsql security definer set search_path=public,pg_temp as $function$
begin
 if exists(select 1 from public.wasl_conversations c where c.id=new.conversation_id and coalesce(c.is_system,false))
  and auth.uid() is not null and not coalesce(public.wasl_is_staff(),false) then
  raise exception 'system chat is read only';
 end if;
 return new;
end; $function$;
drop trigger if exists wasl_block_system_chat_messages_trigger on public.wasl_messages;
create trigger wasl_block_system_chat_messages_trigger before insert on public.wasl_messages for each row execute function public.wasl_block_system_chat_messages();