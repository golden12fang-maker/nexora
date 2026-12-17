"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import { getSupabase } from "../lib/supabase";
import type { User } from "@supabase/supabase-js";

type Profile = { id: string; username: string; display_name: string | null; avatar_url: string | null; bio: string | null };
type Conversation = { id: string; type: string; title: string | null; created_by: string; updated_at: string };
type Participant = { conversation_id: string; user_id: string; role: string; profiles?: Profile };
type Message = { id: string; conversation_id: string; sender_id: string; body: string; message_type: string; created_at: string; deleted_at: string | null };

export default function Home() {
  const supabase = getSupabase();
  const [mode, setMode] = useState<"signin" | "signup">("signin");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [name, setName] = useState("");
  const [user, setUser] = useState<User | null>(null);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [error, setError] = useState(false);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [people, setPeople] = useState<Profile[]>([]);
  const [search, setSearch] = useState("");
  const [conversations, setConversations] = useState<Conversation[]>([]);
  const [active, setActive] = useState<Conversation | null>(null);
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState("");
  const [sending, setSending] = useState(false);
  const [editingProfile, setEditingProfile] = useState(false);
  const [displayName, setDisplayName] = useState("");
  const [username, setUsername] = useState("");

  const flash = (text: string, isError = false) => { setNotice(text); setError(isError); };

  useEffect(() => {
    if (!supabase) return;
    supabase.auth.getSession().then(({ data }) => setUser(data.session?.user ?? null));
    const { data } = supabase.auth.onAuthStateChange((_event, session) => setUser(session?.user ?? null));
    return () => data.subscription.unsubscribe();
  }, [supabase]);

  async function submitAuth(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault(); if (!supabase) return;
    setBusy(true); flash("");
    const result = mode === "signup"
      ? await supabase.auth.signUp({ email, password, options: { data: { display_name: name.trim() } } })
      : await supabase.auth.signInWithPassword({ email, password });
    setBusy(false);
    if (result.error) return flash(result.error.message, true);
    if (mode === "signup" && !result.data.session) flash("Account created. Check your email to confirm, then sign in.");
    else flash(mode === "signup" ? "Account created. Welcome to NEXORA!" : "Welcome back!");
  }

  const loadProfile = useCallback(async () => {
    if (!supabase || !user) return;
    const { data, error } = await supabase.from("profiles").select("id,username,display_name,avatar_url,bio").eq("id", user.id).maybeSingle();
    if (error) return flash("Profile load failed: " + error.message, true);
    if (data) { setProfile(data); setDisplayName(data.display_name ?? ""); setUsername(data.username ?? ""); }
  }, [supabase, user]);

  const loadConversations = useCallback(async () => {
    if (!supabase || !user) return;
    const { data: memberships, error: membershipError } = await supabase.from("conversation_participants").select("conversation_id").eq("user_id", user.id);
    if (membershipError) return flash("Could not load conversations: " + membershipError.message, true);
    const ids = (memberships ?? []).map(x => x.conversation_id);
    if (!ids.length) { setConversations([]); return; }
    const { data, error } = await supabase.from("conversations").select("id,type,title,created_by,updated_at").in("id", ids).order("updated_at", { ascending: false });
    if (error) return flash("Conversation list failed: " + error.message, true);
    setConversations(data ?? []);
  }, [supabase, user]);

  useEffect(() => { if (user) { loadProfile(); loadConversations(); } else { setProfile(null); setConversations([]); setActive(null); } }, [user, loadProfile, loadConversations]);

  async function findPeople(e: React.FormEvent) {
    e.preventDefault(); if (!supabase || !search.trim()) return;
    const term = search.trim().replace(/^@/, "");
    const { data, error } = await supabase.from("profiles").select("id,username,display_name,avatar_url,bio").ilike("username", "%" + term + "%").neq("id", user?.id ?? "").limit(20);
    if (error) return flash("User search failed: " + error.message, true);
    setPeople(data ?? []);
  }

  async function startChat(person: Profile) {
    if (!supabase || !user) return;
    setBusy(true);
    const { data: existing } = await supabase.from("conversation_participants").select("conversation_id").eq("user_id", user.id);
    const ids = (existing ?? []).map(x => x.conversation_id);
    if (ids.length) {
      const { data: matches } = await supabase.from("conversation_participants").select("conversation_id").eq("user_id", person.id).in("conversation_id", ids);
      if (matches?.length) {
        const { data: conv } = await supabase.from("conversations").select("id,type,title,created_by,updated_at").eq("id", matches[0].conversation_id).maybeSingle();
        if (conv) { setActive(conv); setBusy(false); setPeople([]); setSearch(""); return; }
      }
    }
    const { data: conv, error: createError } = await supabase.from("conversations").insert({ type: "direct", created_by: user.id, title: null }).select("id,type,title,created_by,updated_at").single();
    if (createError || !conv) { setBusy(false); return flash("Could not create conversation: " + (createError?.message ?? "No conversation returned"), true); }
    const { error: participantError } = await supabase.from("conversation_participants").insert([{ conversation_id: conv.id, user_id: user.id, role: "member" }, { conversation_id: conv.id, user_id: person.id, role: "member" }]);
    setBusy(false);
    if (participantError) return flash("Conversation created, but adding participants failed: " + participantError.message, true);
    setActive(conv); setPeople([]); setSearch(""); await loadConversations();
  }

  const loadMessages = useCallback(async () => {
    if (!supabase || !active) return;
    const { data, error } = await supabase.from("messages").select("id,conversation_id,sender_id,body,message_type,created_at,deleted_at").eq("conversation_id", active.id).is("deleted_at", null).order("created_at", { ascending: true }).limit(300);
    if (error) return flash("Messages could not load: " + error.message, true);
    setMessages(data ?? []);
  }, [supabase, active]);

  useEffect(() => {
    if (!supabase || !active) { setMessages([]); return; }
    loadMessages();
    const channel = supabase.channel("nexora-messages-" + active.id).on("postgres_changes", { event: "*", schema: "public", table: "messages", filter: "conversation_id=eq." + active.id }, () => loadMessages()).subscribe();
    return () => { supabase.removeChannel(channel); };
  }, [supabase, active, loadMessages]);

  async function sendMessage(e: React.FormEvent) {
    e.preventDefault(); if (!supabase || !user || !active || !draft.trim()) return;
    setSending(true);
    const { error } = await supabase.from("messages").insert({ conversation_id: active.id, sender_id: user.id, body: draft.trim(), message_type: "text" });
    setSending(false);
    if (error) return flash("Message not sent: " + error.message, true);
    setDraft(""); await loadMessages();
    await supabase.from("conversations").update({ updated_at: new Date().toISOString() }).eq("id", active.id);
    await loadConversations();
  }

  async function saveProfile(e: React.FormEvent) {
    e.preventDefault(); if (!supabase || !user) return;
    const clean = username.trim().toLowerCase();
    if (!/^[a-z0-9_]{3,24}$/.test(clean)) return flash("Username must be 3–24 characters: letters, numbers, or underscores.", true);
    const { error } = await supabase.from("profiles").update({ username: clean, display_name: displayName.trim(), updated_at: new Date().toISOString() }).eq("id", user.id);
    if (error) return flash("Profile update failed: " + error.message, true);
    setEditingProfile(false); flash("Profile saved."); await loadProfile();
  }

  async function signOut() { if (supabase) await supabase.auth.signOut(); }

  const otherUserId = useMemo(() => active ? null : null, [active]);

  if (!supabase) return <main className="main-area"><div className="notice">Supabase configuration is missing. Set the public URL and key in Vercel.</div></main>;
  if (!user) return <main className="auth-shell"><div className="brand"><div className="brand-mark">N</div><div className="brand-name">NEXORA</div></div><form className="auth-card" onSubmit={submitAuth}><div className="eyebrow">{mode === "signin" ? "WELCOME BACK" : "JOIN NEXORA"}</div><h2>{mode === "signin" ? "Sign in to NEXORA" : "Create your account"}</h2><p className="subtle">Private, simple messaging — wherever you are.</p>{mode === "signup" && <div className="field"><label>Display name</label><input value={name} onChange={e=>setName(e.target.value)} required maxLength={40} /></div>}<div className="field"><label>Email address</label><input type="email" value={email} onChange={e=>setEmail(e.target.value)} required autoComplete="email"/></div><div className="field"><label>Password</label><input type="password" value={password} onChange={e=>setPassword(e.target.value)} required minLength={6} autoComplete={mode==="signin"?"current-password":"new-password"}/></div>{notice && <div className={error?"notice error":"notice"}>{notice}</div>}<button className="primary-btn" disabled={busy}>{busy?"Please wait…":mode==="signin"?"Sign in":"Create account"}</button><p className="subtle center">{mode==="signin"?"New to NEXORA?":"Already registered?"}<button type="button" className="link-btn" onClick={()=>{setMode(mode==="signin"?"signup":"signin");flash("");}}>{mode==="signin"?"Create account":"Sign in"}</button></p></form></main>;

  return <main className="messenger"><aside className="message-sidebar"><div className="brand"><div className="brand-mark">N</div><div className="brand-name">NEXORA</div></div><div className="profile-strip"><div className="avatar">{(profile?.display_name ?? user.email ?? "N").slice(0,1).toUpperCase()}</div><div className="profile-text"><strong>{profile?.display_name ?? "Your profile"}</strong><small>@{profile?.username ?? "username"}</small></div><button className="icon-button" onClick={()=>setEditingProfile(!editingProfile)} title="Edit profile">⚙</button></div>{editingProfile && <form className="profile-form" onSubmit={saveProfile}><label>Display name</label><input value={displayName} onChange={e=>setDisplayName(e.target.value)} maxLength={40}/><label>Username</label><input value={username} onChange={e=>setUsername(e.target.value)} maxLength={24}/><button className="primary-btn">Save profile</button></form>}<form className="search-form" onSubmit={findPeople}><input placeholder="Find people by username" value={search} onChange={e=>setSearch(e.target.value)}/><button aria-label="Search">⌕</button></form>{people.length>0 && <div className="people-results"><h3>People</h3>{people.map(p=><button className="person-row" key={p.id} onClick={()=>startChat(p)} disabled={busy}><div className="avatar">{(p.display_name??p.username).slice(0,1).toUpperCase()}</div><span><strong>{p.display_name??p.username}</strong><small>@{p.username}</small></span><span>＋</span></button>)}</div>}<div className="section-heading">MESSAGES <span>{conversations.length}</span></div><div className="conversation-list">{conversations.map(c=><button key={c.id} className={"conversation-row "+(active?.id===c.id?"selected":"")} onClick={()=>setActive(c)}><div className="avatar">{(c.title??(c.type==="direct"?"D":"G")).slice(0,1).toUpperCase()}</div><span><strong>{c.title??(c.type==="direct"?"Private chat":"Group conversation")}</strong><small>{c.type==="direct"?"Direct conversation":"Group"}</small></span></button>)}</div><button className="signout" onClick={signOut}>Sign out</button></aside><section className="chat-panel">{active ? <><header className="chat-header"><button className="back-button" onClick={()=>setActive(null)}>←</button><div className="avatar">N</div><div><strong>{active.title??"Private conversation"}</strong><small>Messages are stored in your conversation</small></div></header><div className="messages-area">{messages.map(m=><div className={"message-bubble "+(m.sender_id===user.id?"mine":"theirs")} key={m.id}><div>{m.body}</div><time>{new Date(m.created_at).toLocaleString([], {hour:"2-digit",minute:"2-digit",month:"short",day:"numeric"})}</time></div>)}{messages.length===0 && <div className="empty-chat"><div className="brand-mark">N</div><h2>Start the conversation</h2><p>Your messages will appear here.</p></div>}</div><form className="composer" onSubmit={sendMessage}><input value={draft} onChange={e=>setDraft(e.target.value)} placeholder="Write a message…" maxLength={5000}/><button className="send-button" disabled={sending||!draft.trim()}>{sending?"…":"Send ➤"}</button></form></> : <div className="welcome-chat"><div className="brand-mark large">N</div><h1>Your conversations, connected.</h1><p>Search for someone by username to start a private chat.</p></div>}{notice && <div className={error?"toast error":"toast"} role="status">{notice}<button onClick={()=>flash("")}>×</button></div>}</section></main>;
}
