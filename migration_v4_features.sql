-- WASL V4 (unprefixed schema, run after v3): groups + pin/archive/mute. Safe to re-run.
begin;
alter table members add column if not exists pinned boolean not null default false;
alter table members add column if not exists archived boolean not null default false;
create or replace function create_group(title text, usernames text[]) returns uuid
language plpgsql security definer set search_path=public as $$
declare cid uuid;
begin
  if auth.uid() is null or is_sanctioned(auth.uid()) or not exists(select 1 from profiles where id=auth.uid()) then raise exception 'forbidden'; end if;
  if coalesce(char_length(trim(title)),0) not between 1 and 60 or coalesce(cardinality(usernames),0) not between 1 and 100 then raise exception 'invalid group'; end if;
  insert into conversations(is_group,name,created_by) values (true,trim(title),auth.uid()) returning id into cid;
  insert into members(conversation_id,user_id,role) values (cid,auth.uid(),'admin');
  insert into members(conversation_id,user_id) select cid,id from profiles where username = any(usernames) and id <> auth.uid();
  return cid;
end $$;
create or replace function set_chat_pref(cid uuid, pref text, val boolean) returns void
language plpgsql security definer set search_path=public as $$
begin
  update members set pinned = case when pref='pinned' then val else pinned end,
    archived = case when pref='archived' then val else archived end,
    muted = case when pref='muted' then val else muted end
  where conversation_id=cid and user_id=auth.uid();
end $$;
revoke all on function create_group(text,text[]), set_chat_pref(uuid,text,boolean) from public, anon;
grant execute on function create_group(text,text[]), set_chat_pref(uuid,text,boolean) to authenticated;
commit;
