-- NEXORA conversation-level pinned messages and realtime sync.
create table if not exists public.message_pins (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  message_id uuid not null references public.messages(id) on delete cascade,
  pinned_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (conversation_id, message_id)
);

create index if not exists message_pins_conversation_created_idx
  on public.message_pins(conversation_id, created_at desc);

alter table public.message_pins enable row level security;

drop policy if exists "NEXORA members read pinned messages" on public.message_pins;
create policy "NEXORA members read pinned messages"
on public.message_pins for select to authenticated
using (
  exists (
    select 1 from public.conversation_participants cp
    where cp.conversation_id = message_pins.conversation_id
      and cp.user_id = auth.uid()
  )
);

drop policy if exists "NEXORA members pin messages in their conversations" on public.message_pins;
create policy "NEXORA members pin messages in their conversations"
on public.message_pins for insert to authenticated
with check (
  pinned_by = auth.uid()
  and exists (
    select 1 from public.conversation_participants cp
    join public.messages m on m.conversation_id = cp.conversation_id
    where cp.conversation_id = message_pins.conversation_id
      and cp.user_id = auth.uid()
      and m.id = message_pins.message_id
  )
);

drop policy if exists "NEXORA members unpin messages" on public.message_pins;
create policy "NEXORA members unpin messages"
on public.message_pins for delete to authenticated
using (
  exists (
    select 1 from public.conversation_participants cp
    where cp.conversation_id = message_pins.conversation_id
      and cp.user_id = auth.uid()
  )
);

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'message_pins'
  ) then
    execute 'alter publication supabase_realtime add table public.message_pins';
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'message_reactions'
  ) then
    execute 'alter publication supabase_realtime add table public.message_reactions';
  end if;
end
$$;
