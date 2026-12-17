-- NEXORA group/channel membership management.
-- Users may leave conversations; owners may remove other members/subscribers.
drop policy if exists "NEXORA users leave conversations and owners remove members" on public.conversation_participants;
create policy "NEXORA users leave conversations and owners remove members"
on public.conversation_participants for delete to authenticated
using (
  (
    user_id = auth.uid()
    and not exists (
      select 1 from public.conversations c
      where c.id = conversation_participants.conversation_id
        and c.created_by = auth.uid()
        and c.type in ('group','channel')
    )
  )
  or
  (
    user_id <> auth.uid()
    and exists (
      select 1 from public.conversations c
      where c.id = conversation_participants.conversation_id
        and c.created_by = auth.uid()
        and c.type in ('group','channel')
    )
  )
);
