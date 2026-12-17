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
