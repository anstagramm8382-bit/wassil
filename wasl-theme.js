/* WASL theme engine — shared by index.html and admin.html.
   لا يلمس Supabase ولا Auth؛ يحفظ اختيار كل مستخدم محلياً بمفتاح خاص بمعرّف حسابه. */
(function () {
  'use strict';
  var LAST_KEY = 'wasl_theme_last_device';
  var DEFAULT_ID = 'wasl';
  var ALIAS = { light: 'white', royal: 'galaxy', crimson: 'rose', amber: 'sunset', forest: 'emerald' };

  // v: bg خلفية الصفحة · bg2 الأشرطة · sf البطاقات · sf2 العناصر المرتفعة · line الحدود · tx النص · mut النص الثانوي
  //    pri/vio لون التمييز · on النص فوق التمييز · me1/me2/metx فقاعة المرسل · inb/intx فقاعة المستلم · wall خلفية المحادثة
  var THEMES = [
    { id: 'wasl', name: 'وَصْل النيون', en: 'WASL Neon', dark: true, v: {
      bg: '#0a0722', bg2: '#100a2e', sf: '#1a1245', sf2: '#2b1c6b', line: '#4a37b8', tx: '#ffffff', mut: '#a99fd6',
      pri: '#8b5cf6', vio: '#b79bff', on: '#ffffff', me1: '#6d3df0', me2: '#8b5cf6', metx: '#ffffff', inb: '#1a1245', intx: '#ffffff',
      wall: 'radial-gradient(520px 380px at 78% 4%,#7c3aed40,transparent 66%),radial-gradient(520px 420px at 4% 96%,#5b2fd633,transparent 66%),linear-gradient(180deg,#120a33,#0a0722)',
      glow: '0 0 22px #7c3aed66' } },
    { id: 'midnight', name: 'أسود ليلي', en: 'Midnight Dark', dark: true, v: {
      bg: '#0b1018', bg2: '#111823', sf: '#1a2333', sf2: '#243044', line: '#2a3649', tx: '#f2f6fb', mut: '#93a1b8',
      pri: '#19d3e6', vio: '#5ef2ff', on: '#042127', me1: '#12d4e8', me2: '#2de0f0', metx: '#04252b', inb: '#1a2333', intx: '#f2f6fb',
      wall: 'radial-gradient(520px 420px at 85% 10%,#19d3e61a,transparent 66%),linear-gradient(180deg,#0e141d,#0b1018)' } },
    { id: 'ocean', name: 'أزرق بحري', en: 'Ocean Blue', dark: true, v: {
      bg: '#06192b', bg2: '#0a2540', sf: '#0f3254', sf2: '#174068', line: '#25557f', tx: '#eef7ff', mut: '#9cc0de',
      pri: '#3aa0ff', vio: '#6cc4ff', on: '#03162b', me1: '#2f8fff', me2: '#52b2ff', metx: '#021a33', inb: '#0f3254', intx: '#eef7ff',
      wall: 'radial-gradient(560px 420px at 82% 8%,#2f8fff30,transparent 68%),linear-gradient(180deg,#0a2236,#06192b)' } },
    { id: 'galaxy', name: 'بنفسجي فضائي', en: 'Purple Galaxy', dark: true, v: {
      bg: '#120c24', bg2: '#1a1233', sf: '#261b47', sf2: '#33265c', line: '#46367a', tx: '#f6f1ff', mut: '#b7a8dc',
      pri: '#a07bff', vio: '#d29bff', on: '#190a38', me1: '#6f43d6', me2: '#8259e6', metx: '#ffffff', inb: '#261b47', intx: '#f6f1ff',
      wall: 'radial-gradient(520px 380px at 80% 6%,#a07bff2e,transparent 66%),radial-gradient(460px 360px at 6% 90%,#d29bff1c,transparent 66%),linear-gradient(180deg,#171030,#120c24)' } },
    { id: 'emerald', name: 'أخضر زمردي', en: 'Emerald', dark: true, v: {
      bg: '#08150f', bg2: '#0e211a', sf: '#153027', sf2: '#1e4034', line: '#2d5a49', tx: '#effcf5', mut: '#9fc7b3',
      pri: '#27d98c', vio: '#7af0b8', on: '#032417', me1: '#1fcf84', me2: '#43e3a0', metx: '#032417', inb: '#153027', intx: '#effcf5',
      wall: 'radial-gradient(520px 400px at 84% 8%,#27d98c24,transparent 66%),linear-gradient(180deg,#0c1d16,#08150f)' } },
    { id: 'rose', name: 'وردي أنيق', en: 'Rose Pink', dark: true, v: {
      bg: '#1c0f17', bg2: '#28151f', sf: '#381e2c', sf2: '#4a283a', line: '#653a50', tx: '#fff3f8', mut: '#e0b3c7',
      pri: '#ff6fa8', vio: '#ffa3c8', on: '#3a0a20', me1: '#ff5f9e', me2: '#ff8dba', metx: '#380a1e', inb: '#381e2c', intx: '#fff3f8',
      wall: 'radial-gradient(520px 400px at 84% 8%,#ff6fa826,transparent 66%),linear-gradient(180deg,#25131d,#1c0f17)' } },
    { id: 'white', name: 'أبيض نقي', en: 'Pure White', dark: false, v: {
      bg: '#f3f6fb', bg2: '#ffffff', sf: '#ffffff', sf2: '#eaf0f8', line: '#d5deea', tx: '#101a2b', mut: '#5a6a82',
      pri: '#0f66d6', vio: '#2f87f2', on: '#ffffff', me1: '#0f66d6', me2: '#1870e0', metx: '#ffffff', inb: '#ffffff', intx: '#101a2b',
      wall: 'radial-gradient(520px 400px at 85% 8%,#1473e614,transparent 66%),linear-gradient(180deg,#eef3fa,#f3f6fb)' } },
    { id: 'graphite', name: 'رمادي فحمي', en: 'Graphite', dark: true, v: {
      bg: '#121315', bg2: '#1a1c1f', sf: '#24272b', sf2: '#2f3338', line: '#3d4248', tx: '#f1f3f5', mut: '#a0a8b0',
      pri: '#c7d0d8', vio: '#e6ecf0', on: '#15181b', me1: '#b9c3cc', me2: '#d3dbe2', metx: '#15181b', inb: '#24272b', intx: '#f1f3f5',
      wall: 'linear-gradient(180deg,#17191c,#121315)' } },
    { id: 'neon', name: 'سايبربنك مضيء', en: 'Cyber Neon', dark: true, v: {
      bg: '#07050f', bg2: '#0d0a1b', sf: '#150f2b', sf2: '#1f1640', line: '#3a2670', tx: '#f4f0ff', mut: '#a99fd0',
      pri: '#ff2bd6', vio: '#00e5ff', on: '#12001a', me1: '#ff2bd6', me2: '#00e5ff', metx: '#10001a', inb: '#150f2b', intx: '#f4f0ff',
      wall: 'radial-gradient(480px 360px at 90% 4%,#ff2bd626,transparent 64%),radial-gradient(480px 360px at 4% 92%,#00e5ff1f,transparent 64%),linear-gradient(180deg,#0b0818,#07050f)',
      glow: '0 0 18px #ff2bd655' } },
    { id: 'glass', name: 'زجاجي شفاف', en: 'Glass UI', dark: true, glass: true, v: {
      bg: '#0b1330', bg2: 'rgba(255,255,255,.075)', sf: 'rgba(255,255,255,.085)', sf2: 'rgba(255,255,255,.14)', line: 'rgba(255,255,255,.17)', tx: '#f5f8ff', mut: '#b4c0dc',
      pri: '#7cc8ff', vio: '#b9a6ff', on: '#06142a', me1: '#5ab8ff', me2: '#8fd0ff', metx: '#04162b', inb: 'rgba(255,255,255,.12)', intx: '#f5f8ff',
      wall: 'transparent',
      page: 'radial-gradient(620px 520px at 12% 8%,#7c5cff66,transparent 62%),radial-gradient(680px 560px at 92% 24%,#19b4ff55,transparent 62%),radial-gradient(640px 520px at 40% 100%,#ff6ad533,transparent 62%),linear-gradient(160deg,#0b1330,#121a3d 55%,#0a1026)' } },
    { id: 'sunset', name: 'ألوان الغروب', en: 'Sunset', dark: true, v: {
      bg: '#1c0f12', bg2: '#281519', sf: '#3a1f22', sf2: '#4d2a28', line: '#6b3d33', tx: '#fff4ea', mut: '#e3bfa5',
      pri: '#ff8a3d', vio: '#ffc15e', on: '#2a1000', me1: '#ff7a3d', me2: '#ffb347', metx: '#2a1000', inb: '#3a1f22', intx: '#fff4ea',
      wall: 'radial-gradient(540px 420px at 84% 6%,#ff8a3d2c,transparent 66%),linear-gradient(180deg,#27141a,#1c0f12)' } }
  ];

  function byId(id) {
    id = ALIAS[id] || id;
    for (var i = 0; i < THEMES.length; i++) if (THEMES[i].id === id) return THEMES[i];
    return THEMES[0];
  }
  function cssFor(t) {
    var v = t.v, s = 'html[data-wtheme="' + t.id + '"]{color-scheme:' + (t.dark ? 'dark' : 'light') + ';';
    for (var k in v) if (k !== 'page') s += '--' + k + ':' + v[k] + ';';
    s += '--glow:' + (t.glow || 'none') + ';--blur:' + (t.glass ? 'blur(22px) saturate(1.4)' : 'none') + ';';
    s += '--page:' + (v.page || v.bg) + ';--ov:' + (t.dark ? 'rgba(2,6,15,.72)' : 'rgba(16,26,43,.38)') + ';';
    s += '--hov:' + (t.dark ? '#ffffff0f' : '#0f1c3314') + ';--shade:' + (t.dark ? '0 10px 30px #0006' : '0 10px 28px #1a2c5014') + '}';
    return s;
  }
  var style = document.createElement('style');
  style.id = 'wasl-theme-vars';
  style.textContent = THEMES.map(cssFor).join('\n') +
    '\nhtml.wasl-theme-fade,html.wasl-theme-fade *,html.wasl-theme-fade *::before,html.wasl-theme-fade *::after{transition:background-color .35s ease,color .35s ease,border-color .35s ease,box-shadow .35s ease!important}' +
    '\n.wtp{display:block}.wtp-note{font-size:12.5px;color:var(--mut);margin:0 0 10px}' +
    '\n.wtp-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:10px}' +
    '@media(min-width:640px){.wtp-grid{grid-template-columns:repeat(3,minmax(0,1fr))}}@media(min-width:1100px){.wtp-grid{grid-template-columns:repeat(5,minmax(0,1fr))}}' +
    '\n.wtp-card{position:relative;display:flex;flex-direction:column;gap:8px;padding:8px;border-radius:16px;border:2px solid var(--line);background:var(--sf);color:var(--tx);text-align:start;cursor:pointer;transition:transform .14s,border-color .14s,box-shadow .14s}' +
    '\n.wtp-card:hover{transform:translateY(-2px)}.wtp-card:active{transform:scale(.97)}.wtp-card:focus-visible{outline:2px solid var(--pri);outline-offset:2px}' +
    '\n.wtp-card[aria-pressed="true"]{border-color:var(--pri);box-shadow:0 0 0 3px color-mix(in srgb,var(--pri) 24%,transparent)}' +
    '\n.wtp-mini{height:92px;border-radius:11px;padding:8px;display:flex;flex-direction:column;gap:5px;overflow:hidden;border:1px solid #8884}' +
    '\n.wtp-mini i{display:block;height:15px;border-radius:9px;width:62%}.wtp-mini i.o{align-self:flex-start}.wtp-mini i.m{align-self:flex-end;width:50%}' +
    '\n.wtp-mini b{display:block;height:8px;border-radius:4px;width:40%;opacity:.9}' +
    '\n.wtp-name{display:flex;align-items:center;justify-content:space-between;gap:6px;padding:0 3px 2px}.wtp-name span{font-weight:800;font-size:13.5px}.wtp-name small{display:block;color:var(--mut);font-size:11px;direction:ltr;text-align:start}' +
    '\n.wtp-tag{position:absolute;top:12px;inset-inline-start:12px;background:var(--pri);color:var(--on);font-size:11px;font-weight:800;padding:2px 8px;border-radius:99px}' +
    '\n.wtp-bar{position:sticky;bottom:8px;display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin-top:12px;padding:10px 12px;border-radius:14px;background:var(--bg2);border:1px solid var(--pri);box-shadow:var(--shade);z-index:3}' +
    '\n.wtp-bar span{flex:1;min-width:150px;font-size:13px;font-weight:700}' +
    '\n.wtp-bar button{padding:9px 16px;border-radius:12px;font-weight:800;font-size:13.5px}' +
    '\n.wtp-ok{background:linear-gradient(135deg,var(--pri),var(--vio));color:var(--on)}.wtp-no{background:var(--sf2);color:var(--tx);border:1px solid var(--line)}';
  document.head.appendChild(style);

  var state = { applied: null, previewing: null };
  function metaColor(t) {
    var m = document.querySelector('meta[name="theme-color"]');
    if (m) m.setAttribute('content', t.glass ? '#0b1330' : t.v.bg2);
    var cs = document.querySelector('meta[name="color-scheme"]');
    if (cs) cs.setAttribute('content', t.dark ? 'dark' : 'light');
  }
  var fadeTimer = 0;
  function paint(t, animate) {
    var root = document.documentElement;
    if (animate !== false && !window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      root.classList.add('wasl-theme-fade'); clearTimeout(fadeTimer);
      fadeTimer = setTimeout(function () { root.classList.remove('wasl-theme-fade'); }, 420);
    }
    root.setAttribute('data-wtheme', t.id);
    if (document.body) document.body.dataset.theme = t.id;
    metaColor(t);
    try { window.dispatchEvent(new CustomEvent('wasl-theme', { detail: { id: t.id } })); } catch (_) {}
  }
  function key(uid) { return 'wasl_theme_' + (uid || ''); }
  function read(uid) {
    try { return localStorage.getItem(key(uid)) || null; } catch (_) { return null; }
  }
  var API = {
    list: THEMES,
    get: byId,
    currentId: function () { return state.applied || DEFAULT_ID; },
    /* يطبّق ثيم حساب معيّن؛ إن لم يكن له اختيار محفوظ يُستخدم الافتراضي (لا يرث ثيم مستخدم آخر) */
    applyForUser: function (uid, animate) {
      /* ترحيل لمرة واحدة: التصميم الجديد (وَصْل النيون) يصبح مظهر الحساب، ويمكنه تغييره بعدها من الثيمات */
      try { var mk = 'wasl_design_v2_' + (uid || ''); if (uid && !localStorage.getItem(mk)) { localStorage.setItem(mk, '1'); localStorage.setItem(key(uid), 'wasl'); localStorage.setItem(LAST_KEY, 'wasl'); } } catch (_) {}
      var id = byId(read(uid) || DEFAULT_ID).id;
      state.applied = id; state.previewing = null; paint(byId(id), animate); return id;
    },
    apply: function (id, animate) { var t = byId(id); state.applied = t.id; state.previewing = null; paint(t, animate); return t.id; },
    preview: function (id) { var t = byId(id); state.previewing = t.id; paint(t, true); return t.id; },
    cancelPreview: function () {
      if (!state.previewing) return; state.previewing = null; paint(byId(state.applied || DEFAULT_ID), true);
    },
    save: function (uid, id) {
      var t = byId(id);
      try { localStorage.setItem(key(uid), t.id); localStorage.setItem(LAST_KEY, t.id); } catch (_) {}
      state.applied = t.id; state.previewing = null; paint(t, true); return t.id;
    },
    isPreviewing: function () { return !!state.previewing; },
    /* واجهة الاختيار: معاينة فورية ثم «تطبيق» لحفظ الاختيار لهذا الحساب فقط */
    buildPicker: function (opts) {
      var uid = opts.userId, say = opts.toast || function () {};
      var wrap = document.createElement('div'); wrap.className = 'wtp';
      var note = document.createElement('p'); note.className = 'wtp-note';
      note.textContent = 'اضغط على أي ثيم لمعاينته مباشرة، ثم اضغط «تطبيق» لحفظه على حسابك. لا يتأثر أي مستخدم آخر.';
      var grid = document.createElement('div'); grid.className = 'wtp-grid'; grid.setAttribute('role', 'group'); grid.setAttribute('aria-label', 'الثيمات');
      var bar = document.createElement('div'); bar.className = 'wtp-bar'; bar.hidden = true;
      var msg = document.createElement('span');
      var ok = document.createElement('button'); ok.type = 'button'; ok.className = 'wtp-ok'; ok.textContent = 'تطبيق الثيم';
      var no = document.createElement('button'); no.type = 'button'; no.className = 'wtp-no'; no.textContent = 'إلغاء المعاينة';
      bar.append(msg, ok, no);
      var cards = {}, picked = null;
      function mark() {
        var saved = state.applied;
        THEMES.forEach(function (t) {
          var c = cards[t.id]; c.setAttribute('aria-pressed', String((picked || saved) === t.id));
          var tag = c.querySelector('.wtp-tag'); if (tag) tag.hidden = saved !== t.id;
        });
      }
      THEMES.forEach(function (t) {
        var v = t.v, c = document.createElement('button'); c.type = 'button'; c.className = 'wtp-card'; cards[t.id] = c;
        c.setAttribute('aria-label', t.name + ' — ' + t.en);
        var mini = document.createElement('div'); mini.className = 'wtp-mini';
        mini.style.background = t.glass ? 'linear-gradient(150deg,#3b2f8f,#0f5aa8 60%,#7a2f9a)' : v.bg;
        mini.innerHTML = '<b style="background:' + v.mut + '"></b><i class="o" style="background:' + v.inb + ';border:1px solid ' + v.line + '"></i><i class="m" style="background:linear-gradient(90deg,' + v.me1 + ',' + v.me2 + ')"></i><i class="o" style="background:' + v.inb + ';width:44%;border:1px solid ' + v.line + '"></i>';
        var nm = document.createElement('div'); nm.className = 'wtp-name';
        var l = document.createElement('div'), sp = document.createElement('span'), sm = document.createElement('small');
        sp.textContent = t.name; sm.textContent = t.en; l.append(sp, sm); nm.append(l);
        var tag = document.createElement('em'); tag.className = 'wtp-tag'; tag.style.fontStyle = 'normal'; tag.textContent = 'الحالي'; tag.hidden = true;
        c.append(mini, nm, tag);
        c.onclick = function () {
          if (t.id === state.applied && !picked) { return; }
          picked = t.id; API.preview(t.id);
          if (t.id === state.applied) { picked = null; API.cancelPreview(); bar.hidden = true; mark(); return; }
          msg.textContent = 'معاينة: ' + t.name + ' — لم يُحفظ بعد'; bar.hidden = false; mark();
        };
        grid.append(c);
      });
      ok.onclick = function () {
        if (!picked) return; var t = byId(picked); API.save(uid, picked); picked = null; bar.hidden = true; mark();
        say('تم تطبيق ثيم ' + t.name, 'ok'); if (opts.onApply) opts.onApply(t);
      };
      no.onclick = function () { picked = null; API.cancelPreview(); bar.hidden = true; mark(); };
      wrap.append(note, grid, bar); mark();
      return wrap;
    }
  };
  window.WASLTheme = API;

  // يمنع وميض الثيم على شاشة الدخول: آخر ثيم استُخدم على هذا الجهاز (لا يحدد ثيم أي حساب)
  try { var last = localStorage.getItem(LAST_KEY); state.applied = byId(last || DEFAULT_ID).id; } catch (_) { state.applied = DEFAULT_ID; }
  document.documentElement.setAttribute('data-wtheme', state.applied);
  metaColor(byId(state.applied));
})();
