import { createClient } from "@supabase/supabase-js";

export const runtime = "nodejs";

const webpush = require("web-push") as {
  setVapidDetails(subject: string, publicKey: string, privateKey: string): void;
  sendNotification(
    subscription: unknown,
    payload: string,
    options?: { TTL?: number; urgency?: string },
  ): Promise<unknown>;
};

function respond(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

export async function POST(request: Request) {
  const authorization = request.headers.get("authorization") ?? "";
  const token = authorization.startsWith("Bearer ") ? authorization.slice(7) : "";
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
  const vapidPublic = process.env.VAPID_PUBLIC_KEY;
  const vapidPrivate = process.env.VAPID_PRIVATE_KEY;
  const vapidSubject = process.env.VAPID_SUBJECT;

  if (!token || !url || !serviceKey) return respond({ error: "Unauthorized or server credentials are missing." }, 401);
  if (!vapidPublic || !vapidPrivate || !vapidSubject) {
    return respond({ error: "Push delivery is not configured on the server." }, 503);
  }

  let body: { conversationId?: string; messageId?: string };
  try {
    body = await request.json();
  } catch {
    return respond({ error: "Invalid JSON." }, 400);
  }
  const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
  if (!body.conversationId || !uuid.test(body.conversationId) || !body.messageId || !uuid.test(body.messageId)) {
    return respond({ error: "Invalid message reference." }, 400);
  }

  const supabase = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: authData, error: authError } = await supabase.auth.getUser(token);
  if (authError || !authData.user) return respond({ error: "Invalid session." }, 401);

  const { data: message, error: messageError } = await supabase
    .from("messages")
    .select("id,sender_id,message_type")
    .eq("id", body.messageId)
    .eq("conversation_id", body.conversationId)
    .maybeSingle();
  if (messageError || !message || message.sender_id !== authData.user.id) {
    return respond({ error: "Message not found or not owned by sender." }, 403);
  }

  const { data: membership } = await supabase
    .from("conversation_participants")
    .select("user_id")
    .eq("conversation_id", body.conversationId)
    .eq("user_id", authData.user.id)
    .maybeSingle();
  if (!membership) return respond({ error: "Not a conversation member." }, 403);

  const [{ data: members }, { data: conversation }] = await Promise.all([
    supabase.from("conversation_participants").select("user_id").eq("conversation_id", body.conversationId),
    supabase.from("conversations").select("title").eq("id", body.conversationId).maybeSingle(),
  ]);
  const recipients = [...new Set((members ?? []).map((row) => row.user_id))]
    .filter((id) => id !== authData.user.id);
  if (!recipients.length) return respond({ sent: 0 });

  const { data: subscriptions, error: subscriptionError } = await supabase
    .from("push_subscriptions")
    .select("id,subscription")
    .in("user_id", recipients);
  if (subscriptionError) return respond({ error: subscriptionError.message }, 500);

  webpush.setVapidDetails(vapidSubject, vapidPublic, vapidPrivate);
  const title = conversation?.title || "NEXORA";
  const notificationBody = message.message_type === "voice" ? "You received a voice message." : "You received a new message.";
  const payload = JSON.stringify({
    title,
    body: notificationBody,
    url: "/",
    tag: body.conversationId,
  });

  let sent = 0;
  await Promise.all((subscriptions ?? []).map(async (row) => {
    try {
      await webpush.sendNotification(row.subscription, payload, { TTL: 60, urgency: "high" });
      sent += 1;
    } catch (error) {
      const statusCode = (error as { statusCode?: number }).statusCode;
      if (statusCode === 404 || statusCode === 410) {
        await supabase.from("push_subscriptions").delete().eq("id", row.id);
      }
    }
  }));
  return respond({ sent });
}
