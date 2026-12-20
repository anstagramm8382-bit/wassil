-- WASL V2 — additive migration (does NOT drop existing tables/data). Run after schema.sql.
begin;

-- ===== 1. Profiles =====
alter table profiles add column if not exists cover_url text;
alter table profiles add column if not exists created_at timestamptz default now();
alter table profiles add column if not exists show_last_seen text not null default 'everyone'
  check (show_last_seen in ('everyone','contacts','nobody'));

-- ===== 2. Roles (clients can never write this table) =====
create table if not exists admin_roles (
  user_id uuid primary key references profiles(id) on delete cascade,
  role text not null check (role in ('super_admin','admin','moderator')),
  granted_by uuid, created_at timestamptz default now()
);
alter table admin_roles enable row level security;

create or replace function staff_role() returns text language sql stable security definer set search_path=public as
$$ select role from admin_roles where user_id = auth.uid() $$;
create or replace function is_staff() returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from admin_roles where user_id = auth.uid()) $$;
create policy "roles read self or staff" on admin_roles for select to authenticated
  using (user_id = auth.uid() or is_staff());

-- ===== 3. Sanctions, reports, audit =====
create table if not exists sanctions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles(id) on delete cascade,
  kind text not null check (kind in ('suspend','ban','restrict')),
  reason text not null, until timestamptz,
  created_by uuid not null, created_at timestamptz default now(),
  lifted_at timestamptz, appeal text, appeal_at timestamptz
);
create table if not exists reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null default auth.uid() references profiles(id),
  target_user uuid references profiles(id),
  target_message uuid references messages(id) on delete set null,
  target_story uuid,
  category text not null check (category in ('abuse','message','media','impersonation','spam','harassment')),
  details text check (char_length(details) <= 1000),
  status text not null default 'new' check (status in ('new','reviewing','accepted','rejected')),
  decided_by uuid, decision_note text, created_at timestamptz default now()
);
create table if not exists admin_notes (
  id uuid primary key default gen_random_uuid(), user_id uuid references profiles(id) on delete cascade,
  author uuid not null, note text not null, created_at timestamptz default now()
);
create table if not exists audit_log (
  id bigint generated always as identity primary key,
  actor uuid, action text not null, target jsonb, created_at timestamptz default now()
);
alter table sanctions enable row level security;
alter table reports enable row level security;
alter table admin_notes enable row level security;
alter table audit_log enable row level security;

create or replace function is_sanctioned(uid uuid) returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from sanctions where user_id=uid and lifted_at is null
   and kind in ('suspend','ban') and (until is null or until > now())) $$;

create policy "sanctions own or staff" on sanctions for select to authenticated using (user_id = auth.uid() or is_staff());
create policy "reports insert own" on reports for insert to authenticated
  with check (reporter_id = auth.uid() and not is_sanctioned(auth.uid()));
create policy "reports read own or staff" on reports for select to authenticated using (reporter_id = auth.uid() or is_staff());
create policy "notes staff" on admin_notes for select to authenticated using (staff_role() in ('super_admin','admin'));
create policy "audit read" on audit_log for select to authenticated using (staff_role() in ('super_admin','admin'));

-- Suspended/banned users cannot send messages
drop policy if exists "msg insert" on messages;
create policy "msg insert" on messages for insert to authenticated
  with check (sender_id = auth.uid() and is_member(conversation_id) and not is_sanctioned(auth.uid()));

-- ===== 4. Messages: attachments =====
alter table messages alter column body set default '';
alter table messages drop constraint if exists messages_body_check;
alter table messages add constraint messages_body_len check (char_length(body) <= 4000);
alter table messages add column if not exists kind text not null default 'text'
  check (kind in ('text','image','video','audio','file'));
alter table messages add column if not exists media_path text;
alter table messages add column if not exists media_name text;
alter table messages add column if not exists media_size bigint;
alter table messages add column if not exists media_mime text;
alter table messages add constraint messages_not_empty check (char_length(body) > 0 or media_path is not null);

