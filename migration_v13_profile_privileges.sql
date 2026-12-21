-- WASL V13: prevent users from self-editing trusted identity and admin-controlled fields.
-- Profile edits remain available for display_name, bio, avatar_url, cover_url and privacy/last-seen settings.
begin;
revoke all privileges on table public.wasl_profiles from anon;
revoke insert, update, delete, truncate, references, trigger on table public.wasl_profiles from authenticated;
revoke update (id, username, display_name, bio, avatar_url, cover_url, last_seen, created_at, show_last_seen, must_change_password, is_verified, verified_at, verified_by) on table public.wasl_profiles from anon, authenticated;
grant select on table public.wasl_profiles to authenticated;
grant update (display_name, bio, avatar_url, cover_url, last_seen, show_last_seen) on table public.wasl_profiles to authenticated;
commit;
