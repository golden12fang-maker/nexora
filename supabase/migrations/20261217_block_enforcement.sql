-- NEXORA server-enforced blocking for direct messages, contact requests, and calls.
-- This complements the client UI; it prevents bypassing blocks via direct API calls.

do $$
declare
  insert_policy record;
begin
  for insert_policy in
    select policyname
    from pg_policies
    where schemaname = 'public'
      and tablename = 'messages'
      and cmd = 'INSERT'
  loop
    execute format('drop policy %I on public.messages', insert_policy.policyname);
  end loop;
end
$$;

create policy "NEXORA members send and blocked direct chats are denied"
on public.messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and exists (
    select 1
    from public.conversation_participants own_member
    join public.conversations c on c.id = own_member.conversation_id
    where own_member.conversation_id = messages.conversation_id
      and own_member.user_id = auth.uid()
      and (c.type <> 'channel' or c.created_by = auth.uid())
      and (
        c.type <> 'direct'
        or not exists (
          select 1
          from public.conversation_participants other_member
          join public.user_blocks b
            on (b.blocker_id = auth.uid() and b.blocked_id = other_member.user_id)
            or (b.blocker_id = other_member.user_id and b.blocked_id = auth.uid())
          where other_member.conversation_id = messages.conversation_id
            and other_member.user_id <> auth.uid()
        )
      )
  )
);

drop policy if exists "NEXORA users send contact requests" on public.nexora_contact_requests;
create policy "NEXORA users send contact requests"
on public.nexora_contact_requests for insert to authenticated
with check (
  sender_id = auth.uid()
  and receiver_id <> auth.uid()
  and status = 'pending'
  and not exists (
    select 1
    from public.user_blocks b
    where (b.blocker_id = auth.uid() and b.blocked_id = receiver_id)
       or (b.blocker_id = receiver_id and b.blocked_id = auth.uid())
  )
  and not exists (
    select 1 from public.nexora_contacts f
    where f.user_a = least(auth.uid(), receiver_id)
      and f.user_b = greatest(auth.uid(), receiver_id)
  )
);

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
