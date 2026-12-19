// wasl-turn — يولّد بيانات اعتماد TURN مؤقتة (ساعة واحدة) لمستخدم مسجّل فقط.
// يعمل مع coturn عند تفعيل: use-auth-secret + static-auth-secret=<TURN_SECRET>
// Secrets المطلوبة في Supabase: TURN_SECRET و TURN_HOST (مثل turn.example.com)
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.49.1";

const URL_ = Deno.env.get("SUPABASE_URL") ?? "";
const ANON = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? "";
const SECRET = Deno.env.get("TURN_SECRET") ?? "";
const HOST = Deno.env.get("TURN_HOST") ?? "";
const ALLOWED = new Set([
  "https://anstagramm8382-bit.github.io",
  "https://wasl-xj62.netlify.app",
  "https://almamore36.anstagramm8382.workers.dev"
]);

function cors(origin: string | null) {
  return {
    "Access-Control-Allow-Origin": origin && ALLOWED.has(origin) ? origin : "https://wasl-xj62.netlify.app",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store"
  };
}
const send = (req: Request, status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: cors(req.headers.get("origin")) });

async function hmacSha1Base64(key: string, msg: string) {
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode(key), { name: "HMAC", hash: "SHA-1" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(msg));
  return btoa(String.fromCharCode(...new Uint8Array(sig)));
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors(req.headers.get("origin")) });
  if (req.method !== "POST") return send(req, 405, { error: "method_not_allowed" });
  if (!SECRET || !HOST) return send(req, 503, { error: "turn_not_configured" });
  const auth = req.headers.get("authorization") ?? "";
  const db = createClient(URL_, ANON, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
  const { data: { user }, error } = await db.auth.getUser();
  if (error || !user) return send(req, 401, { error: "unauthorized" });
  const ttl = 3600;
  const username = `${Math.floor(Date.now() / 1000) + ttl}:${user.id}`;
  const credential = await hmacSha1Base64(SECRET, username);
  return send(req, 200, {
    ttl,
    iceServers: [{
      urls: [`turn:${HOST}:3478?transport=udp`, `turn:${HOST}:3478?transport=tcp`, `turns:${HOST}:5349`],
      username, credential
    }]
  });
});
