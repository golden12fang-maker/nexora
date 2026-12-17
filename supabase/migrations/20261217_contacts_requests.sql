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
