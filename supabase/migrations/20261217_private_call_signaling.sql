-- NEXORA one-to-one WebRTC signaling over private Supabase Realtime Broadcast.
-- Run in Supabase SQL Editor. Only participants in a direct conversation may
-- join its private signaling topic or publish/receive offer, answer and ICE data.

drop policy if exists "NEXORA direct-chat members subscribe to call signals" on realtime.messages;
create policy "NEXORA direct-chat members subscribe to call signals"
on realtime.messages for select to authenticated
using (
  exists (
    select 1
    from public.conversation_participants own_member
    join public.conversations c on c.id = own_member.conversation_id
    where own_member.user_id = auth.uid()
      and own_member.conversation_id::text = split_part(realtime.topic(), ':', 2)
      and c.type = 'direct'
      and not exists (
        select 1
        from public.conversation_participants other_member
        join public.user_blocks b
          on (b.blocker_id = auth.uid() and b.blocked_id = other_member.user_id)
          or (b.blocker_id = other_member.user_id and b.blocked_id = auth.uid())
        where other_member.conversation_id = own_member.conversation_id
          and other_member.user_id <> auth.uid()
      )
  )
);

drop policy if exists "NEXORA direct-chat members publish call signals" on realtime.messages;
create policy "NEXORA direct-chat members publish call signals"
on realtime.messages for insert to authenticated
with check (
  exists (
    select 1
    from public.conversation_participants own_member
    join public.conversations c on c.id = own_member.conversation_id
    where own_member.user_id = auth.uid()
      and own_member.conversation_id::text = split_part(realtime.topic(), ':', 2)
      and c.type = 'direct'
      and not exists (
        select 1
        from public.conversation_participants other_member
        join public.user_blocks b
          on (b.blocker_id = auth.uid() and b.blocked_id = other_member.user_id)
          or (b.blocker_id = other_member.user_id and b.blocked_id = auth.uid())
        where other_member.conversation_id = own_member.conversation_id
          and other_member.user_id <> auth.uid()
      )
  )
);
