// سدرة: service worker (offline basics, share-to-Wamda, push notifications)
const V = 'sukoon-v8';
const STATIC = /\/(fonts|images|tafsir|frames|adhan|js)\/|\.(png|jpg|jpeg|svg|webp|woff2?|ttf|mp3)$/;
const PRE = ['./', 'manifest.json', 'icon-192.png', 'icon-512.png', 'apple-touch-icon.png', 'quran.json', 'fonts/kfgqpc-hafs.ttf', 'duas.json', 'adiya.json', 'witr.json', 'fadail.json', 'ibadat.json', 'more.json', 'hisn.json', 'lib.json', 'quiz.json', 'stories.json', 'topics.json', 'dawah.json', 'clips.json', 'i18n.json', 'fonts/amiri-quran.woff2', 'fonts/scheherazade.woff2'];
const SKIP = /(version|ehsan|gold)\.json$|\/videos\//;
const keyOf = u => { const x = new URL(u); x.search = ''; x.hash = ''; return x.href; };
const precache = () => caches.open(V).then(c => Promise.all(PRE.map(f => fetch(f, { cache: 'reload' }).then(r => r.ok && !r.redirected && c.put(keyOf(new URL(f, self.registration.scope).href), r)).catch(() => {}))));
self.addEventListener('install', e => { self.skipWaiting(); e.waitUntil(precache()); });
self.addEventListener('message', e => { if (e.data === 'precache') e.waitUntil(precache().then(() => { if (e.source) e.source.postMessage('precached'); })); });
self.addEventListener('activate', e => { e.waitUntil((async () => { const ks = await caches.keys(); await Promise.all(ks.filter(k => k.startsWith('sukoon-') && k !== V && k !== 'sukoon-share' && k !== 'sukoon-dl').map(k => caches.delete(k))); await self.clients.claim(); })()); });
// network first (gives up after a few seconds on a weak connection), then the saved copy
const netFirst = async (req, key, ms) => {
  const c = await caches.open(V);
  const net = fetch(req.mode === 'navigate' ? new Request(req.url, { cache: 'no-cache', credentials: 'same-origin' }) : new Request(req, { cache: 'no-cache' })).then(r => { if (r.ok && r.type !== 'opaque' && !r.redirected) c.put(key, r.clone()); return r; });
  const hit = () => c.match(key) .then(h => h || caches.match(key, { ignoreSearch: true }));
  try { return await Promise.race([net, new Promise((_, rj) => setTimeout(() => rj(0), ms))]); }
  catch { const h = await hit(); if (h) return h; return net; }
};
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method === 'POST' && u.searchParams.has('share-target')) {
    e.respondWith((async () => { try { const fd = await e.request.formData(); const f = fd.get('video'); if (f && f.size) { const c = await caches.open('sukoon-share'); await c.put('./__shared-video', new Response(f, { headers: { 'Content-Type': f.type || 'video/mp4', 'X-Name': encodeURIComponent(f.name || 'video.mp4') } })); } } catch (err) {} return Response.redirect('./?shared=1#/reels', 303); })());
    return;
  }
  if (e.request.method !== 'GET' || u.origin !== location.origin || e.request.headers.has('range')) return;
  if (e.request.mode === 'navigate') { const home = keyOf(new URL('./', self.registration.scope).href), root = /^\/(index\.html)?$/.test(u.pathname); e.respondWith(root ? netFirst(e.request, home, 4000) : netFirst(e.request, keyOf(e.request.url), 4000).catch(() => caches.match(home))); return; }
  if (SKIP.test(u.pathname)) return;
  if (STATIC.test(u.pathname)) { e.respondWith(caches.match(e.request, { ignoreSearch: true }).then(hit => hit || fetch(e.request).then(r => { if (r.ok) { const cp = r.clone(); caches.open(V).then(c => c.put(keyOf(e.request.url), cp)); } return r; }))); return; }
  if (/\.json$/.test(u.pathname)) e.respondWith(netFirst(e.request, keyOf(e.request.url), 3500));
});
self.addEventListener('push', e => {
  let d = {}; try { d = e.data ? e.data.json() : {}; } catch { d = { title: 'سدرة', body: e.data ? e.data.text() : '' }; }
  // نفس التنبيه إذا وصل مرتين خلال ربع ساعة ما يرن مرة ثانية
  e.waitUntil((async () => { let dup = false; let quiet = false; try { const qr = await (await caches.open('sukoon-share')).match('./__quiet'); const qo = qr ? await qr.json() : {}; let qh = false; if (qo.h && qo.a && qo.b && qo.a !== qo.b) { const d0 = new Date(), m = String(d0.getHours()).padStart(2, '0') + ':' + String(d0.getMinutes()).padStart(2, '0'); qh = qo.a < qo.b ? m >= qo.a && m < qo.b : m >= qo.a || m < qo.b; } quiet = !!(qo.q || qh) && !/^(adhan|iqama|suhoor|iftar|test)/.test(d.tag || ''); } catch (err) {} try { const c = await caches.open('sukoon-share'), k = (d.tag || '') + '|' + (d.title || ''), r = await c.match('./__lastpush'), L = (r ? await r.json() : []).filter(x => Date.now() - x.t < 9e5); dup = L.some(x => x.k === k) && !/^test/.test(d.tag || ''); L.push({ k, t: Date.now() }); await c.put('./__lastpush', new Response(JSON.stringify(L.slice(-20)))); } catch (err) {}
  // نقارن وقت الوصول بالجدول: نسجّله، وإذا تأخر الأذان نكتب متى أذّن فعلاً
  try { const c = await caches.open('sukoon-share'), now = Date.now(), pr = await c.match('./__plan'), P = pr ? await pr.json() : []; const m = P.filter(x => x[1] === d.tag && x[2] === d.title && x[0] <= now + 12e4 && now - x[0] < 6 * 36e5).sort((a, b) => b[0] - a[0])[0]; const late = m ? Math.round((now - m[0]) / 6e4) : 0;
    const gr = await c.match('./__plog'), G = gr ? await gr.json() : []; G.push({ n: d.title || 'سدرة', b: d.body || '', u: d.url || '', t: now, at: m ? m[0] : 0 }); await c.put('./__plog', new Response(JSON.stringify(G.slice(-60))));
    if (late >= 3 && /^adhan/.test(d.tag || '') && /^حان الآن وقت أذان /.test(d.title || '')) d.title = d.title.replace('حان الآن وقت أذان', 'أذّن') + ` قبل ${late.toLocaleString('ar-EG-u-nu-arab')} دقيقة`; } catch (err) {}
  await self.registration.showNotification(d.title || 'سدرة', { body: d.body || '', icon: 'icon-192.png', badge: 'icon-192.png', tag: d.tag || undefined, renotify: !!d.tag && !dup, silent: dup || quiet || undefined, dir: 'rtl', lang: 'ar', data: { url: d.url || './#/home' } }); })());
});
self.addEventListener('notificationclick', e => {
  e.notification.close(); const url = new URL((e.notification.data && e.notification.data.url) || './', self.registration.scope).href;
  e.waitUntil((async () => {
    const t = Date.now(), own = url.startsWith(self.registration.scope);
    // نحفظ المكان المطلوب: الآيفون أحياناً يفتح الموقع على الرئيسية، فالموقع يقرأه ويروح له
    if (own) try { const c = await caches.open('sukoon-share'); await c.put('./__ntf', new Response(JSON.stringify({ url, t }), { headers: { 'Content-Type': 'application/json' } })); } catch (err) {}
    if (!own) { await self.clients.openWindow(url); return; }
    const cs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const c of cs) { if (!c.url.startsWith(self.registration.scope)) continue; try { await c.focus(); } catch (err) {}
      // الموقع مفتوح: نفتح المكان بدون إعادة تحميل عشان الصوت ما ينقطع
      const ok = await new Promise(res => { const ch = new MessageChannel(); ch.port1.onmessage = () => res(true); setTimeout(() => res(false), 1500); try { c.postMessage({ ntf: url, t }, [ch.port2]); } catch (err) { res(false); } });
      if (!ok) await c.navigate(url).catch(() => {}); return; }
    await self.clients.openWindow(url); })());
});
// إذا ألغى المتصفح الاشتراك أو غيّره، نجدّده فوراً بنفس المفتاح، والموقع يرسل الجدول للاشتراك الجديد أول ما ينفتح
self.addEventListener('pushsubscriptionchange', e => {
  const opts = e.oldSubscription && e.oldSubscription.options;
  if (!opts || !opts.applicationServerKey) return;
  e.waitUntil(self.registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: opts.applicationServerKey }).catch(() => {}));
});
