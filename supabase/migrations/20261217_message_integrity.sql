-- NEXORA message edit/delete retention hardening.
-- Messages remain soft-deleted for clients to show a deleted placeholder.
alter table public.messages
  add column if not exists deleted_at timestamptz,
  add column if not exists updated_at timestamptz,
  add column if not exists reply_to_id uuid references public.messages(id) on delete set null;

create index if not exists nexora_messages_conversation_created
  on public.messages(conversation_id, created_at desc);

create or replace function public.nexora_guard_message_update()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is null or old.sender_id <> auth.uid() then
    raise exception 'Only the message sender can edit or delete this message';
  end if;
  if old.deleted_at is not null then
    raise exception 'Deleted messages cannot be edited';
  end if;
  if new.id is distinct from old.id
    or new.conversation_id is distinct from old.conversation_id
    or new.sender_id is distinct from old.sender_id
    or new.created_at is distinct from old.created_at
    or new.message_type is distinct from old.message_type
    or new.reply_to_id is distinct from old.reply_to_id then
    raise exception 'Only message content and edit/delete metadata may be changed';
  end if;
  if new.deleted_at is not null then
    new.body := 'This message was deleted.';
  end if;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists nexora_guard_message_update on public.messages;
create trigger nexora_guard_message_update
before update on public.messages
for each row execute function public.nexora_guard_message_update();
