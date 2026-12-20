-- WASL V8: normalize Arabic moderation matching and inspect image/video MIME.
begin;
create or replace function public.wasl_normalize_moderation_text(p_text text)
returns text language sql immutable set search_path=public as $$
  select trim(regexp_replace(
    translate(lower(coalesce(p_text,'')), 'أإآٱىةـًٌٍَُِّْٰٓ', 'اااايه'),
    '[[:space:][:punct:]،؛؟!]+', ' ', 'g'
  ));
$$;
revoke all on function public.wasl_normalize_moderation_text(text) from public,anon,authenticated;
create or replace function public.wasl_scan_message_for_moderation()
returns trigger language plpgsql security definer set search_path=public as $$
declare v_terms text[]; v_reason text; v_is_media boolean;
begin
  if tg_op='UPDATE' and new.moderation_status is distinct from old.moderation_status
     and coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin','moderator') then
    raise exception 'moderation status is staff-managed';
  end if;
  if tg_op='INSERT' or new.body is distinct from old.body or new.kind is distinct from old.kind
     or new.media_mime is distinct from old.media_mime then
    select coalesce(array_agg(t.term),'{}') into v_terms
    from public.wasl_moderation_terms t
    where t.active and position(public.wasl_normalize_moderation_text(t.term)
      in public.wasl_normalize_moderation_text(coalesce(new.body,'')))>0;
    v_is_media := new.kind in ('image','video')
      or coalesce(new.media_mime,'') ilike 'image/%'
      or coalesce(new.media_mime,'') ilike 'video/%';
    v_reason:=concat_ws(',',case when cardinality(v_terms)>0 then 'blocked_term' end,
      case when v_is_media then 'media_review' end);
    if v_reason<>'' then
      new.moderation_status:='pending';
      insert into public.wasl_moderation_queue(content_type,content_id,sender_id,conversation_id,reason,matched_terms)
      values('message',new.id,new.sender_id,new.conversation_id,v_reason,v_terms)
      on conflict(content_type,content_id) do update
        set reason=excluded.reason,matched_terms=excluded.matched_terms,status='pending',
            reviewed_at=null,reviewed_by=null,admin_note=null;
    end if;
  end if;
  return new;
end; $$;
revoke all on function public.wasl_scan_message_for_moderation() from public,anon,authenticated;
create or replace function public.wasl_admin_add_moderation_term(p_term text,p_category text)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_id uuid; v_term text;
begin
  if auth.uid() is null or coalesce(public.wasl_staff_role(),'') not in ('super_admin','admin') then
    raise exception 'forbidden';
  end if;
  v_term:=lower(trim(coalesce(p_term,'')));
  if char_length(v_term) not between 2 and 80
     or char_length(public.wasl_normalize_moderation_text(v_term))<2 then
    raise exception 'invalid term';
  end if;
  if p_category not in ('profanity','harassment','political','religious','other') then
    raise exception 'invalid category';
  end if;
  insert into public.wasl_moderation_terms(term,category,created_by)
    values(v_term,p_category,auth.uid())
  on conflict(term) do update set category=excluded.category,active=true returning id into v_id;
  insert into public.wasl_audit_log(actor,action,target)
    values(auth.uid(),'add_moderation_term',jsonb_build_object('term',v_term,'category',p_category));
  return v_id;
end; $$;
revoke all on function public.wasl_admin_add_moderation_term(text,text) from public,anon;
grant execute on function public.wasl_admin_add_moderation_term(text,text) to authenticated;
commit;
