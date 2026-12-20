-- WASL V3 — security hardening for the UNPREFIXED schema (schema.sql + migration_v2.sql). Safe to re-run.
-- Do NOT run on the cloud project as-is: its tables use the wasl_ prefix.
begin;
-- Non-staff used to get NULL, so "if staff_role() not in (...)" never raised (privilege escalation).
create or replace function public.staff_role() returns text language sql stable security definer set search_path=public as
$$ select coalesce((select role from admin_roles where user_id = auth.uid()), '') $$;
revoke all on function public.appeal_sanction(uuid,text), public.start_direct(uuid) from public, anon;
grant execute on function public.appeal_sanction(uuid,text), public.start_direct(uuid) to authenticated;
-- A sender could move an edited message into a chat they are not in.
create or replace function public.lock_message_identity() returns trigger language plpgsql set search_path=public as $$
begin
  if new.conversation_id <> old.conversation_id or new.sender_id <> old.sender_id then
    raise exception 'immutable message fields';
  end if;
  return new;
end $$;
drop trigger if exists lock_message_identity on public.messages;
create trigger lock_message_identity before update on public.messages
  for each row execute function public.lock_message_identity();
drop policy if exists "msg edit guard" on public.messages;
create policy "msg edit guard" on public.messages as restrictive for update to authenticated
  using (is_member(conversation_id) and not is_sanctioned(auth.uid()))
  with check (is_member(conversation_id) and (media_path is null or split_part(media_path,'/',1) = conversation_id::text));
drop policy if exists "msg media path" on public.messages;
create policy "msg media path" on public.messages as restrictive for insert to authenticated
  with check (media_path is null or split_part(media_path,'/',1) = conversation_id::text);
drop policy if exists "story path own" on public.stories;
create policy "story path own" on public.stories as restrictive for insert to authenticated
  with check (split_part(media_path,'/',1) = auth.uid()::text);
drop policy if exists "story path own update" on public.stories;
create policy "story path own update" on public.stories as restrictive for update to authenticated
  using (true) with check (split_part(media_path,'/',1) = auth.uid()::text);
commit;