-- ===== 5. Stories =====
create or replace function shares_chat(a uuid, b uuid) returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from members m1 join members m2 on m1.conversation_id=m2.conversation_id
   where m1.user_id=a and m2.user_id=b) $$;

create table if not exists stories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references profiles(id) on delete cascade,
  media_path text not null, media_type text not null check (media_type in ('image','video')),
  caption text check (char_length(caption) <= 500), overlay jsonb default '[]',
  audience text not null default 'contacts' check (audience in ('everyone','contacts')),
  hidden_from uuid[] not null default '{}',
  keep_archive boolean not null default false,
  created_at timestamptz default now(), expires_at timestamptz not null default now() + interval '24 hours'
);
create table if not exists story_views (
  story_id uuid references stories(id) on delete cascade,
  viewer_id uuid references profiles(id) on delete cascade default auth.uid(),
  viewed_at timestamptz default now(), primary key (story_id, viewer_id)
);
alter table stories enable row level security;
alter table story_views enable row level security;

create or replace function can_see_story(s stories) returns boolean language sql stable security definer set search_path=public as
$$ select s.user_id = auth.uid() or (
   s.expires_at > now() and not is_sanctioned(s.user_id) and not (auth.uid() = any(s.hidden_from))
   and (s.audience = 'everyone' or shares_chat(s.user_id, auth.uid()))) $$;

create policy "stories read" on stories for select to authenticated using (can_see_story(stories));
create policy "stories insert" on stories for insert to authenticated
  with check (user_id = auth.uid() and not is_sanctioned(auth.uid()));
create policy "stories update own" on stories for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "stories delete own" on stories for delete to authenticated using (user_id = auth.uid());
create policy "views insert" on story_views for insert to authenticated
  with check (viewer_id = auth.uid() and exists(select 1 from stories s where s.id = story_id and can_see_story(s)));
create policy "views read" on story_views for select to authenticated
  using (viewer_id = auth.uid() or exists(select 1 from stories s where s.id = story_id and s.user_id = auth.uid()));

-- ===== 6. Admin RPCs (server-side enforcement + audit) =====
create or replace function admin_sanction(target uuid, k text, why text, until_ts timestamptz default null) returns uuid
language plpgsql security definer set search_path=public as $$
declare sid uuid;
begin
  if staff_role() not in ('super_admin','admin') then raise exception 'forbidden'; end if;
  if exists(select 1 from admin_roles where user_id = target) and staff_role() <> 'super_admin' then raise exception 'forbidden'; end if;
  insert into sanctions(user_id,kind,reason,until,created_by) values (target,k,why,until_ts,auth.uid()) returning id into sid;
  insert into audit_log(actor,action,target) values (auth.uid(),'sanction',jsonb_build_object('user',target,'kind',k,'reason',why,'until',until_ts));
  return sid;
end $$;

create or replace function admin_lift_sanction(sid uuid) returns void language plpgsql security definer set search_path=public as $$
begin
  if staff_role() not in ('super_admin','admin') then raise exception 'forbidden'; end if;
  update sanctions set lifted_at = now() where id = sid;
  insert into audit_log(actor,action,target) values (auth.uid(),'lift_sanction',jsonb_build_object('sanction',sid));
end $$;

create or replace function admin_set_role(target uuid, r text) returns void language plpgsql security definer set search_path=public as $$
begin
  if staff_role() <> 'super_admin' then raise exception 'forbidden'; end if;
  if r is null then delete from admin_roles where user_id = target;
  else insert into admin_roles(user_id,role,granted_by) values (target,r,auth.uid())
       on conflict (user_id) do update set role = excluded.role, granted_by = auth.uid(); end if;
  insert into audit_log(actor,action,target) values (auth.uid(),'set_role',jsonb_build_object('user',target,'role',r));
end $$;

