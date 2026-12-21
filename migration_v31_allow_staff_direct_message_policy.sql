-- Let staff start direct chats without following; ordinary users still need to follow.
drop policy if exists wasl_messages_require_follow_for_direct on public.wasl_messages;
create policy wasl_messages_require_follow_for_direct
on public.wasl_messages
as restrictive
for insert
to authenticated
with check (
  exists (
    select 1
    from public.wasl_conversations cv
    where cv.id = wasl_messages.conversation_id
      and (
        cv.is_group
        or public.wasl_is_staff()
        or exists (
          select 1
          from public.wasl_members other_member
          join public.wasl_follows f
            on f.follower_id = (select auth.uid())
           and f.following_id = other_member.user_id
          where other_member.conversation_id = cv.id
            and other_member.user_id <> (select auth.uid())
        )
      )
  )
);
