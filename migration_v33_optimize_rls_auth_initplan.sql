-- Optimize auth helper evaluation in selected WASL RLS policies.
do $$
declare
  r record;
  v_roles text;
  v_command text;
  v_using text;
  v_check text;
  v_sql text;
begin
  for r in
    select p.polname,p.polrelid,p.polcmd,p.polpermissive,p.polroles,
           pg_get_expr(p.polqual,p.polrelid) as using_expr,
           pg_get_expr(p.polwithcheck,p.polrelid) as check_expr
    from pg_policy p
    join pg_class c on c.oid=p.polrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public'
      and c.relname like 'wasl_%'
      and p.polname = any(array[
        'wasl_contacts_read_related',
        'wasl_instants_read',
        'wasl_message_reads_read',
        'wasl_notifications_select_own',
        'wasl_notifications_update_own',
        'wasl_post_comment_likes_delete_own',
        'wasl_post_comment_likes_insert_own',
        'wasl_post_comment_likes_read_authenticated',
        'wasl_post_comments_read_authenticated',
        'wasl_post_likes_read_authenticated',
        'wasl_posts_read_authenticated',
        'wasl_public_profiles_read',
        'wasl_receipt_access_insert',
        'wasl_receipt_access_select',
        'wasl_verification_requests_insert',
        'wasl_xp_ledger_owner_or_staff_read',
        'wasl_xp_stats_authenticated_read'
      ])
  loop
    select string_agg(
      case when x.role_oid=0 then 'PUBLIC' else quote_ident(pr.rolname) end,
      ', ' order by x.role_oid
    )
    into v_roles
    from unnest(r.polroles) as x(role_oid)
    left join pg_roles pr on pr.oid=x.role_oid;

    v_command := case r.polcmd
      when '*' then 'ALL'
      when 'r' then 'SELECT'
      when 'a' then 'INSERT'
      when 'w' then 'UPDATE'
      when 'd' then 'DELETE'
    end;
    v_using := case when r.using_expr is null then null
      else replace(replace(r.using_expr,'auth.uid()','(select auth.uid())'),'auth.jwt()','(select auth.jwt())') end;
    v_check := case when r.check_expr is null then null
      else replace(replace(r.check_expr,'auth.uid()','(select auth.uid())'),'auth.jwt()','(select auth.jwt())') end;

    execute format('drop policy %I on %s',r.polname,r.polrelid::regclass);
    v_sql := format('create policy %I on %s as %s for %s to %s',
      r.polname,r.polrelid::regclass,
      case when r.polpermissive then 'permissive' else 'restrictive' end,
      v_command,v_roles);
    if v_using is not null then v_sql := v_sql || format(' using (%s)',v_using); end if;
    if v_check is not null then v_sql := v_sql || format(' with check (%s)',v_check); end if;
    execute v_sql;
  end loop;
end $$;
