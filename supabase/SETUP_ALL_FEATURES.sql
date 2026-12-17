-- NEXORA ADVANCED FEATURES DATABASE SETUP
-- Run this entire file once in Supabase Dashboard > SQL Editor > New query.
-- It provisions message reactions, private voice/media storage, call signaling,
-- public broadcast channels, and server-managed push subscriptions.
-- This aggregate includes the individual migration files in dependency order.
-- Keep the individual files under supabase/migrations for source history.



-- ============================================================
-- supabase/migrations/20261217_message_reactions.sql
-- ============================================================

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



-- ============================================================
-- supabase/migrations/20261217_voice_messages.sql
-- ============================================================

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



-- ============================================================
-- supabase/migrations/20261217_private_call_signaling.sql
-- ============================================================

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

-- ============================================================
-- supabase/migrations/20261217_public_channels.sql
-- ============================================================

-- NEXORA public/private broadcast channels.
-- Apply in Supabase SQL Editor before creating or joining channels.

alter table public.conversations
  add column if not exists description text,
  add column if not exists is_public boolean not null default false,
  add column if not exists channel_username text;

do $
declare
  type_attnum smallint;
  check_constraint record;
begin
  select attnum into type_attnum
  from pg_attribute
  where attrelid = 'public.conversations'::regclass
    and attname = 'type'
    and not attisdropped;

  for check_constraint in
    select conname
    from pg_constraint
    where conrelid = 'public.conversations'::regclass
      and contype = 'c'
      and type_attnum = any(conkey)
  loop
    execute format('alter table public.conversations drop constraint %I', check_constraint.conname);
  end loop;
end
$;

alter table public.conversations
  add constraint conversations_type_check
  check (type in ('direct','group','channel'));

alter table public.conversations
  drop constraint if exists conversations_channel_username_check;

alter table public.conversations
  add constraint conversations_channel_username_check
  check (channel_username is null or channel_username ~ '^[a-z0-9_]{3,30}$');

create unique index if not exists conversations_channel_username_unique
  on public.conversations (lower(channel_username))
  where channel_username is not null;

drop policy if exists "NEXORA authenticated users discover public channels" on public.conversations;
create policy "NEXORA authenticated users discover public channels"
on public.conversations for select to authenticated
using (type = 'channel' and is_public = true);

drop policy if exists "NEXORA users join public channels" on public.conversation_participants;
create policy "NEXORA users join public channels"
on public.conversation_participants for insert to authenticated
with check (
  user_id = auth.uid()
  and exists (
    select 1
    from public.conversations c
    where c.id = conversation_id
      and c.type = 'channel'
      and c.is_public = true
  )
);

-- Replace message INSERT policies so subscribers cannot publish into channels.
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

create policy "NEXORA conversation members send; channel owners publish"
on public.messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and exists (
    select 1
    from public.conversation_participants cp
    join public.conversations c on c.id = cp.conversation_id
    where cp.conversation_id = messages.conversation_id
      and cp.user_id = auth.uid()
      and (c.type <> 'channel' or c.created_by = auth.uid())
      and (
        c.type <> 'direct'
        or not exists (
          select 1
          from public.conversation_participants other_member
          join public.user_blocks b
            on (b.blocker_id = auth.uid() and b.blocked_id = other_member.user_id)
            or (b.blocker_id = other_member.user_id and b.blocked_id = auth.uid())
          where other_member.conversation_id = cp.conversation_id
            and other_member.user_id <> auth.uid()
        )
      )
  )
);



-- ============================================================
-- supabase/migrations/20261217_push_notifications.sql
-- ============================================================

-- Push endpoints and keys are only accessed by the server using the Supabase service-role key.
-- Keep this table inaccessible through the browser's anon/authenticated database API.

create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  endpoint text not null unique,
  subscription jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists push_subscriptions_user_id_idx
  on public.push_subscriptions(user_id);

alter table public.push_subscriptions enable row level security;

-- Each recipient may receive at most one push for a given message.
-- This table is written only by the server using the service-role key.
create table if not exists public.push_delivery_claims (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  claimed_at timestamptz not null default now(),
  primary key (message_id, user_id)
);

alter table public.push_delivery_claims enable row level security;
revoke all on public.push_delivery_claims from public, anon, authenticated;
grant select, insert on public.push_delivery_claims to service_role;



-- ============================================================
-- supabase/migrations/20261217_media_attachments.sql
-- ============================================================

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



-- ============================================================
-- supabase/migrations/20261217_contacts_requests.sql
-- ============================================================

-- NEXORA contacts and friend requests.
-- This uses dedicated namespaced tables so it does not overwrite legacy friend tables.
create table if not exists public.nexora_contact_requests (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users(id) on delete cascade,
  receiver_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','rejected')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  constraint nexora_contact_requests_not_self check (sender_id <> receiver_id)
);

create unique index if not exists nexora_contact_requests_pending_pair
  on public.nexora_contact_requests(sender_id, receiver_id)
  where status = 'pending';
create index if not exists nexora_contact_requests_inbox
  on public.nexora_contact_requests(receiver_id, status, created_at desc);

create table if not exists public.nexora_contacts (
  user_a uuid not null references auth.users(id) on delete cascade,
  user_b uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_a, user_b),
  constraint nexora_contacts_sorted_pair check (user_a < user_b)
);
create index if not exists nexora_contacts_user_b on public.nexora_contacts(user_b);

alter table public.nexora_contact_requests enable row level security;
alter table public.nexora_contacts enable row level security;

drop policy if exists "NEXORA participants read own contact requests" on public.nexora_contact_requests;
create policy "NEXORA participants read own contact requests"
on public.nexora_contact_requests for select to authenticated
using (sender_id = auth.uid() or receiver_id = auth.uid());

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

drop policy if exists "NEXORA users read own contacts" on public.nexora_contacts;
create policy "NEXORA users read own contacts"
on public.nexora_contacts for select to authenticated
using (user_a = auth.uid() or user_b = auth.uid());

create or replace function public.respond_nexora_contact_request(p_request_id uuid, p_decision text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  request_row public.nexora_contact_requests%rowtype;
  low_id uuid;
  high_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if p_decision not in ('accepted','rejected') then
    raise exception 'Invalid decision';
  end if;

  select * into request_row
  from public.nexora_contact_requests
  where id = p_request_id
  for update;

  if not found then raise exception 'Request not found'; end if;
  if request_row.receiver_id <> auth.uid() then raise exception 'Only the recipient can respond'; end if;
  if request_row.status <> 'pending' then raise exception 'Request is no longer pending'; end if;

  update public.nexora_contact_requests
  set status = p_decision, responded_at = now()
  where id = p_request_id;

  if p_decision = 'accepted' then
    low_id := least(request_row.sender_id, request_row.receiver_id);
    high_id := greatest(request_row.sender_id, request_row.receiver_id);
    insert into public.nexora_contacts(user_a,user_b)
    values (low_id, high_id)
    on conflict (user_a,user_b) do nothing;
    return 'accepted';
  end if;
  return 'rejected';
end;
$$;

revoke all on function public.respond_nexora_contact_request(uuid,text) from public;
grant execute on function public.respond_nexora_contact_request(uuid,text) to authenticated;





-- ============================================================
-- supabase/migrations/20261217_group_management.sql
-- ============================================================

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

-- ============================================================
-- supabase/migrations/20261217_block_enforcement.sql
-- ============================================================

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



-- ============================================================
-- supabase/migrations/20261217_message_pins.sql
-- ============================================================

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



-- ============================================================
-- supabase/migrations/20261217_message_integrity.sql
-- ============================================================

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
