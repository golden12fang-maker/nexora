# NEXORA

A mobile-friendly messaging application inspired by Telegram, built with Next.js and Supabase.

## Stack
- Next.js 15 / React 19
- Supabase Auth and PostgreSQL
- Vercel hosting

## Run locally
1. Install dependencies: `npm install`
2. Create `.env.local` with:
   ```
   NEXT_PUBLIC_SUPABASE_URL=your_supabase_project_url
   NEXT_PUBLIC_SUPABASE_ANON_KEY=your_supabase_anon_or_publishable_key
   ```
3. Start the app: `npm run dev`

## Supabase setup
The browser client uses the public project URL and anon/publishable key. Never put a Supabase service-role key in a `NEXT_PUBLIC_` variable or in browser code.

Authentication currently supports email/password sign-up and sign-in. The messaging workspace is the next implementation milestone; database tables and Row Level Security policies must be verified before enabling message reads and writes.

## Deployment
Connect this repository to a Vercel project and add the two public Supabase environment variables for Preview and Production.