create or replace function admin_decide_report(rid uuid, st text, note text) returns void language plpgsql security definer set search_path=public as $$
begin
  if not is_staff() then raise exception 'forbidden'; end if;
  update reports set status = st, decided_by = auth.uid(), decision_note = note where id = rid;
  insert into audit_log(actor,action,target) values (auth.uid(),'decide_report',jsonb_build_object('report',rid,'status',st));
end $$;

-- Staff may read ONLY the message attached to a specific report, and every read is logged
create or replace function admin_get_reported_message(rid uuid) returns messages
language plpgsql security definer set search_path=public as $$
declare m messages;
begin
  if not is_staff() then raise exception 'forbidden'; end if;
  select msg.* into m from messages msg join reports r on r.target_message = msg.id where r.id = rid;
  insert into audit_log(actor,action,target) values (auth.uid(),'view_reported_message',jsonb_build_object('report',rid));
  return m;
end $$;

create or replace function admin_stats() returns jsonb language plpgsql security definer set search_path=public as $$
begin
  if not is_staff() then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'users', (select count(*) from profiles),
    'online_5m', (select count(*) from profiles where last_seen > now() - interval '5 minutes'),
    'suspended', (select count(distinct user_id) from sanctions where lifted_at is null and (until is null or until > now())),
    'messages', (select count(*) from messages),
    'stories', (select count(*) from stories),
    'groups', (select count(*) from conversations where is_group),
    'new_reports', (select count(*) from reports where status = 'new'),
    'signups_7d', (select count(*) from profiles where created_at > now() - interval '7 days'));
end $$;

create or replace function appeal_sanction(sid uuid, txt text) returns void language sql security definer set search_path=public as
$$ update sanctions set appeal = left(txt,1000), appeal_at = now() where id = sid and user_id = auth.uid() and lifted_at is null $$;

revoke all on function admin_sanction, admin_lift_sanction, admin_set_role, admin_decide_report,
  admin_get_reported_message, admin_stats from public, anon;
grant execute on function admin_sanction, admin_lift_sanction, admin_set_role, admin_decide_report,
  admin_get_reported_message, admin_stats, appeal_sanction to authenticated;

-- ===== 7. Storage =====
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
 ('avatars','avatars',true, 5242880, array['image/jpeg','image/png','image/webp']),
 ('covers','covers',true, 8388608, array['image/jpeg','image/png','image/webp']),
 ('stories','stories',false, 52428800, array['image/jpeg','image/png','image/webp','video/mp4','video/webm']),
 ('chat-media','chat-media',false, 52428800, null)
on conflict (id) do nothing;

-- path convention: <user_id>/<file> for avatars/covers/stories; <conversation_id>/<file> for chat-media
create policy "own folder write" on storage.objects for insert to authenticated
  with check (bucket_id in ('avatars','covers','stories') and (storage.foldername(name))[1] = auth.uid()::text);
create policy "own folder modify" on storage.objects for update to authenticated
  using (bucket_id in ('avatars','covers','stories') and (storage.foldername(name))[1] = auth.uid()::text);
create policy "own folder delete" on storage.objects for delete to authenticated
  using (bucket_id in ('avatars','covers','stories') and (storage.foldername(name))[1] = auth.uid()::text);
create policy "stories media read" on storage.objects for select to authenticated
  using (bucket_id = 'stories' and exists (select 1 from stories s where s.media_path = name and can_see_story(s)));
create policy "chat media read" on storage.objects for select to authenticated
  using (bucket_id = 'chat-media' and is_member(((storage.foldername(name))[1])::uuid));
create policy "chat media write" on storage.objects for insert to authenticated
  with check (bucket_id = 'chat-media' and is_member(((storage.foldername(name))[1])::uuid) and not is_sanctioned(auth.uid()));

alter publication supabase_realtime add table public.stories;
commit;

-- After running: make yourself Super Admin ONCE from the SQL Editor (never from the client):
-- insert into admin_roles(user_id, role) select id, 'super_admin' from profiles where username = 'YOUR_USERNAME';
