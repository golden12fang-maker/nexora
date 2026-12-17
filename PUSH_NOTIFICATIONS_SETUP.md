# NEXORA push notifications setup

The app includes the browser service worker and authenticated server endpoints. Complete these setup steps before enabling notifications.

## 1. Apply the database migration

Run `supabase/migrations/20261217_push_notifications.sql` in the Supabase SQL Editor. The subscriptions table has row-level security enabled and no browser-facing policies; the server accesses it with the service-role key only.

## 2. Generate VAPID keys

After installing the app dependencies, run:

```bash
npx web-push generate-vapid-keys
```

Keep the private key secret. Never put it in a `NEXT_PUBLIC_*` variable or commit it to Git.

## 3. Add Vercel environment variables

Set the following variables for Production, Preview, and Development:

- `NEXT_PUBLIC_VAPID_PUBLIC_KEY` — VAPID public key; it is safe to expose to the browser.
- `VAPID_PUBLIC_KEY` — same public key, server-side.
- `VAPID_PRIVATE_KEY` — private key generated above; secret.
- `VAPID_SUBJECT` — a real `mailto:` contact address or HTTPS contact URL.
- `SUPABASE_SERVICE_ROLE_KEY` — the Supabase service-role key; secret and server-only.

The existing `NEXT_PUBLIC_SUPABASE_URL` remains required. After changing variables, redeploy the Vercel project.

## 4. Browser requirements

Notifications require HTTPS (Vercel provides this) and a browser with Service Worker, Push API, and Notification API support. The user must grant notification permission. Android Chrome and other supported browsers can receive notifications when the app is not open.

The sender intentionally sends a generic notification body rather than message text, so private chat content is not displayed on a locked screen.
