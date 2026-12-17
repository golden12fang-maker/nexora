-- NEXORA voice messages: private object storage + conversation-scoped access.
-- Apply this migration in the Supabase SQL Editor before using voice messages.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'nexora-media',
  'nexora-media',
  false,
  20971520,
  array['audio/webm','audio/mp4','audio/ogg','audio/mpeg','audio/wav','audio/x-wav']
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- Permit the voice message value while preserving common future attachment kinds.
do $
declare
  message_type_attnum smallint;
  check_constraint record;
begin
  select attnum into message_type_attnum
  from pg_attribute
  where attrelid = 'public.messages'::regclass
    and attname = 'message_type'
    and not attisdropped;

  for check_constraint in
    select conname
    from pg_constraint
    where conrelid = 'public.messages'::regclass
      and contype = 'c'
      and message_type_attnum = any(conkey)
  loop
    execute format('alter table public.messages drop constraint %I', check_constraint.conname);
  end loop;
end
$;

alter table public.messages
  add constraint messages_message_type_check
  check (message_type in ('text','voice','image','video','file'));

drop policy if exists "NEXORA members upload voice media" on storage.objects;
create policy "NEXORA members upload voice media"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'nexora-media'
  and (storage.foldername(name))[2] = auth.uid()::text
  and exists (
    select 1
    from public.conversation_participants cp
    where cp.user_id = auth.uid()
      and cp.conversation_id::text = (storage.foldername(name))[1]
  )
);

drop policy if exists "NEXORA conversation members read voice media" on storage.objects;
create policy "NEXORA conversation members read voice media"
on storage.objects for select to authenticated
using (
  bucket_id = 'nexora-media'
  and exists (
    select 1
    from public.conversation_participants cp
    where cp.user_id = auth.uid()
      and cp.conversation_id::text = (storage.foldername(name))[1]
  )
);
