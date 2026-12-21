-- WASL V10: validate the story row passed to the RLS visibility helper.
-- Prevents callers from forging a composite story record to probe private chat relationships.
begin;
create or replace function public.wasl_can_see_story(s public.wasl_stories)
returns boolean
language sql
stable
security definer
set search_path=public
as $$
  select exists (
    select 1
    from public.wasl_stories actual
    where actual.id=(s).id
      and (
        actual.user_id=(select auth.uid())
        or (
          actual.moderation_status='approved'
          and actual.expires_at>now()
          and not exists (
            select 1 from public.wasl_sanctions sx
            where sx.user_id=actual.user_id
              and sx.lifted_at is null
              and sx.kind in ('suspend','ban')
              and (sx.until is null or sx.until>now())
          )
          and not ((select auth.uid())=any(actual.hidden_from))
          and (
            actual.audience='everyone'
            or public.wasl_shares_chat(actual.user_id,(select auth.uid()))
          )
        )
      )
  );
$$;
commit;
