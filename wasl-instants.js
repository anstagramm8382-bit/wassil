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

  const top = el('button', 'ibtn'); top.type = 'button'; top.setAttribute('aria-label', 'الصور الفورية'); top.append(ic('camera')); top.onclick = inbox;
  $('notifTopBtn').after(top);
})();
