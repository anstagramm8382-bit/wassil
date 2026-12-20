-- WASL custom friend identifiers: admin-managed, unique numeric IDs.
alter table public.wasl_profiles add column if not exists friend_id text;
alter table public.wasl_public_profiles add column if not exists friend_id text;
create unique index if not exists wasl_profiles_friend_id_uidx on public.wasl_profiles(friend_id) where friend_id is not null;
create unique index if not exists wasl_public_profiles_friend_id_uidx on public.wasl_public_profiles(friend_id) where friend_id is not null;

create or replace function public.wasl_sync_public_profile()
returns trigger language plpgsql security definer set search_path to 'public'
as $function$
begin
 insert into public.wasl_public_profiles(id,username,display_name,bio,avatar_url,cover_url,created_at,is_verified,friend_id)
 values(new.id,new.username,new.display_name,new.bio,new.avatar_url,new.cover_url,new.created_at,new.is_verified,new.friend_id)
 on conflict(id) do update set username=excluded.username,display_name=excluded.display_name,bio=excluded.bio,
 avatar_url=excluded.avatar_url,cover_url=excluded.cover_url,created_at=excluded.created_at,
 is_verified=excluded.is_verified,friend_id=excluded.friend_id;
 return new;
end;
$function$;

drop trigger if exists wasl_sync_public_profile_trigger on public.wasl_profiles;
create trigger wasl_sync_public_profile_trigger
after insert or update of username,display_name,bio,avatar_url,cover_url,is_verified,friend_id
on public.wasl_profiles for each row execute function public.wasl_sync_public_profile();

create or replace function public.wasl_protect_profile_verified_fields()
returns trigger language plpgsql set search_path to 'public'
as $function$
begin
 if new.friend_id is distinct from old.friend_id and auth.uid() is not null
 and coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin') then
   raise exception 'friend identifier is admin-managed';
 end if;
 if (new.is_verified is distinct from old.is_verified or new.verified_at is distinct from old.verified_at
 or new.verified_by is distinct from old.verified_by)
 and coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin') then
   raise exception 'verification is admin-managed';
 end if;
 return new;
end;
$function$;
