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
    headers: { "content-type": "application/json", "cache-control": "no-store" },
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
  const contentLength = Number(request.headers.get("content-length") ?? 0);
  if (contentLength > 4096) return respond({ error: "Request is too large." }, 413);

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
    .select("id,sender_id,message_type,created_at,deleted_at")
    .eq("id", body.messageId)
    .eq("conversation_id", body.conversationId)
    .maybeSingle();
  if (messageError || !message || message.sender_id !== authData.user.id) {
    return respond({ error: "Message not found or not owned by sender." }, 403);
  }
  if (message.deleted_at) return respond({ error: "Deleted messages cannot trigger notifications." }, 410);
  const createdAt = Date.parse(message.created_at);
  if (!Number.isFinite(createdAt) || createdAt > Date.now() + 60_000 || Date.now() - createdAt > 2 * 60_000) {
    return respond({ error: "Only recently created messages can trigger notifications." }, 410);
  }

  const { data: membership, error: membershipError } = await supabase
    .from("conversation_participants")
    .select("user_id")
    .eq("conversation_id", body.conversationId)
    .eq("user_id", authData.user.id)
    .maybeSingle();
  if (membershipError) return respond({ error: "Could not verify conversation membership." }, 500);
  if (!membership) return respond({ error: "Not a conversation member." }, 403);

  const [{ data: members, error: membersError }, { data: conversation, error: conversationError }] =
    await Promise.all([
      supabase.from("conversation_participants").select("user_id").eq("conversation_id", body.conversationId),
      supabase.from("conversations").select("title,type").eq("id", body.conversationId).maybeSingle(),
    ]);
  if (membersError || conversationError || !conversation) {
    return respond({ error: "Could not load conversation recipients." }, 500);
  }
  let recipients = [...new Set((members ?? []).map((row) => row.user_id))]
    .filter((id) => id !== authData.user.id);
  if (!recipients.length) return respond({ sent: 0 });

  if (conversation.type === "direct") {
    const { data: blocks, error: blockError } = await supabase
      .from("user_blocks")
      .select("blocker_id,blocked_id")
      .or("blocker_id.eq." + authData.user.id + ",blocked_id.eq." + authData.user.id);
    if (blockError) return respond({ error: "Could not verify contact block settings." }, 500);
    const blocked = new Set((blocks ?? []).map((row) =>
      row.blocker_id === authData.user.id ? row.blocked_id : row.blocker_id,
    ));
    recipients = recipients.filter((id) => !blocked.has(id));
  }
  if (!recipients.length) return respond({ sent: 0 });

  const { data: subscriptions, error: subscriptionError } = await supabase
    .from("push_subscriptions")
    .select("id,user_id,subscription")
    .in("user_id", recipients);
  if (subscriptionError) return respond({ error: "Could not load push subscriptions." }, 500);
  const activeSubscriptions = subscriptions ?? [];
  const subscribedUsers = [...new Set(activeSubscriptions.map((row) => row.user_id))];
  if (!subscribedUsers.length) return respond({ sent: 0 });

  // Atomic unique claims make repeated or concurrent requests idempotent per recipient.
  const { data: claims, error: claimError } = await supabase
    .from("push_delivery_claims")
    .upsert(
      subscribedUsers.map((user_id) => ({ message_id: body.messageId, user_id })),
      { onConflict: "message_id,user_id", ignoreDuplicates: true },
    )
    .select("user_id");
  if (claimError) return respond({ error: "Could not reserve notification delivery." }, 500);
  const newlyClaimed = new Set((claims ?? []).map((row) => row.user_id));
  if (!newlyClaimed.size) return respond({ sent: 0, alreadySent: true });

  try {
    webpush.setVapidDetails(vapidSubject, vapidPublic, vapidPrivate);
  } catch {
    return respond({ error: "VAPID configuration is invalid." }, 503);
  }
  const title = conversation.title || "NEXORA";
  const notificationBody = message.message_type === "voice"
    ? "You received a voice message."
    : "You received a new message.";
  const payload = JSON.stringify({
    title,
    body: notificationBody,
    url: "/",
    tag: body.conversationId,
  });

  let sent = 0;
  let failed = 0;
  await Promise.all(activeSubscriptions.filter((row) => newlyClaimed.has(row.user_id)).map(async (row) => {
    try {
      await webpush.sendNotification(row.subscription, payload, { TTL: 60, urgency: "high" });
      sent += 1;
    } catch (error) {
      failed += 1;
      const statusCode = (error as { statusCode?: number }).statusCode;
      if (statusCode === 404 || statusCode === 410) {
        await supabase.from("push_subscriptions").delete().eq("id", row.id);
      }
    }
  }));
  return respond({ sent, failed });
}
