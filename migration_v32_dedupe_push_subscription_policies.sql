-- Remove duplicate owner-only policies on push subscriptions.
drop policy if exists wasl_push_subscriptions_delete_own on public.wasl_push_subscriptions;
drop policy if exists wasl_push_subscriptions_insert_own on public.wasl_push_subscriptions;
drop policy if exists wasl_push_subscriptions_select_own on public.wasl_push_subscriptions;
drop policy if exists wasl_push_subscriptions_update_own on public.wasl_push_subscriptions;
