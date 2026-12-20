-- WASL V7: hide unapproved content from other members, secure trigger RPCs,
-- and add efficient read receipts. Additive WASL-only migration.
begin;
create or replace function public.wasl_mark_conversation_read(p_conversation uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or not public.wasl_is_member(p_conversation) then
    raise exception 'forbidden';
  end if;
  insert into public.wasl_message_reads(message_id,conversation_id,user_id)
  select m.id,m.conversation_id,auth.uid()
  from public.wasl_messages m
  where m.conversation_id=p_conversation
    and m.sender_id<>auth.uid()
    and m.moderation_status='approved'
  on conflict(message_id,user_id) do update set read_at=now();
end; $$;
revoke all on function public.wasl_mark_conversation_read(uuid) from public,anon;
grant execute on function public.wasl_mark_conversation_read(uuid) to authenticated;
create or replace function public.wasl_can_see_story(s public.wasl_stories)
returns boolean language sql stable security definer set search_path=public as $$
  select s.user_id=(select auth.uid()) or (
    s.moderation_status='approved'
    and s.expires_at>now()
    and not exists (
      select 1 from public.wasl_sanctions sx
      where sx.user_id=s.user_id and sx.lifted_at is null
        and sx.kind in ('suspend','ban')
        and (sx.until is null or sx.until>now())
    )
    and not ((select auth.uid())=any(s.hidden_from))
    and (s.audience='everyone' or public.wasl_shares_chat(s.user_id,(select auth.uid())))
  );
$$;
drop policy if exists wasl_messages_read on public.wasl_messages;
create policy wasl_messages_read on public.wasl_messages
for select to authenticated
using (
  sender_id=(select auth.uid())
  or public.wasl_is_staff()
  or (public.wasl_is_member(conversation_id) and moderation_status='approved')
);
drop policy if exists wasl_storage_chat_read on storage.objects;
create policy wasl_storage_chat_read on storage.objects
for select to authenticated
using (
  bucket_id='wasl-chat-media'
  and exists (
    select 1 from public.wasl_messages m
    where m.media_path=objects.name
      and m.conversation_id=(storage.foldername(objects.name))[1]::uuid
      and (m.moderation_status='approved' or m.sender_id=(select auth.uid()))
  )
  and public.wasl_is_member((storage.foldername(objects.name))[1]::uuid)
);
-- These functions are invoked only by their table triggers, not as RPCs.
revoke all on function public.wasl_scan_message_for_moderation() from public,anon,authenticated;
revoke all on function public.wasl_scan_story_for_moderation() from public,anon,authenticated;
commit;
