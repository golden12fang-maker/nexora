-- NEXORA one-to-one WebRTC signaling over private Supabase Realtime Broadcast.
-- Run in Supabase SQL Editor. Only participants in a direct conversation may
-- join its private signaling topic or publish/receive offer, answer and ICE data.

drop policy if exists "NEXORA direct-chat members subscribe to call signals" on realtime.messages;
create policy "NEXORA direct-chat members subscribe to call signals"
on realtime.messages for select to authenticated
using (
  exists (
    select 1
    from public.conversation_participants cp
    join public.conversations c on c.id = cp.conversation_id
    where cp.user_id = auth.uid()
      and c.type = 'direct'
      and cp.conversation_id::text = split_part(realtime.topic(), ':', 2)
  )
);

drop policy if exists "NEXORA direct-chat members publish call signals" on realtime.messages;
create policy "NEXORA direct-chat members publish call signals"
on realtime.messages for insert to authenticated
with check (
  exists (
    select 1
    from public.conversation_participants cp
    join public.conversations c on c.id = cp.conversation_id
    where cp.user_id = auth.uid()
      and c.type = 'direct'
      and cp.conversation_id::text = split_part(realtime.topic(), ':', 2)
  )
);
