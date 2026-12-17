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

create or replace function public.transfer_nexora_conversation_owner(p_conversation_id uuid,p_new_owner_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  conversation_row public.conversations%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into conversation_row
  from public.conversations
  where id = p_conversation_id
  for update;
  if not found then raise exception 'Conversation not found'; end if;
  if conversation_row.created_by <> auth.uid() then raise exception 'Only the current owner can transfer ownership'; end if;
  if conversation_row.type not in ('group','channel') then raise exception 'Ownership can only be transferred for groups or channels'; end if;
  if p_new_owner_id = auth.uid() then raise exception 'You are already the owner'; end if;
  if not exists (
    select 1 from public.conversation_participants cp
    where cp.conversation_id = p_conversation_id
      and cp.user_id = p_new_owner_id
  ) then raise exception 'The new owner must already be a member'; end if;

  update public.conversations
  set created_by = p_new_owner_id,
      updated_at = now()
  where id = p_conversation_id;
end;
$$;

revoke all on function public.transfer_nexora_conversation_owner(uuid,uuid) from public;
grant execute on function public.transfer_nexora_conversation_owner(uuid,uuid) to authenticated;
