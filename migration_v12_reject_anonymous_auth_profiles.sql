-- WASL V12: anonymous Supabase Auth sessions cannot create WASL profiles.
-- Prevents client-controlled user metadata from turning an anonymous session
-- into a WASL account. Existing library authentication is untouched.
begin;
create or replace function public.wasl_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare
  v_username text;
  v_display_name text;
begin
  if coalesce(new.is_anonymous,false) then
    return new;
  end if;
  if coalesce(new.raw_user_meta_data->>'wasl_managed','false') <> 'true' then
    return new;
  end if;
  v_username := lower(coalesce(new.raw_user_meta_data->>'username',''));
  v_display_name := left(coalesce(new.raw_user_meta_data->>'display_name',''),80);
  if v_username !~ '^[a-z0-9]{4,20}$' then
    raise exception 'invalid WASL username';
  end if;
  insert into public.wasl_profiles(id,username,display_name,must_change_password)
  values(new.id,v_username,v_display_name,false)
  on conflict(id) do nothing;
  return new;
end;
$$;
revoke all on function public.wasl_handle_new_user() from public,anon,authenticated;
commit;
