# NEXORA

NEXORA is a mobile-friendly, real-time messaging app inspired by Telegram. It is built with Next.js, React, Supabase, and Vercel.

## Stack

- Next.js 15 / React 19 / TypeScript
- Supabase Auth, PostgreSQL, and Realtime
- Vercel hosting
- Progressive Web App manifest and launcher icon

## Implemented features

- Email/password sign-up and sign-in
- Password reset flow (requires Supabase email delivery to be configured)
- Editable display name, username, and profile bio
- Search for people by username
- Direct conversations and group creation
- Realtime message delivery
- Reply to messages
- Edit and delete your own messages
- Read receipts based on participant `last_read_at`
- Online presence using Supabase Realtime Presence
- Search messages loaded in the current chat
- Basic block/unblock controls
- Responsive mobile layout and installable app manifest

## Local development

1. Install dependencies: `npm install`
2. Create `.env.local` with:
   ```env
   NEXT_PUBLIC_SUPABASE_URL=your_supabase_project_url
   NEXT_PUBLIC_SUPABASE_ANON_KEY=your_supabase_anon_or_publishable_key
   ```
3. Start the app: `npm run dev`
4. Create a production build: `npm run build`

Never put a Supabase service-role key in a `NEXT_PUBLIC_` variable or browser code.

## Supabase requirements

The app expects the existing public tables:

- `profiles`
- `conversations`
- `conversation_participants`
- `messages`
- `user_blocks`

The app also uses the existing columns `messages.reply_to_id`, `messages.updated_at`, `conversation_participants.last_read_at`, and profile `bio`.

Row Level Security must remain enabled with policies that restrict reads and writes to authenticated users and conversation members. Realtime must be enabled for the `messages` table, and Realtime Presence must be available for online status.

Group creation uses `conversations.type = 'group'` and participant `role = 'member'`. Confirm those values are allowed by the database's check constraints before enabling group creation in a new Supabase project.

The block controls currently apply client-side restrictions and use the `user_blocks` table. For strong enforcement against modified clients, add server-side message policies that reject messages when either participant has blocked the other.

## Email delivery

Supabase's built-in email sender has strict rate limits. Configure a custom SMTP provider in Supabase Auth before inviting many users or running a public signup flow. Set the allowed redirect URL for password recovery to the deployed NEXORA origin.

## Deployment

Connect this GitHub repository to Vercel and configure these variables for the relevant environments:

- `NEXT_PUBLIC_SUPABASE_URL`
- `NEXT_PUBLIC_SUPABASE_ANON_KEY`

## Not implemented yet

File and media uploads, voice messages, audio/video calls, public channels, message reactions, push notifications, and end-to-end encryption still require additional backend and client work. Do not treat the current app as an end-to-end encrypted messenger.
