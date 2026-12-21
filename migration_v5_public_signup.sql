-- WASL V5: secure public username registration. Additive and isolated from b9_*.
begin;
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
create table if not exists private.wasl_signup_attempts (
  ip_hash text primary key,
  window_started_at timestamptz not null default now(),
  attempts integer not null default 0,
  updated_at timestamptz not null default now()
);
revoke all on private.wasl_signup_attempts from public, anon, authenticated;
grant all on private.wasl_signup_attempts to service_role;
create or replace function public.wasl_signup_rate_limit(p_ip_hash text)
returns boolean language plpgsql security definer
set search_path = pg_catalog, private
as $$
declare v_allowed boolean;
begin
  if p_ip_hash is null or length(p_ip_hash) < 32 or length(p_ip_hash) > 128 then return false; end if;
  perform pg_advisory_xact_lock(hashtext(p_ip_hash));
  insert into private.wasl_signup_attempts(ip_hash, window_started_at, attempts, updated_at)
  values (p_ip_hash, now(), 1, now())
  on conflict (ip_hash) do update set
    attempts = case when private.wasl_signup_attempts.window_started_at < now() - interval '1 hour'
                    then 1 else private.wasl_signup_attempts.attempts + 1 end,
    window_started_at = case when private.wasl_signup_attempts.window_started_at < now() - interval '1 hour'
                              then now() else private.wasl_signup_attempts.window_started_at end,
    updated_at = now();
  select attempts <= 8 into v_allowed from private.wasl_signup_attempts where ip_hash = p_ip_hash;
  return coalesce(v_allowed, false);
end;
$$;
revoke all on function public.wasl_signup_rate_limit(text) from public, anon, authenticated;
grant execute on function public.wasl_signup_rate_limit(text) to service_role;
create or replace function public.wasl_handle_new_user()
returns trigger language plpgsql security definer set search_path = public
as $function$
declare v_username text; v_display_name text;
begin
  if coalesce(new.raw_user_meta_data->>'wasl_managed', 'false') <> 'true' then return new; end if;
  v_username := lower(coalesce(new.raw_user_meta_data->>'username', ''));
  v_display_name := left(coalesce(new.raw_user_meta_data->>'display_name', ''), 80);
  if v_username !~ '^[a-z0-9]{4,20}$' then raise exception 'invalid WASL username'; end if;
  insert into public.wasl_profiles(id, username, display_name, must_change_password)
  values(new.id, v_username, v_display_name, false) on conflict (id) do nothing;
  return new;
end;
$function$;
commit;
