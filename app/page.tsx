"use client";

import { useEffect, useState } from "react";
import { getSupabase } from "../lib/supabase";

type Mode = "signin" | "signup";

export default function Home() {
  const supabase = getSupabase();
  const [mode, setMode] = useState<Mode>("signin");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [name, setName] = useState("");
  const [userEmail, setUserEmail] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [isError, setIsError] = useState(false);

  useEffect(() => {
    if (!supabase) return;
    supabase.auth.getSession().then(({ data }) => setUserEmail(data.session?.user.email ?? null));
    const { data } = supabase.auth.onAuthStateChange((_event, session) => {
      setUserEmail(session?.user.email ?? null);
    });
    return () => data.subscription.unsubscribe();
  }, [supabase]);

  async function submitAuth(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!supabase) return;
    setBusy(true); setMessage(""); setIsError(false);
    const result = mode === "signup"
      ? await supabase.auth.signUp({ email, password, options: { data: { display_name: name.trim() } } })
      : await supabase.auth.signInWithPassword({ email, password });
    setBusy(false);
    if (result.error) { setMessage(result.error.message); setIsError(true); return; }
    if (mode === "signup" && !result.data.session) {
      setMessage("Account created. Check your email to confirm your address, then sign in.");
    } else {
      setMessage(mode === "signup" ? "Your account is ready." : "Welcome back.");
    }
  }

  async function signOut() {
    if (!supabase) return;
    await supabase.auth.signOut();
    setMessage("You have signed out.");
  }

  return (
    <main className="nexora-shell">
      <aside className="sidebar">
        <div className="brand"><div className="brand-mark">N</div><div className="brand-name">NEXORA</div></div>
        <div><div className="side-label">WORKSPACE</div><div className="nav-item active">◈ &nbsp; Messages</div><div className="nav-item">◎ &nbsp; Contacts</div><div className="nav-item">◷ &nbsp; Recent</div></div>
        <div className="side-bottom">A quieter space for better conversations.<br/>NEXORA · Connect simply.</div>
      </aside>
      <section className="main-area">
        <header className="topbar"><div><div className="eyebrow">YOUR SPACE TO CONNECT</div><h1 className="page-title">Good conversations start here.</h1><div className="subtle">Private, simple messaging — wherever you are.</div></div><div className="brand-mark">N</div></header>
        {!supabase ? (
          <div className="auth-card"><h2>Almost there.</h2><p className="subtle">Connect your Supabase project by adding the two public environment variables in your Vercel project settings.</p><div className="notice">Required: NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_ANON_KEY</div></div>
        ) : userEmail ? (
          <div className="workspace">
            <div className="chat-list"><div className="eyebrow">INBOX</div><h2 style={{fontFamily:"Manrope",marginTop:8}}>Your messages</h2><div className="notice">You're signed in as {userEmail}.</div><div className="user-row"><div className="chat-avatar">N</div><div><strong>NEXORA</strong><div className="subtle" style={{fontSize:12}}>Your account is connected</div></div></div><button className="link-btn" onClick={signOut}>Sign out</button></div>
            <div className="chat-window"><div className="brand-mark" style={{width:62,height:62,fontSize:30,marginBottom:18}}>N</div><h2 style={{fontFamily:"Manrope",color:"white"}}>Welcome to NEXORA</h2><p>Your account is ready. The next step is connecting your contacts and live conversations.</p><div className="notice">Messaging features are being built next.</div></div>
          </div>
        ) : (
          <form className="auth-card" onSubmit={submitAuth}>
            <div className="eyebrow">{mode === "signin" ? "WELCOME BACK" : "JOIN NEXORA"}</div>
            <h2>{mode === "signin" ? "Sign in to NEXORA" : "Create your account"}</h2>
            <p className="subtle">{mode === "signin" ? "Pick up where your conversations left off." : "A few details and you're ready to connect."}</p>
            {mode === "signup" && <div className="field"><label htmlFor="name">Display name</label><input id="name" autoComplete="name" value={name} onChange={e=>setName(e.target.value)} placeholder="How should people know you?" required maxLength={40}/></div>}
            <div className="field"><label htmlFor="email">Email address</label><input id="email" type="email" autoComplete="email" value={email} onChange={e=>setEmail(e.target.value)} placeholder="you@example.com" required/></div>
            <div className="field"><label htmlFor="password">Password</label><input id="password" type="password" autoComplete={mode === "signin" ? "current-password" : "new-password"} value={password} onChange={e=>setPassword(e.target.value)} placeholder="At least 6 characters" minLength={6} required/></div>
            {message && <div className={isError ? "notice error" : "notice"} role="status">{message}</div>}
            <button className="primary-btn" type="submit" disabled={busy}>{busy ? "Please wait…" : mode === "signin" ? "Sign in" : "Create account"}</button>
            <p className="subtle" style={{textAlign:"center",fontSize:13,marginTop:20}}>{mode === "signin" ? "New to NEXORA?" : "Already have an account?"} <button className="link-btn" type="button" onClick={()=>{setMode(mode==="signin"?"signup":"signin");setMessage("");setIsError(false)}}>{mode === "signin" ? "Create an account" : "Sign in"}</button></p>
          </form>
        )}
        <p className="subtle" style={{textAlign:"center",fontSize:12,marginTop:30}}>NEXORA is being built with care. Your conversations belong to you.</p>
      </section>
    </main>
  );
}
