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
