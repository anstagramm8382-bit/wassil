إعداد coturn لاستخدام هذه الدالة (/etc/turnserver.conf):
  use-auth-secret
  static-auth-secret=<نفس قيمة TURN_SECRET>
  realm=wasl
  (احذف السطرين lt-cred-mech و user= إن كانا موجودين)
ثم أضف Secrets في Supabase: TURN_SECRET و TURN_HOST، وانشر الدالة wasl-turn.
بدون نشرها يستمر التطبيق باستخدام WASL_ICE_SERVERS من config.js.
