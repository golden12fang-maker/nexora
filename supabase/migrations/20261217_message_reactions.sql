-- NEXORA advanced messaging foundation
-- Run this migration in Supabase SQL Editor before enabling reactions, media, calls, or channels.
create table if not exists public.message_reactions (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  emoji text not null check (emoji in ('❤️','😂','👍','😮','😢','🔥')),
  created_at timestamptz not null default now(),
  unique (message_id, user_id, emoji)
);
create index if not exists message_reactions_message_id_idx on public.message_reactions(message_id);
alter table public.message_reactions enable row level security;
drop policy if exists "Members can read message reactions" on public.message_reactions;
create policy "Members can read message reactions" on public.message_reactions for select to authenticated using (
  exists (select 1 from public.messages m join public.conversation_participants cp on cp.conversation_id=m.conversation_id where m.id=message_id and cp.user_id=auth.uid())
);
drop policy if exists "Users can add own reactions to member messages" on public.message_reactions;
create policy "Users can add own reactions to member messages" on public.message_reactions for insert to authenticated with check (
  user_id=auth.uid() and exists (select 1 from public.messages m join public.conversation_participants cp on cp.conversation_id=m.conversation_id where m.id=message_id and cp.user_id=auth.uid())
);
drop policy if exists "Users can remove own reactions" on public.message_reactions;
create policy "Users can remove own reactions" on public.message_reactions for delete to authenticated using (user_id=auth.uid());
