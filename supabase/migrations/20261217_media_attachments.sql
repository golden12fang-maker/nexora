-- Expand the private NEXORA media bucket for image, video and document attachments.
-- Run after 20261217_voice_messages.sql.

update storage.buckets
set public = false,
    file_size_limit = 20971520,
    allowed_mime_types = array[
      'audio/webm','audio/mp4','audio/ogg','audio/mpeg','audio/wav','audio/x-wav',
      'image/jpeg','image/png','image/webp',
      'video/mp4','video/webm',
      'application/pdf','application/zip','text/plain'
    ]
where id = 'nexora-media';

drop policy if exists "NEXORA users delete their own conversation media" on storage.objects;
create policy "NEXORA users delete their own conversation media"
on storage.objects for delete to authenticated
using (
  bucket_id = 'nexora-media'
  and (storage.foldername(name))[2] = auth.uid()::text
  and exists (
    select 1
    from public.conversation_participants cp
    where cp.user_id = auth.uid()
      and cp.conversation_id::text = (storage.foldername(name))[1]
  )
);
