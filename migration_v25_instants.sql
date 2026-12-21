-- WASL v25: الصور الفورية. شغّله يدوياً من Supabase SQL Editor (بعد v17). لا يغيّر أي جدول قديم.
begin;
create table if not exists public.wasl_instants (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  path text not null,
  created_at timestamptz not null default now(),
  viewed_at timestamptz
);
create index if not exists wasl_instants_inbox_idx on public.wasl_instants (recipient_id, created_at desc);
create index if not exists wasl_instants_path_idx on public.wasl_instants (path);
alter table public.wasl_instants enable row level security;
drop policy if exists wasl_instants_read on public.wasl_instants;
create policy wasl_instants_read on public.wasl_instants for select to authenticated
  using (recipient_id = auth.uid() and created_at > now() - interval '24 hours');

create or replace function public.wasl_send_instant(p_path text, p_to uuid[]) returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  if auth.uid() is null or p_path not like auth.uid()::text || '/%' then raise exception 'not_allowed'; end if;
  if coalesce(array_length(p_to, 1), 0) not between 1 and 30 then raise exception 'bad_recipients'; end if;
  insert into public.wasl_instants (sender_id, recipient_id, path)
  select auth.uid(), t.id, p_path from (select distinct unnest(p_to) as id) t
  where exists (select 1 from public.wasl_follows where follower_id = auth.uid() and following_id = t.id)
    and exists (select 1 from public.wasl_follows where follower_id = t.id and following_id = auth.uid())
    and not public.wasl_is_blocked(t.id);
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.wasl_open_instant(p_id uuid) returns text
language sql security definer set search_path = '' as $$
  update public.wasl_instants set viewed_at = now()
  where id = p_id and recipient_id = auth.uid() and viewed_at is null
    and created_at > now() - interval '24 hours' and not public.wasl_is_blocked(sender_id)
  returning path;
$$;
revoke all on function public.wasl_send_instant(text, uuid[]), public.wasl_open_instant(uuid) from public, anon;
grant execute on function public.wasl_send_instant(text, uuid[]), public.wasl_open_instant(uuid) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('wasl-instants', 'wasl-instants', false, 5242880, array['image/jpeg']) on conflict (id) do nothing;
drop policy if exists wasl_instants_upload on storage.objects;
create policy wasl_instants_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'wasl-instants' and (storage.foldername(name))[1] = auth.uid()::text);
-- التنزيل متاح للمستلم لمدة 30 ثانية من لحظة الفتح فقط
drop policy if exists wasl_instants_download on storage.objects;
create policy wasl_instants_download on storage.objects for select to authenticated
  using (bucket_id = 'wasl-instants' and exists (select 1 from public.wasl_instants i
    where i.path = name and i.recipient_id = auth.uid() and i.viewed_at > now() - interval '30 seconds'));
commit;
