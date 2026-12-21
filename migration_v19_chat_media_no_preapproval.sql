-- WASL V19: share chat media immediately without staff pre-approval.
-- Text matching configured moderation terms remains in the moderation queue.
-- Story moderation is intentionally unchanged.
create or replace function public.wasl_scan_message_for_moderation()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_terms text[];
begin
  if tg_op = 'UPDATE'
     and new.moderation_status is distinct from old.moderation_status
     and coalesce(public.wasl_staff_role(), '') not in ('super_admin','admin','moderator') then
    raise exception 'moderation status is staff-managed';
  end if;

  if tg_op = 'INSERT'
     or new.body is distinct from old.body
     or new.kind is distinct from old.kind
     or new.media_mime is distinct from old.media_mime then

    select coalesce(array_agg(t.term), '{}')
      into v_terms
    from public.wasl_moderation_terms t
    where t.active
      and position(
        public.wasl_normalize_moderation_text(t.term)
        in public.wasl_normalize_moderation_text(coalesce(new.body, ''))
      ) > 0;

    -- Chat media (images, video, audio and ordinary files) is shared immediately.
    -- Only text matching an administrator-configured blocked term enters review.
    if cardinality(v_terms) > 0 then
      new.moderation_status := 'pending';
      insert into public.wasl_moderation_queue
        (content_type, content_id, sender_id, conversation_id, reason, matched_terms)
      values
        ('message', new.id, new.sender_id, new.conversation_id, 'blocked_term', v_terms)
      on conflict (content_type, content_id) do update
        set reason = excluded.reason,
            matched_terms = excluded.matched_terms,
            status = 'pending',
            reviewed_at = null,
            reviewed_by = null,
            admin_note = null;
    end if;
  end if;

  return new;
end;
$function$;
