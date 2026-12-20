-- WASL V14: reserve the single-character username "1" for the existing owner.
-- Keeps the owner's UUID unchanged so chats, stories, groups, and profile relations remain intact.
begin;

alter table public.wasl_profiles
  drop constraint if exists wasl_profiles_username_check;

alter table public.wasl_profiles
  add constraint wasl_profiles_username_check
  check (username = '1' or username ~ '^[a-z0-9]{4,20}$');

create or replace function private.wasl_guard_reserved_owner_username()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if new.username = '1' and new.id <> 'fd7f8382-c011-4132-b567-69631e40a8df'::uuid then
    raise exception 'reserved_username';
  end if;
  if tg_op = 'UPDATE' and old.id = 'fd7f8382-c011-4132-b567-69631e40a8df'::uuid and old.username = '1' and new.username <> '1' then
    raise exception 'owner_username_is_reserved';
  end if;
  return new;
end;
$$;

revoke all on function private.wasl_guard_reserved_owner_username() from public, anon, authenticated;

drop trigger if exists wasl_guard_reserved_owner_username on public.wasl_profiles;
create trigger wasl_guard_reserved_owner_username
before insert or update of username on public.wasl_profiles
for each row execute function private.wasl_guard_reserved_owner_username();

create or replace function private.wasl_guard_reserved_owner_role()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if tg_op = 'DELETE' then
    if old.user_id = 'fd7f8382-c011-4132-b567-69631e40a8df'::uuid then
      raise exception 'owner_role_is_protected';
    end if;
    return old;
  end if;
  if new.user_id = 'fd7f8382-c011-4132-b567-69631e40a8df'::uuid and new.role <> 'super_admin' then
    raise exception 'owner_role_is_protected';
  end if;
  return new;
end;
$$;

revoke all on function private.wasl_guard_reserved_owner_role() from public, anon, authenticated;

drop trigger if exists wasl_guard_reserved_owner_role on public.wasl_admin_roles;
create trigger wasl_guard_reserved_owner_role
before update or delete on public.wasl_admin_roles
for each row execute function private.wasl_guard_reserved_owner_role();

commit;
