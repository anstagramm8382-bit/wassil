-- WASL V11: move story visibility logic out of the exposed public schema.
-- All RLS/storage policies use this private helper; direct RPC access is not exposed.
begin;
create or replace function private.wasl_can_see_story(s public.wasl_stories)
returns boolean
language sql
stable
security definer
set search_path=public,private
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
revoke all on function private.wasl_can_see_story(public.wasl_stories) from public,anon;
grant usage on schema private to authenticated;
grant execute on function private.wasl_can_see_story(public.wasl_stories) to authenticated;

drop policy if exists wasl_stories_read on public.wasl_stories;
create policy wasl_stories_read on public.wasl_stories
for select to authenticated
using (private.wasl_can_see_story(wasl_stories.*));

drop policy if exists wasl_story_views_insert on public.wasl_story_views;
create policy wasl_story_views_insert on public.wasl_story_views
for insert to authenticated
with check (
  viewer_id=(select auth.uid())
  and exists (
    select 1 from public.wasl_stories actual
    where actual.id=wasl_story_views.story_id
      and private.wasl_can_see_story(actual.*)
  )
);

drop policy if exists wasl_storage_story_read on storage.objects;
create policy wasl_storage_story_read on storage.objects
for select to authenticated
using (
  bucket_id='wasl-stories'
  and exists (
    select 1 from public.wasl_stories s
    where s.media_path=objects.name
      and private.wasl_can_see_story(s.*)
  )
);

drop function public.wasl_can_see_story(public.wasl_stories);
commit;
