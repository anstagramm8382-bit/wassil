// إعدادات عامة فقط. لا تضع service_role أو أي سر في هذا الملف.
const SUPABASE_URL = "https://kykmaqocfvulcaukueim.supabase.co";
const SUPABASE_ANON_KEY = "sb_publishable_oxg5CCZHTJaI8p9jc9iBdA_04m6vwVp";
const WASL_FUNCTION_URL = SUPABASE_URL + "/functions/v1/wasl-admin-accounts";

// خوادم ICE للمكالمات. STUN مجاني يكفي لأغلب الشبكات، لكن شبكات الموبايل تحتاج TURN.
// أضف خادم TURN الخاص بك (مثل coturn أو Metered أو Twilio) بهذا الشكل ثم أزل علامة التعليق:
const WASL_ICE_SERVERS = [
  { urls: "stun:stun.l.google.com:19302" },
  { urls: "stun:stun1.l.google.com:19302" },
  // { urls: ["turn:YOUR_TURN_HOST:3478?transport=udp", "turn:YOUR_TURN_HOST:3478?transport=tcp", "turns:YOUR_TURN_HOST:5349"], username: "TURN_USER", credential: "TURN_PASSWORD" },
];
