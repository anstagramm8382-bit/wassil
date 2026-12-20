-- WASL V9: prevent direct probing of private chat relationships.
-- The function remains available to its SECURITY DEFINER owner for internal
-- story-visibility checks, but is no longer an authenticated/anonymous RPC.
begin;
revoke all on function public.wasl_shares_chat(uuid, uuid) from public, anon, authenticated;
commit;
