import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.49.1";

const URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const ANON = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? "";
if (!URL || !SERVICE || !ANON) throw new Error("Supabase server credentials are unavailable");

const ALLOWED = new Set([
  "https://anstagramm8382-bit.github.io",
  "https://wasl-xj62.netlify.app",
  "https://almamore36.anstagramm8382.workers.dev"
]);
const adminDb = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });

function headers(origin: string | null) {
  return {
    "Access-Control-Allow-Origin": origin && ALLOWED.has(origin) ? origin : "https://wasl-xj62.netlify.app",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store"
  };
}
function reply(req: Request, status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), { status, headers: headers(req.headers.get("origin")) });
}
async function hash(value: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest)).map(x => x.toString(16).padStart(2, "0")).join("");
}
function clientIp(req: Request) {
  const raw = req.headers.get("cf-connecting-ip") || req.headers.get("x-real-ip") ||
    req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() || "";
  return raw.slice(0, 80);
}
async function staff(req: Request) {
  const token = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return null;
  const { data: { user } } = await adminDb.auth.getUser(token);
  if (!user) return null;
  const { data } = await adminDb.from("wasl_admin_roles").select("role").eq("user_id", user.id).maybeSingle();
  if (!["super_admin", "admin"].includes(data?.role ?? "")) return null;
  return { user, role: data.role as string };
}
Deno.serve(async (req: Request) => {
  const origin = req.headers.get("origin");
  if (origin && !ALLOWED.has(origin)) return reply(req, 403, { error: "origin_not_allowed" });
  if (req.method === "OPTIONS") return new Response("ok", { headers: headers(origin) });
  if (req.method !== "POST") return reply(req, 405, { error: "method_not_allowed" });

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return reply(req, 400, { error: "invalid_json" }); }
  const action = body.action;

  if (action === "login") {
    const username = typeof body.username === "string" ? body.username.trim().toLowerCase() : "";
    const password = typeof body.password === "string" ? body.password : "";
    const deviceId = typeof body.device_id === "string" ? body.device_id : "";
    if (!(username === "1" || /^[a-z0-9]{4,20}$/.test(username)) || password.length < 8 || password.length > 128)
      return reply(req, 400, { error: "invalid_credentials_format", message: "تحقق من المعرّف وكلمة المرور." });
    if (!/^[a-f0-9-]{36}$/i.test(deviceId))
      return reply(req, 400, { error: "device_required", message: "تعذّر التعرّف على هذا الجهاز. حدّث الصفحة وحاول مجدداً." });

    const deviceHash = await hash(deviceId + "|WASL-DEVICE-V1");
    const ip = clientIp(req);
    const ua = (req.headers.get("user-agent") ?? "").slice(0, 500);
    const { data: device } = await adminDb.from("wasl_security_devices")
      .select("blocked_until,lifted_at,fail_count")
      .eq("device_hash", deviceHash).maybeSingle();
    if (device?.blocked_until && !device.lifted_at && new Date(device.blocked_until).getTime() > Date.now()) {
      await adminDb.rpc("wasl_security_record_attempt", {
        p_device_hash: deviceHash, p_username: username, p_ip: ip, p_user_agent: ua,
        p_success: false, p_user_id: null
      });
      return reply(req, 429, {
        error: "device_blocked",
        message: "تم حظر هذا الجهاز لمدة ساعة بسبب 4 محاولات دخول فاشلة. تواصل مع الإدارة لرفع الحظر.",
        blocked_until: device.blocked_until
      });
    }

    const loginClient = createClient(URL, ANON, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data, error } = await loginClient.auth.signInWithPassword({
      email: username + "@wasl.local", password
    });
    if (error || !data.session) {
      const { data: recorded, error: recordError } = await adminDb.rpc("wasl_security_record_attempt", {
        p_device_hash: deviceHash, p_username: username, p_ip: ip, p_user_agent: ua,
        p_success: false, p_user_id: null
      });
      if (recordError) return reply(req, 503, { error: "security_log_unavailable", message: "تعذّر إكمال فحص الحماية. حاول بعد قليل." });
      if (recorded?.blocked) return reply(req, 429, {
        error: "device_blocked",
        message: "تم حظر هذا الجهاز لمدة ساعة بعد 4 محاولات دخول فاشلة. يمكن للإدارة رفع الحظر.",
        blocked_until: recorded.blocked_until
      });
      return reply(req, 401, {
        error: "invalid_credentials",
        message: "المعرّف أو كلمة المرور غير صحيحة.",
        attempts_remaining: Math.max(0, 4 - Number(recorded?.fail_count ?? 0))
      });
    }

    const { error: recordError } = await adminDb.rpc("wasl_security_record_attempt", {
      p_device_hash: deviceHash, p_username: username, p_ip: ip, p_user_agent: ua,
      p_success: true, p_user_id: data.user.id
    });
    if (recordError) return reply(req, 503, { error: "security_log_unavailable", message: "تعذّر تسجيل حدث الدخول بأمان. حاول مجدداً." });
    return reply(req, 200, { ok: true, session: data.session });
  }

  if (action === "security-data" || action === "lift-device") {
    const actor = await staff(req);
    if (!actor) return reply(req, 403, { error: "admin_required", message: "هذه العملية متاحة للإدارة العليا فقط." });

    if (action === "security-data") {
      const [{ data: events, error: eventError }, { data: devices, error: deviceError }] = await Promise.all([
        adminDb.from("wasl_security_events").select("id,username,user_id,outcome,ip_address,device_hash,user_agent,failure_count,blocked_until,created_at").order("created_at", { ascending: false }).limit(120),
        adminDb.from("wasl_security_devices").select("device_hash,last_username,ip_address,user_agent,fail_count,window_started_at,blocked_until,last_attempt_at,lifted_at").order("last_attempt_at", { ascending: false }).limit(100)
      ]);
      if (eventError || deviceError) return reply(req, 500, { error: "security_read_failed" });
      return reply(req, 200, { events: events ?? [], devices: devices ?? [] });
    }

    const deviceHash = typeof body.device_hash === "string" ? body.device_hash : "";
    if (!/^[a-f0-9]{64}$/i.test(deviceHash)) return reply(req, 400, { error: "invalid_device" });
    const { data: current, error } = await adminDb.from("wasl_security_devices")
      .select("last_username,ip_address,fail_count").eq("device_hash", deviceHash).maybeSingle();
    if (error || !current) return reply(req, 404, { error: "device_not_found" });
    const { error: updateError } = await adminDb.from("wasl_security_devices").update({
      fail_count: 0, blocked_until: null, lifted_at: new Date().toISOString(), lifted_by: actor.user.id,
      window_started_at: new Date().toISOString()
    }).eq("device_hash", deviceHash);
    if (updateError) return reply(req, 500, { error: "lift_failed" });
    await adminDb.from("wasl_security_events").insert({
      username: current.last_username, outcome: "unblocked", ip_address: current.ip_address,
      device_hash: deviceHash, user_agent: "", failure_count: current.fail_count, blocked_until: null
    });
    await adminDb.from("wasl_audit_log").insert({
      actor: actor.user.id, action: "security_device_unblocked",
      target: { username: current.last_username, device_hash: deviceHash }
    });
    return reply(req, 200, { ok: true });
  }

  return reply(req, 400, { error: "unknown_action" });
});
