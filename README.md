# NEXORA

NEXORA is a responsive, installable real-time messaging web app built with Next.js, React, TypeScript, Supabase, and Vercel.

## Features in the application

- Email/password sign-up, sign-in, sign-out, and password recovery.
- Editable profiles, username search, friend requests, contacts, and blocking.
- Direct chats, groups, and public/private broadcast channels.
- Realtime message delivery, presence, typing indicators, unread counts, and read receipts.
- Replies, message editing and deletion, in-chat search, reactions, and pinned messages.
- Private Storage uploads for photos, videos, documents, and voice messages.
- One-to-one audio/video calling with WebRTC.
- Installable PWA and optional browser push notifications.
- Optional passphrase-based encryption for text messages.

These features depend on the Supabase schema, policies, Storage, Realtime, and Vercel configuration below. A feature appearing in the UI does not mean its external service has already been configured or tested.

## Stack

- Next.js 15 / React 19 / TypeScript
- Supabase Auth, PostgreSQL, Storage, and Realtime
- Vercel hosting and GitHub-connected deployments
- Web Push (web-push) and browser Service Worker

## Local development

1. Install Node.js 26.x (or another Vercel-supported version) and run npm install.
2. Create .env.local with these public client values:

   NEXT_PUBLIC_SUPABASE_URL=https://YOUR_PROJECT.supabase.co
   NEXT_PUBLIC_SUPABASE_ANON_KEY=YOUR_PUBLISHABLE_OR_ANON_KEY

3. Run npm run dev.
4. Run npm run build before deploying.

Never put a Supabase service-role key in a NEXT_PUBLIC_* variable or browser code.

## Supabase setup

The SQL in supabase/SETUP_ALL_FEATURES.sql is an additive feature setup; it is not a replacement for the original base schema. The Supabase project must already contain the application's base profiles, conversations, conversation_participants, messages, and user_blocks tables with the columns used by the app.

1. Confirm that the base schema and its existing Row Level Security policies are correct.
2. Open Supabase Dashboard → SQL Editor and run supabase/SETUP_ALL_FEATURES.sql once.
3. Confirm that the nexora-media bucket exists and is private, that messages, message_reactions, and message_pins are in the supabase_realtime publication, and that private Realtime channel authorization is enabled.
4. In Supabase Authentication, configure the site's production URL and allowed redirect URLs for sign-in and password recovery.
5. Configure a custom SMTP provider before public signup; the built-in Supabase email sender is rate-limited.

The individual files in supabase/migrations/ are retained for source history and targeted review. The one-shot setup file is the convenience path for applying the feature SQL. Do not assume a migration has been applied just because it is committed to GitHub: verify it in the Supabase SQL Editor/database.

## Vercel environment variables

Required in Production, Preview, and Development:

- NEXT_PUBLIC_SUPABASE_URL
- NEXT_PUBLIC_SUPABASE_ANON_KEY

Optional push-notification configuration (push will remain unavailable until all are configured and the push SQL has been applied):

- NEXT_PUBLIC_VAPID_PUBLIC_KEY — browser-safe VAPID public key.
- VAPID_PUBLIC_KEY — server-side VAPID public key.
- VAPID_PRIVATE_KEY — secret VAPID private key.
- VAPID_SUBJECT — a valid mailto: address or HTTPS contact URL.
- SUPABASE_SERVICE_ROLE_KEY — secret server-only Supabase key.

Never expose VAPID_PRIVATE_KEY or SUPABASE_SERVICE_ROLE_KEY to client code or a NEXT_PUBLIC_* variable. Follow PUSH_NOTIFICATIONS_SETUP.md to generate and configure VAPID keys. Redeploy after changing Vercel environment variables.

## Security and feature limitations

- Text encryption is a passphrase-derived client-side encryption option. It does not provide a complete audited end-to-end encryption system: key exchange, identity verification, secure group-key management, and encryption for media/metadata are not implemented. Do not use it as the sole protection for highly sensitive communications.
- Calls use WebRTC with a public STUN server. A TURN relay is not configured, so some restrictive networks may fail to connect.
- Push notifications use generic message text; delivery requires the optional server environment variables and the Supabase push migration.
- Real-time behavior, calls, push delivery, and RLS should be tested with at least two independent accounts and devices before public launch.

## Deployment

The GitHub main branch is connected to the Vercel project. A successful Git commit is not proof of a successful deployment: confirm that Vercel reports the commit as READY and test the public production domain in a signed-out browser.
