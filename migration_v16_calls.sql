-- WASL v16 — جداول المكالمات الصوتية والمرئية (WebRTC signaling)
-- آمن لإعادة التشغيل (idempotent). شغّله مرة واحدة من Supabase → SQL Editor.
-- الواجهة تستخدم: wasl_call_sessions, wasl_call_signals, wasl_is_blocked(p_other)

create table if not exists public.wasl_call_sessions (
  id              uuid primary key default gen_random_uuid(),
  conversation_id uuid,
  caller_id       uuid not null references auth.users(id) on delete cascade,
  callee_id       uuid not null references auth.users(id) on delete cascade,
  call_type       text not null check (call_type in ('audio','video')),
  status          text not null default 'ringing'
                  check (status in ('ringing','accepted','rejected','ended','missed','cancelled')),
  created_at      timestamptz not null default now(),
  answered_at     timestamptz,
  ended_at        timestamptz,
  constraint wasl_call_not_self check (caller_id <> callee_id)
);
create index if not exists wasl_call_sessions_callee_idx on public.wasl_call_sessions (callee_id, created_at desc);
create index if not exists wasl_call_sessions_caller_idx on public.wasl_call_sessions (caller_id, created_at desc);

create table if not exists public.wasl_call_signals (
  id          bigint generated always as identity primary key,
  call_id     uuid not null references public.wasl_call_sessions(id) on delete cascade,
  sender_id   uuid not null references auth.users(id) on delete cascade,
  signal_type text not null check (signal_type in ('offer','answer','ice','hangup','state')),
  payload     jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now()
);
create index if not exists wasl_call_signals_call_idx on public.wasl_call_signals (call_id, created_at);

-- دالة الحظر (لا تُستبدل إن كانت موجودة مسبقاً في قاعدتك)
do $$
begin
  if not exists (select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
                 where n.nspname='public' and p.proname='wasl_is_blocked') then
    execute $f$
      create function public.wasl_is_blocked(p_other uuid) returns boolean
      language plpgsql stable security definer set search_path = ''
      as $body$
      begin
        return exists (
          select 1 from public.wasl_user_blocks b
          where (b.user_id = auth.uid() and b.blocked_user_id = p_other)
             or (b.user_id = p_other and b.blocked_user_id = auth.uid())
        );
      end $body$;
    $f$;
    execute 'revoke all on function public.wasl_is_blocked(uuid) from public, anon';
    execute 'grant execute on function public.wasl_is_blocked(uuid) to authenticated';
  end if;
end $$;

alter table public.wasl_call_sessions enable row level security;
alter table public.wasl_call_signals  enable row level security;

drop policy if exists wasl_call_sessions_select on public.wasl_call_sessions;
create policy wasl_call_sessions_select on public.wasl_call_sessions
  for select to authenticated using (auth.uid() in (caller_id, callee_id));

drop policy if exists wasl_call_sessions_insert on public.wasl_call_sessions;
create policy wasl_call_sessions_insert on public.wasl_call_sessions
  for insert to authenticated
  with check (caller_id = auth.uid() and status = 'ringing' and not public.wasl_is_blocked(callee_id));

drop policy if exists wasl_call_sessions_update on public.wasl_call_sessions;
create policy wasl_call_sessions_update on public.wasl_call_sessions
  for update to authenticated
  using (auth.uid() in (caller_id, callee_id))
  with check (auth.uid() in (caller_id, callee_id));

drop policy if exists wasl_call_signals_select on public.wasl_call_signals;
create policy wasl_call_signals_select on public.wasl_call_signals
  for select to authenticated
  using (exists (select 1 from public.wasl_call_sessions s
                 where s.id = call_id and auth.uid() in (s.caller_id, s.callee_id)));

drop policy if exists wasl_call_signals_insert on public.wasl_call_signals;
create policy wasl_call_signals_insert on public.wasl_call_signals
  for insert to authenticated
  with check (sender_id = auth.uid()
              and exists (select 1 from public.wasl_call_sessions s
                          where s.id = call_id and auth.uid() in (s.caller_id, s.callee_id)));

grant select, insert, update on public.wasl_call_sessions to authenticated;
grant select, insert on public.wasl_call_signals to authenticated;

-- Realtime: لازم الجدولين يكونون ضمن publication وإلا ما يوصل الرنين ولا الإشارات
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='wasl_call_sessions') then
    execute 'alter publication supabase_realtime add table public.wasl_call_sessions';
  end if;
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='wasl_call_signals') then
    execute 'alter publication supabase_realtime add table public.wasl_call_signals';
  end if;
end $$;
