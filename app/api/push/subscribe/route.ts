import { createClient } from "@supabase/supabase-js";

export const runtime = "nodejs";

function respond(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

async function getContext(request: Request) {
  const authorization = request.headers.get("authorization") ?? "";
  const token = authorization.startsWith("Bearer ") ? authorization.slice(7) : "";
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!token || !url || !serviceKey) return null;

  const supabase = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await supabase.auth.getUser(token);
  if (error || !data.user) return null;
  return { supabase, user: data.user };
}

export async function POST(request: Request) {
  const context = await getContext(request);
  if (!context) return respond({ error: "Unauthorized or server credentials are missing." }, 401);

  let body: { endpoint?: string; keys?: { p256dh?: string; auth?: string } };
  try {
    body = await request.json();
  } catch {
    return respond({ error: "Invalid JSON." }, 400);
  }
  if (
    typeof body.endpoint !== "string" ||
    !body.endpoint.startsWith("https://") ||
    typeof body.keys?.p256dh !== "string" ||
    typeof body.keys?.auth !== "string"
  ) {
    return respond({ error: "Invalid push subscription." }, 400);
  }

  const existing = await context.supabase.from("push_subscriptions").select("user_id").eq("endpoint", body.endpoint).maybeSingle();
  if (existing.error) return respond({ error: existing.error.message }, 500);
  if (existing.data && existing.data.user_id !== context.user.id) return respond({ error: "This push endpoint is already registered to another account." }, 409);

  const { error } = await context.supabase.from("push_subscriptions").upsert(
    {
      user_id: context.user.id,
      endpoint: body.endpoint,
      subscription: body,
      updated_at: new Date().toISOString(),
    },
    { onConflict: "endpoint" },
  );
  if (error) return respond({ error: error.message }, 500);
  return respond({ ok: true });
}

export async function DELETE(request: Request) {
  const context = await getContext(request);
  if (!context) return respond({ error: "Unauthorized or server credentials are missing." }, 401);

  let body: { endpoint?: string };
  try {
    body = await request.json();
  } catch {
    return respond({ error: "Invalid JSON." }, 400);
  }
  if (typeof body.endpoint !== "string" || !body.endpoint.startsWith("https://")) {
    return respond({ error: "Invalid endpoint." }, 400);
  }

  const { error } = await context.supabase
    .from("push_subscriptions")
    .delete()
    .eq("user_id", context.user.id)
    .eq("endpoint", body.endpoint);
  if (error) return respond({ error: error.message }, 500);
  return respond({ ok: true });
}
