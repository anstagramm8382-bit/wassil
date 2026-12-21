/* WASL 2.15: طبقة واجهة فوق الكود الحالي، بدون تغيير في قاعدة البيانات */
(function () {
  const sprite = document.getElementById('i-home').parentNode;
  sprite.insertAdjacentHTML('beforeend', '<symbol id="i-bookmark" viewBox="0 0 24 24"><path d="M6 3h12v18l-6-4-6 4z"/></symbol>');
  const COLS = 'id,author_id,body,media_path,created_at';
  const saveKey = () => 'wasl-saved-' + me.id;
  const saved = () => { try { return JSON.parse(localStorage.getItem(saveKey())) || []; } catch (_) { return []; } };
  const myself = () => ({ ...prof, id: me.id });

  const basePost = feedPostNode;
  feedPostNode = function (po, u, refresh) {
    const d = basePost(po, u, refresh), foot = d.querySelector('.wf-foot');
    const body = d.querySelector('.wf-body');
    if (body) body.remove();
    const mark = el('button', 'wf-act ws-save' + (saved().includes(po.id) ? ' on' : ''));
    mark.type = 'button'; mark.setAttribute('aria-label', 'حفظ'); mark.append(ic('bookmark'));
    mark.onclick = () => {
      const s = saved(), on = !s.includes(po.id);
      try { localStorage.setItem(saveKey(), JSON.stringify(on ? [po.id, ...s] : s.filter(x => x !== po.id))); }
      catch (_) { return toast('تعذر الحفظ على هذا الجهاز', 'err'); }
      mark.classList.toggle('on', on);
    };
    foot.append(mark);
    const count = foot.querySelector('.wf-like span');
    if (count) {
      const likes = el('div', 'ws-likes'), draw = () => { likes.textContent = count.textContent + ' إعجاب'; };
      draw(); new MutationObserver(draw).observe(count, { childList: true }); d.append(likes);
    }
    if (po.body) { const c = el('p', 'ws-cap'); c.append(el('b', '', dispName(u)), document.createTextNode(po.body)); d.append(c); }
    return d;
  };

  async function openPost(po, after) {
    let u = po.author_id === me.id ? myself() : PP.get(po.author_id);
    if (!u) { const r = await sb.from('wasl_profiles').select('id,username,display_name,avatar_url,is_verified,friend_id').eq('id', po.author_id).maybeSingle(); u = r.data || { id: po.author_id }; PP.set(u.id, u); }
    await loadSocial([po.id]);
    modal((sh, close) => {
      sh.append(feedPostNode(po, u, () => { close(); after && after(); }));
      const x = el('button', 'btn sec', 'إغلاق'); x.type = 'button'; x.onclick = close; sh.append(x);
    }, true);
  }

  function grid(posts, after, empty) {
    if (!posts.length) return el('div', 'pfx-empty', empty);
    const g = el('div', 'ws-grid');
    posts.forEach(po => {
      const c = el('button', 'ws-cell'); c.type = 'button'; c.setAttribute('aria-label', 'فتح المنشور');
      if (po.media_path) {
        const video = /\.(mp4|webm|mov)$/i.test(po.media_path), m = el(video ? 'video' : 'img');
        if (video) { m.muted = true; m.preload = 'metadata'; } else m.loading = 'lazy';
        m.src = pub('wasl-covers', po.media_path); c.append(m);
      } else c.textContent = (po.body || '').slice(0, 60);
      c.onclick = () => openPost(po, after);
      g.append(c);
    });
    return g;
  }

  const explore = el('div', 'page hide'); explore.id = 'p-explore';
  $('p-reels').before(explore);
  async function renderExplore() {
    const q = el('input', 'ws-search'), users = el('div'), box = el('div', '', 'جارٍ التحميل…');
    q.placeholder = 'ابحث عن حساب…'; explore.replaceChildren(q, users, box);
    let timer, token = 0;
    q.oninput = () => {
      clearTimeout(timer);
      timer = setTimeout(async () => {
        const t = ++token, { data } = await searchProfiles(q.value, 15, true);
        if (t !== token) return;
        users.replaceChildren(...(data || []).map(u => {
          const b = el('button', 'ws-user'); b.type = 'button'; b.append(avatar(u, 42), el('b', '', dispName(u)));
          b.onclick = () => userCard(u); return b;
        }));
        box.classList.toggle('hide', !!q.value.trim());
      }, 300);
    };
    const { data, error } = await sb.from('wasl_posts').select(COLS).not('media_path', 'is', null).order('created_at', { ascending: false }).limit(60);
    box.replaceChildren(error ? el('div', 'pfx-empty', fe(error)) : grid(data || [], renderExplore, 'تابع حسابات لتظهر صورها هنا.'));
  }

  renderPostsPane = async function (pane) {
    const seg = el('div', 'ws-seg'), box = el('div');
    const tabs = ['منشوراتي', 'المحفوظة'].map((name, i) => { const b = el('button', '', name); b.type = 'button'; b.onclick = () => show(i); seg.append(b); return b; });
    async function show(i) {
      tabs.forEach((b, k) => b.classList.toggle('on', k === i));
      box.replaceChildren(el('div', 'pfx-note', 'جارٍ التحميل…'));
      let res = { data: [] };
      if (i === 0) res = await loadPosts(me.id);
      else if (saved().length) res = await sb.from('wasl_posts').select(COLS).in('id', saved());
      box.replaceChildren(res.error ? el('div', 'pfx-empty', fe(res.error)) : grid(res.data || [], () => show(i), i ? 'لا توجد منشورات محفوظة.' : 'لا توجد منشورات بعد.'));
    }
    pane.replaceChildren(seg, box); await show(0);
  };

  const nav5 = $('bnav'), find = n => nav5.querySelector('[data-n="' + n + '"]');
  function navButton(n, icon, label, fn) {
    const b = el('button'); b.type = 'button'; b.dataset.n = n; b.setAttribute('aria-label', label); b.append(ic(icon)); b.onclick = fn; return b;
  }
  find('reels').before(
    navButton('explore', 'search', 'استكشاف', () => setNav('explore')),
    navButton('new', 'plus', 'إنشاء', () => menu('إنشاء', [
      { icon: 'plus', label: 'منشور', fn: () => openFeedComposer(async () => { FEED_BUSY = false; setNav('feed'); }).click() },
      { icon: 'video', label: 'قصة', fn: () => openStoryComposer() }
    ]))
  );

  function topButton(id, icon, label, fn) {
    const b = el('button', 'ibtn'); b.type = 'button'; b.id = id; b.setAttribute('aria-label', label); b.append(ic(icon)); b.onclick = fn;
    $('notifTopBtn').after(b); return b;
  }
  topButton('wsContacts', 'users', 'جهاتي', () => setNav('contacts'));
  const msg = topButton('wsMsg', 'msg', 'المحادثات', () => setHomeView('all'));
  const unread = $('unreadTotal'), badge = el('span');
  const sync = () => { badge.className = unread.className; badge.textContent = unread.textContent; };
  msg.append(badge); sync();
  new MutationObserver(sync).observe(unread, { attributes: true, childList: true });

  const baseNav = setNav;
  setNav = function (n) {
    baseNav(n);
    explore.classList.toggle('hide', n !== 'explore');
    if (n === 'explore' && me) renderExplore();
  };
})();
