# WASL — Security audit notes (18 December 2026)

Scope: read-only inspection of the production Supabase project `kykmaqocfvulcaukueim` and source branch `wasl-release-20261218`. No production data or schema was changed during this audit.

## Confirmed finding: private relationship metadata exposed through an RPC

The database function `public.wasl_shares_chat(a uuid, b uuid)` is `SECURITY DEFINER` and its current ACL grants EXECUTE to `authenticated`. Its body accepts two arbitrary user IDs and returns whether those users share a conversation. A caller can therefore test relationships between other accounts without being one of the participants.

Impact: it does not return message contents, but exposes private social-graph metadata.

Resolution: migration `wasl_v9_hide_private_chat_relationship_rpc` was applied to production on 18 December 2026 and committed as `WASL/migration_v9_hide_private_chat_relationship_rpc.sql`. A live privilege query confirmed `authenticated_can_call=false`, `anon_can_call=false`, and `owner_can_call=true`. The function owner retains internal execution for the story visibility helper.

## Confirmed positive controls

- WASL tables inspected have RLS policies; conversation and message reads are scoped to membership, with sender/staff exceptions for messages.
- Message inserts require the current user as sender, conversation membership, and no active sanction.
- Bootstrap claim/finish functions are not executable by `authenticated`; their ACL is limited to `postgres` and `service_role`.
- Signup rate-limit helper is not executable by `authenticated`.
- Browser config contains only the project URL and publishable key; no service-role or secret key was found.
- WASL storage access policies are scoped; no changes were made to `b9_*` library objects.

## Project-wide advisor warnings (do not blindly change)

- Supabase Security Advisor reports public-schema SECURITY DEFINER functions executable by authenticated users. Some are intentionally guarded by `auth.uid()`, staff-role checks, or membership checks; review individually rather than blanket-revoking them.
- Leaked-password protection is disabled at the project Auth level. Enabling it may affect other apps sharing this Supabase project, including the existing library; do not change without assessing that shared impact.
- Anonymous-access warnings include WASL policies and `b9_*` library policies. Do not bulk-edit these because the project is shared.

## Release blockers remain

- `wasl-admin-accounts` Edge Function is not deployed.
- No WASL users or admin roles exist yet.
- GitHub Pages release has not been verified as published.
- End-to-end tests cannot pass until the authorized bootstrap and deployment path is available.

## Follow-up source fixes
- The client upload helper now sends the raw file body with the correct content type, URL-encodes path segments, reports useful upload errors, and obtains a fresh Supabase session token before each upload.
- Realtime message subscription now handles INSERT, UPDATE, and DELETE events so edits, moderation status changes, and deletions propagate to open chats.
- These are source-branch changes only; the static site has not yet been published or verified live.

## Additional V10 hardening
The `wasl_can_see_story` helper accepted a composite row argument and previously trusted its fields. Since it calls the private chat-sharing helper, a caller could attempt to forge a row and probe a relationship. Migration V10 now reloads the story by its stored ID and evaluates only the database row. A live SQL test passed a fabricated approved story with a random ID and returned `false`. The production migration and source migration file are both recorded.

## V11: private story visibility helper
The story visibility helper was moved from the exposed `public` schema into `private`. The story SELECT policy, story-view INSERT policy, and story-media storage SELECT policy now call the private helper. The old public function was dropped. Live checks confirm the public helper no longer exists, authenticated retains only the EXECUTE privilege required by RLS policies on the private helper, anonymous does not, and a forged story record returns false.

## V12: reject anonymous-auth WASL profiles
The production Auth `users` table includes `is_anonymous`. Migration V12 updates the WASL auth-user trigger to return without creating a WASL profile for anonymous Auth users, even if client-controlled user metadata claims `wasl_managed=true`. The trigger function is no longer executable directly by `public`, `anon`, or `authenticated`; it remains owned by the database for trigger execution. This change is scoped to WASL and does not alter the shared library's auth configuration.
