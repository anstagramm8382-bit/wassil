// إعدادات عامة فقط. لا تضع service_role أو أي سر في هذا الملف.
const SUPABASE_URL = "https://kykmaqocfvulcaukueim.supabase.co";
const SUPABASE_ANON_KEY = "sb_publishable_oxg5CCZHTJaI8p9jc9iBdA_04m6vwVp";
const WASL_FUNCTION_URL = SUPABASE_URL + "/functions/v1/wasl-admin-accounts";
const WASL_ICE_SERVERS = [
  { urls: "stun:stun.l.google.com:19302" },
  { urls: "stun:stun1.l.google.com:19302" },
];
