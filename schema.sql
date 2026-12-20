-- WASL core schema. Run in Supabase SQL Editor.
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique not null check (username ~ '^[a-z0-9_]{3,20}$'),
  display_name text not null default '',
  bio text default '',
  avatar_url text,
  last_seen timestamptz default now()
);
create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  is_group boolean not null default false,
  name text, description text,
  created_by uuid references public.profiles(id),
  created_at timestamptz default now()
);
create table public.members (
  conversation_id uuid references public.conversations(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('admin','member')),
  muted boolean not null default false,
  primary key (conversation_id, user_id)
);
create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id),
  body text not null check (char_length(body) between 1 and 4000),
  reply_to uuid references public.messages(id),
  created_at timestamptz default now(),
  edited_at timestamptz
);
create index on public.messages (conversation_id, created_at desc);

create or replace function public.is_member(cid uuid) returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from members where conversation_id = cid and user_id = auth.uid()) $$;

-- Create profile automatically from signup metadata
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles (id, username, display_name)
  values (new.id, lower(new.raw_user_meta_data->>'username'),
          coalesce(new.raw_user_meta_data->>'display_name', ''));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Start (or reuse) a direct chat
create or replace function public.start_direct(other uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if other = auth.uid() then raise exception 'self chat not allowed'; end if;
  select c.id into cid from conversations c
   where not c.is_group
     and exists (select 1 from members m where m.conversation_id=c.id and m.user_id=auth.uid())
     and exists (select 1 from members m where m.conversation_id=c.id and m.user_id=other) limit 1;
  if cid is null then
    insert into conversations(created_by) values (auth.uid()) returning id into cid;
    insert into members(conversation_id,user_id) values (cid,auth.uid()),(cid,other);
  end if;
  return cid;
end $$;

alter table profiles enable row level security;
alter table conversations enable row level security;
alter table members enable row level security;
alter table messages enable row level security;

create policy "profiles read" on profiles for select to authenticated using (true);
create policy "profiles update own" on profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());
create policy "conv read" on conversations for select to authenticated using (is_member(id));
create policy "members read" on members for select to authenticated using (is_member(conversation_id));
create policy "msg read" on messages for select to authenticated using (is_member(conversation_id));
create policy "msg insert" on messages for insert to authenticated
  with check (sender_id = auth.uid() and is_member(conversation_id));
create policy "msg edit own" on messages for update to authenticated
  using (sender_id = auth.uid()) with check (sender_id = auth.uid());
create policy "msg delete own" on messages for delete to authenticated using (sender_id = auth.uid());

alter publication supabase_realtime add table public.messages;
