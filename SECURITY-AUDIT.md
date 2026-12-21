# WASL — Security audit notes (21 December 2026)

## Scope
Reviewed the production Supabase project `kykmaqocfvulcaukueim`, the `main` branch of `anstagramm8382-bit/wassil`, current Edge Function source, RLS policies, storage buckets, triggers, and Supabase security/performance/health findings.

The project is `ACTIVE_HEALTHY` on PostgreSQL 17. The live GitHub Pages release metadata reports version `2.18.15`.

## Changes applied during this audit
1. **Admin direct messaging:** Updated the restrictive INSERT policy `wasl_messages_require_follow_for_direct` so `wasl_is_staff()` may bypass the follow requirement. The RPC `wasl_start_direct` already checks staff status server-side. A simulated authenticated super-admin transaction successfully inserted a test message and was rolled back. A regular non-following user remains blocked by the RPC.
2. **Internal XP trigger functions:** Revoked direct EXECUTE from `PUBLIC`, `anon`, and `authenticated` for the XP trigger functions `wasl_xp_apply_ledger`, `wasl_xp_auto_verification`, `wasl_xp_ensure_stats`, `wasl_xp_on_comment`, `wasl_xp_on_post`, `wasl_xp_on_post_like`, `wasl_xp_on_story`, and `wasl_xp_on_story_reaction`. Trigger execution remains attached to the existing database triggers. The welcome-chat, system-message-guard, and message-XP trigger functions were also restricted.
3. **Duplicate push policies:** Removed four duplicate policies from `wasl_push_subscriptions`, retaining the existing owner-scoped policies.
4. **RLS query planning:** Recreated 17 WASL policies with `(select auth.uid())` / `(select auth.jwt())` wrappers where appropriate. The performance advisor's RLS init-plan findings fell from 20 to 3; the remaining three are on b9 tables, not WASL.

All SQL test messages and temporary conversations were executed inside transactions and rolled back. No user messages or profile data were intentionally modified.

## Confirmed positive controls
- All 52 public-schema `wasl_*` tables have RLS enabled.
- `wasl_security_devices` and `wasl_security_events` have no RLS policies, but their table grants are restricted to `service_role`; they are intended for server-side Edge Function access only.
- Direct `anon`/PUBLIC RLS policies were not found on the WASL tables inspected.
- Private buckets include `wasl-chat-media`, `wasl-stories`, `wasl-instants`, and `wasl-support`. Public `wasl-avatars` and `wasl-covers` are used for public profile/avatar/cover assets.
- The signup welcome trigger `wasl_welcome_chat_on_signup` exists on `wasl_profiles` INSERT. Its function creates a read-only system conversation and welcome message. A real fresh-account end-to-end delivery test was not performed.
- The public client config contains a Supabase publishable key, not a service-role key. The Metered TURN credential is intentionally client-visible for its scoped TURN-credentials endpoint; its provider-side restrictions and quota should remain enabled.
- The `wasl-admin-accounts`, `wasl-security`, and `wasl-push` Edge Functions are ACTIVE. They have `verify_jwt=false`, but protected routes manually validate the bearer token and check staff roles or the acting user. Public registration/username-availability/reset-request actions are intentionally public and validate input/rate limits.
- XP trigger functions are no longer directly executable through PostgREST by anon/authenticated roles.

## Remaining Supabase Advisor findings
- `auth_allow_anonymous_sign_ins`: 55 findings across the shared project, including WASL and b9. WASL migration V12 prevents anonymous Auth users from receiving a WASL profile. Do not bulk-change shared policies or Auth settings without impact review.
- `auth_leaked_password_protection`: disabled at the shared Auth level. Not changed because the Supabase project also serves other applications.
- `authenticated_security_definer_function_executable`: 58 project-wide findings remain. The reviewed WASL RPCs generally enforce an authenticated actor, staff role, group membership, or row ownership; this lint finding is not by itself proof of an exploitable path. Do not blanket-revoke required user-facing RPCs.
- Three RLS init-plan and three duplicate permissive-policy findings remain on b9 tables, outside this WASL-only remediation.
- 46 unindexed foreign-key findings and 8 unused-index findings remain project-wide; several affect WASL. Index additions/removals need workload and table-size review before changing production.

## Hosting / browser limitations
- GitHub Pages ignores the repository `_headers` file. The page has a meta CSP, but it uses `unsafe-inline`; meta CSP cannot provide all response headers such as `X-Frame-Options`, `Referrer-Policy`, or `X-Content-Type-Options`. Earlier Mozilla Observatory results also reported missing/weak response headers. A host/CDN that applies response headers is needed for a complete header-level hardening.
- Public fetch verified the live app title and version metadata. An interactive browser run for console/network inspection could not start in this audit because the browser-automation wallet was below zero.
- No authenticated browser session was used. No real signup, device-to-device messaging, push delivery, or WebRTC call was tested end-to-end.

## Do not change without explicit approval
- Supabase Auth settings, including leaked-password protection or anonymous sign-in settings.
- Existing project keys, RLS policy families outside the targeted fixes, Storage buckets, or shared b9 objects.
- User data, messages, posts, follows, or account records.
