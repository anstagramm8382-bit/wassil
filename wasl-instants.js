/* WASL 2.16: الصور الفورية */
(function () {
  const button = (text, fn, cls) => { const b = el('button', cls || 'btn', text); b.type = 'button'; b.onclick = fn; return b; };
  const fail = e => toast(/wasl_instant|wasl_open|wasl_send|Bucket/i.test(e.message || '') ? 'الصور الفورية غير مفعّلة بعد على الخادم' : fe(e), 'err');
  async function profiles(ids) {
    if (!ids.length) return new Map();
    const { data } = await sb.from('wasl_profiles').select('id,username,display_name,avatar_url').in('id', ids);
    return new Map((data || []).map(p => [p.id, p]));
  }

  async function view(row) {
    const { data: path, error } = await sb.rpc('wasl_open_instant', { p_id: row.id });
    if (error) return fail(error);
    if (!path) return toast('انتهت هذه الصورة', 'err');
    const res = await sb.storage.from('wasl-instants').download(path);
    if (res.error) return fail(res.error);
    const url = URL.createObjectURL(res.data), layer = el('div'), img = el('img');
    layer.style.cssText = 'position:fixed;inset:0;z-index:99999;background:#000;display:grid;place-items:center';
    img.style.cssText = 'max-width:100%;max-height:100%'; img.src = url; layer.append(img);
    const end = () => { clearTimeout(timer); layer.remove(); URL.revokeObjectURL(url); };
    const timer = setTimeout(end, 10000); layer.onclick = end; document.body.append(layer);
  }

  async function chooseAndSend(blob, done) {
    const [a, b] = await Promise.all([
      sb.from('wasl_follows').select('following_id').eq('follower_id', me.id),
      sb.from('wasl_follows').select('follower_id').eq('following_id', me.id)
    ]);
    if (a.error || b.error) return fail(a.error || b.error);
    const followers = new Set(b.data.map(x => x.follower_id));
    const people = await profiles(a.data.map(x => x.following_id).filter(id => followers.has(id)));
    if (!people.size) return toast('لا يوجد متابعون متبادلون بعد', 'err');
    modal((sh, close) => {
      sh.append(el('h3', '', 'إرسال إلى'));
      const boxes = [...people.values()].map(p => {
        const row = el('label'), box = el('input'); box.type = 'checkbox'; box.value = p.id;
        row.style.cssText = 'display:flex;gap:10px;align-items:center;padding:6px';
        row.append(box, avatar(p, 36), el('span', '', dispName(p))); sh.append(row); return box;
      });
      const send = button('إرسال', async () => {
        const to = boxes.filter(x => x.checked).map(x => x.value);
        if (!to.length || to.length > 30) return toast('اختر من 1 إلى 30 شخصاً', 'err');
        send.disabled = true;
        const path = me.id + '/' + crypto.randomUUID() + '.jpg';
        let res = await sb.storage.from('wasl-instants').upload(path, blob, { contentType: 'image/jpeg' });
        if (!res.error) res = await sb.rpc('wasl_send_instant', { p_path: path, p_to: to });
        if (res.error) { send.disabled = false; return fail(res.error); }
        close(); done(); toast('تم إرسال الصورة', 'ok');
      });
      sh.append(send, button('إلغاء', close, 'btn sec'));
    }, true);
  }

  function camera() {
    let stream, closed = false, facing = 'environment';
    const stop = () => stream && stream.getTracks().forEach(t => t.stop());
    modal((sh, close) => {
      const video = el('video'), canvas = el('canvas'), acts = el('div', 'acts');
      video.autoplay = video.muted = video.playsInline = true; canvas.hidden = true;
      video.style.cssText = canvas.style.cssText = 'width:100%;max-height:60vh;border-radius:14px;background:#000';
      const finish = () => { closed = true; stop(); close(); };
      async function start() {
        stop();
        try {
          stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: facing } });
          if (closed) return stop();
          video.srcObject = stream;
        } catch (_) { toast('تعذر فتح الكاميرا، تأكد من الإذن', 'err'); }
      }
      const live = on => {
        video.hidden = !on; canvas.hidden = on;
        acts.replaceChildren(...(on ? [
          button('التقاط', () => {
            if (!video.videoWidth) return;
            const k = Math.min(1, 1440 / Math.max(video.videoWidth, video.videoHeight));
            canvas.width = video.videoWidth * k; canvas.height = video.videoHeight * k;
            canvas.getContext('2d').drawImage(video, 0, 0, canvas.width, canvas.height);
            live(false);
          }),
          button('قلب الكاميرا', () => { facing = facing === 'user' ? 'environment' : 'user'; start(); }, 'btn sec')
        ] : [
          button('اختيار المستلمين', () => canvas.toBlob(blob => chooseAndSend(blob, finish), 'image/jpeg', .85)),
          button('إعادة', () => live(true), 'btn sec')
        ]), button('إغلاق', finish, 'btn sec'));
      };
      sh.append(el('h3', '', 'صورة فورية'), video, canvas, acts); live(true); start();
    }, true, () => { closed = true; stop(); });
  }

  async function inbox() {
    const { data, error } = await sb.from('wasl_instants').select('id,sender_id,created_at').is('viewed_at', null).order('created_at', { ascending: false }).limit(30);
    if (error) return fail(error);
    const people = await profiles([...new Set(data.map(x => x.sender_id))]);
    modal((sh, close) => {
      sh.append(el('h3', '', 'الصور الفورية'), button('التقاط صورة', () => { close(); camera(); }));
      data.forEach(r => sh.append(button('صورة من ' + dispName(people.get(r.sender_id)) + '، تُشاهد مرة واحدة', () => { close(); view(r); }, 'btn sec')));
      if (!data.length) sh.append(el('div', 'pfx-empty', 'لا توجد صور جديدة.'));
      sh.append(button('إغلاق', close, 'btn sec'));
    }, true);
  }

  async function storiesHub() {
    if (!me) return toast('سجّل الدخول أولاً', 'err');
    let sheet;
    const close = modal((sh) => {
      sheet = sh;
      sh.classList.add('wasl-story-hub');
      sh.style.cssText = 'width:min(100%,560px);max-height:92dvh;overflow:auto;padding:18px;border-radius:24px';
      sh.append(el('h3', '', 'الصور الفورية والقصص'));
      sh.append(el('div', 'mut', 'قصصك وقصص المستخدمين — تختفي بعد 24 ساعة'));
      sh.append(el('div', 'pfx-note', 'جارٍ تحميل القصص…'));
    }, true);
    await loadStories();
    if (!sheet || !sheet.isConnected) return;
    const paint = () => {
      if (!sheet.isConnected) return;
      const title = sheet.querySelector('h3');
      const note = sheet.querySelector('.mut');
      sheet.replaceChildren(title, note);
      const actions = el('div', 'wasl-story-hub-actions');
      actions.append(
        button('＋ نشر قصة', () => { close(); openStoryComposer(); }),
        button('📷 تصوير قصة', () => { close(); openStoryCamera(); }, 'btn sec')
      );
      sheet.append(actions);
      const grid = el('div', 'wasl-story-hub-grid');
      const mine = SG.findIndex(group => group[0].user_id === me.id);
      const makeCard = (group, index, own) => {
        const story = group && group[0];
        const user = own ? prof : (story?.profiles || PP.get(story?.user_id) || { username: 'مستخدم' });
        const card = el('button', 'wasl-story-hub-card');
        card.type = 'button';
        const ring = el('span', 'wasl-story-hub-ring' + (own ? ' own' : ''));
        ring.append(avatar(user, 62));
        if (own && !group) ring.append(el('i', 'wasl-story-hub-plus', '+'));
        card.append(ring, el('b', '', own ? 'قصتي' : dispName(user)));
        card.append(el('small', '', group ? group.length + ' قصة' : 'أضف أول قصة'));
        card.onclick = () => {
          close();
          if (group) openStory(index, 0);
          else openStoryComposer();
        };
        grid.append(card);
      };
      makeCard(mine >= 0 ? SG[mine] : null, mine, true);
      SG.forEach((group, index) => {
        if (group[0].user_id !== me.id) makeCard(group, index, false);
      });
      if (!SG.length) grid.append(el('div', 'pfx-empty', 'ماكو قصص منشورة حالياً. انشر أول قصة وابدأ!'));
      sheet.append(el('div', 'sec-h', 'قصص المستخدمين'), grid);
      const privateBox = el('div', 'wasl-story-hub-private');
      privateBox.append(el('b', '', 'الصور الخاصة'), el('small', '', 'إرسال صورة لشخص محدد تُفتح مرة واحدة'));
      privateBox.append(
        button('الوارد الخاص', () => { close(); inbox(); }, 'btn sec'),
        button('إرسال صورة خاصة', () => { close(); camera(); }, 'btn sec')
      );
      sheet.append(privateBox, button('إغلاق', close, 'btn sec'));
    };
    paint();
  }

  const style = document.createElement('style');
  style.textContent = `
    .wasl-story-hub-actions{display:flex;gap:8px;flex-wrap:wrap;margin:14px 0}
    .wasl-story-hub-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(92px,1fr));gap:14px;margin:12px 0 18px}
    .wasl-story-hub-card{min-width:0;display:flex;flex-direction:column;align-items:center;gap:5px;padding:10px 5px;border:1px solid var(--line);border-radius:16px;background:var(--sf);color:var(--tx);font:inherit}
    .wasl-story-hub-card b{font-size:12px;max-width:100%;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
    .wasl-story-hub-card small{font-size:10px;color:var(--mut)}
    .wasl-story-hub-ring{position:relative;width:70px;height:70px;padding:3px;border-radius:50%;display:grid;place-items:center;background:linear-gradient(135deg,#00d4ff,#8b5cf6,#ff4da6)}
    .wasl-story-hub-ring>div{border:3px solid var(--bg);border-radius:50%;overflow:hidden}
    .wasl-story-hub-ring.own{background:linear-gradient(135deg,#e52ad7,#7738ed)}
    .wasl-story-hub-plus{position:absolute;inset-inline-end:0;bottom:0;width:23px;height:23px;border-radius:50%;display:grid;place-items:center;background:var(--pri);color:#fff;border:2px solid var(--bg);font-style:normal;font-weight:900}
    .wasl-story-hub-private{display:flex;flex-wrap:wrap;align-items:center;gap:8px;padding:12px;border:1px solid var(--line);border-radius:16px;background:var(--sf)}
    .wasl-story-hub-private b{width:100%}.wasl-story-hub-private small{width:100%;color:var(--mut)}
  `;
  document.head.append(style);

  const top = el('button', 'ibtn'); top.type = 'button'; top.setAttribute('aria-label', 'الصور الفورية والقصص'); top.title = 'الصور الفورية والقصص'; top.append(ic('camera')); top.onclick = storiesHub;
  $('notifTopBtn').after(top);
})();
