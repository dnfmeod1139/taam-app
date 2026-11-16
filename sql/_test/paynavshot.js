// ═══════════════════════════════════════════════════════════════
// 앱 결제 내비게이션(1.04)과 함께 나가는 index.html · www/error.html — 2026-11-16 적대 리뷰 3차
//   ① PUSHRACE — 결제 페이지(카카오페이·카드사 — 1.04 부터 앱 안)에 있는 동안 누른 푸시 탭은 Capacitor 가 쌓아 두었다가
//      successUrl(?toss_pay=success…) 페이지가 리스너를 다는 순간 재생한다(Capacitor 8.6.2 retainUntilConsumed).
//      종전 핸들러는 그 자리에서 location.href 로 옮겨 _tossHandleReturn 의 승인(1.2초 뒤)이 영영 안 나갔다.
//      ⇒ 승인 요청(toss-confirm)이 먼저 나가고, 그 뒤에 푸시 주소로 옮겨야 한다(버리지도 않는다).
//      통제: 결제 복귀가 아니면 푸시는 바로 옮긴다.
//   ② APPLINK-PATHS — appUrlOpen 으로 온 루트 링크(?invite= · ?ticket=)를 그 주소로 다시 연다(종전엔 버려 첫 화면만).
//      결제 복귀 링크는 종전 처리 · /pay/ 같은 다른 경로는 건드리지 않는다 · 결제 확인 중이면 열지 않는다.
//   ③ error.html?pay=1 — 「이전 화면으로 · 결제 계속」이 첫 버튼(iOS 1.04 결제 페이지 연결 실패) · 그 밖은 종전 그대로.
//
//   가짜 Capacitor 는 Capacitor 8.6.2 순서를 옮겼다: 리스너가 없을 때 온 이벤트는 쌓였다가 그 이벤트의 첫 리스너가 붙는 순간
//   재생된다(Plugin.addEventListener → sendRetainedArgumentsForEvent). 처음 문서에서만 쌓는다(재생은 한 번).
//   네트워크는 막는다 — supabase 는 가짜 응답(toss-confirm 은 200), 나머지는 abort.
// 실행: NODE_PATH=/opt/node-tools/node_modules node sql/_test/paynavshot.js [index.html] [error.html]
// ═══════════════════════════════════════════════════════════════
const { chromium } = require('playwright-core');
const http = require('http'), fs = require('fs'), path = require('path');
const ROOT = path.resolve(__dirname, '..', '..');
const IDX = process.argv[2] || path.join(ROOT, 'index.html');
const ERR = process.argv[3] || path.join(ROOT, 'www/error.html');
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'application/javascript', '.json': 'application/json', '.css': 'text/css', '.png': 'image/png', '.svg': 'image/svg+xml' };
let fails = 0;
const ok = (n, c, d) => { console.log((c ? '✅ ' : '❌ ') + n + (d ? '  · ' + d : '')); if (!c) fails++; };

const srv = http.createServer((req, res) => {
  let u = decodeURIComponent(req.url.split('?')[0]); if (u === '/') u = '/index.html';
  if (u === '/__prev') { res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }); return res.end('<!doctype html><p>결제 페이지(흉내)</p>'); }
  const f = u === '/index.html' ? IDX : (u === '/error.html' ? ERR : path.join(ROOT, u));
  if (!fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'Content-Type': MIME[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(res);
});
const OID = 'taamtkt_1763262000000_12345', PK = 'tviva20261116abcDEF_12-xy';
const UID = '11111111-1111-4111-8111-111111111111';
const b64u = o => Buffer.from(JSON.stringify(o)).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');
const NOW = Math.floor(Date.now() / 1000);
const JWT = b64u({ alg: 'HS256', typ: 'JWT' }) + '.' + b64u({ sub: UID, role: 'authenticated', aud: 'authenticated', exp: NOW + 3600, iat: NOW }) + '.c2ln';
const USER = { id: UID, aud: 'authenticated', role: 'authenticated', email: 'member@example.com', app_metadata: {}, user_metadata: {}, created_at: '2026-01-01T00:00:00Z' };
const SESS = { access_token: JWT, refresh_token: 'rt', token_type: 'bearer', expires_in: 3600, expires_at: NOW + 3600, user: USER };

(async () => {
  await new Promise(r => srv.listen(0, '127.0.0.1', r));
  const BASE = 'http://127.0.0.1:' + srv.address().port;
  const br = await chromium.launch({ executablePath: '/opt/pw-browsers/chromium' });

  // retained: { 'Plugin:event': [data] } — 처음 문서에서만 · watch: 문서 이동을 적을 주소 정규식
  async function run(startPath, retained, watch, waitMs, preset) {
    const ctx = await br.newContext({ viewport: { width: 390, height: 844 }, locale: 'ko-KR', serviceWorkers: 'block',
      userAgent: 'Mozilla/5.0 (Linux; Android 14; SM-S921N) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Mobile Safari/537.36 TAAM/1.04(1040)' });
    const pg = await ctx.newPage();
    const ev = []; let t0 = 0;
    const rec = (k) => ev.push({ k, t: Date.now() - t0 });
    await pg.exposeBinding('__rec', (_s, k) => rec(k));
    await pg.route('**/*', route => {
      const rq = route.request(), u = rq.url();
      if (u.startsWith(BASE)) {
        if (rq.resourceType() === 'document' && ev.length && watch.test(u.replace(BASE, ''))) rec('NAV ' + u.replace(BASE, ''));
        return route.continue();
      }
      const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': 'GET,POST,OPTIONS,PATCH' };
      const J = b => route.fulfill({ status: 200, headers: Object.assign({ 'content-type': 'application/json' }, cors), body: b });
      if (/supabase\.co/.test(u)) {
        if (rq.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: cors });
        if (/\/functions\/v1\/toss-confirm/.test(u)) { rec('toss-confirm REQUEST'); return new Promise(r => setTimeout(r, 350)).then(() => J('{"ok":true}')); }   // 실제 승인은 네트워크 왕복(수백 ms)
        if (/\/auth\/v1\/user/.test(u)) return J(JSON.stringify(USER));
        if (/\/auth\/v1\/token/.test(u)) return J(JSON.stringify(SESS));
        if (/\/auth\/v1\//.test(u)) return J('{}');
        return J('[]');
      }
      return route.abort();
    });
    await pg.addInitScript(a => {
      const first = !sessionStorage.getItem('__h'); sessionStorage.setItem('__h', '1');
      if (first) try { localStorage.setItem('sb-edfsmzbcixfnqabrsvut-auth-token', JSON.stringify(a.sess)); } catch (e) {}
      const retained = first ? JSON.parse(JSON.stringify(a.retained || {})) : {};
      function mk(name, extra) {
        const base = {
          addListener(ev, cb) {
            const key = name + ':' + ev, q = retained[key] || []; delete retained[key];
            q.forEach(d => setTimeout(() => { try { window.__rec && __rec('replay ' + key); cb(d); } catch (e) {} }, 2));
            return Promise.resolve({ remove: () => Promise.resolve() });
          },
          removeAllListeners: () => Promise.resolve()
        };
        return new Proxy(Object.assign(base, extra || {}), { get(o, k) { if (k in o) return o[k]; if (k === 'then') return undefined; return () => Promise.resolve({}); } });
      }
      const P = { App: mk('App'), TaamPayNav: mk('TaamPayNav'), SplashScreen: mk('SplashScreen'), StatusBar: mk('StatusBar'), SocialLogin: mk('SocialLogin'),
        PushNotifications: mk('PushNotifications', { requestPermissions: () => Promise.resolve({ receive: 'granted' }), checkPermissions: () => Promise.resolve({ receive: 'granted' }), register: () => Promise.resolve() }) };
      window.Capacitor = { isNativePlatform: () => true, getPlatform: () => 'android', Plugins: P, isPluginAvailable: n => n in P, registerPlugin: n => P[n] || mk(n), convertFileSrc: u => u };
      if (a.preset) try { (new Function(a.preset))(); } catch (e) {}
      const iv = setInterval(() => {
        if (typeof window._tossConfirmPayment === 'function' && !window._tossConfirmPayment.__p) {
          const real = window._tossConfirmPayment; const f = function () { window.__rec && __rec('_tossConfirmPayment called'); return real.apply(this, arguments); };
          f.__p = 1; window._tossConfirmPayment = f; clearInterval(iv);
        }
      }, 2);
    }, { retained, sess: SESS, preset: preset || '' });
    t0 = Date.now(); rec('goto ' + startPath);
    await pg.goto(BASE + startPath, { waitUntil: 'commit' });
    await pg.waitForTimeout(waitMs);
    let code = null; try { code = await pg.evaluate(() => { const i = document.getElementById('codeInput'); return i ? i.value : null; }); } catch (e) {}
    await ctx.close();
    return { ev, code };
  }
  const first = (E, re) => E.find(e => re.test(e.k));
  const show = (name, E) => console.log('   ' + name + ': ' + E.map(e => e.t + 'ms ' + e.k).join(' | '));

  // ① PUSHRACE
  const RET = '/?toss_pay=success&paymentKey=' + PK + '&orderId=' + OID + '&amount=400000';
  const PUSH = { 'PushNotifications:pushNotificationActionPerformed': [{ actionId: 'tap', notification: { data: { url: '/?ticket=777', category: 'ticket_restock' } } }] };
  const A = (await run(RET, PUSH, /ticket=777/, 6500)).ev; show('결제 복귀 + 쌓인 푸시', A);
  const rq = first(A, /toss-confirm REQUEST/), nav = first(A, /^NAV/), rp = first(A, /replay PushNotifications/);
  ok('PUSHRACE① 쌓인 푸시가 재생된다(전제)', !!rp);
  ok('PUSHRACE② 승인 요청(toss-confirm)이 나간다', !!rq, rq ? rq.t + 'ms' : '안 나감');
  ok('PUSHRACE③ 푸시 주소로는 승인 요청 뒤에 옮긴다(버리지 않는다)', !!nav && !!rq && nav.t >= rq.t, nav ? nav.t + 'ms' : '이동 없음');
  const B = (await run('/', PUSH, /ticket=777/, 4000)).ev; show('결제 복귀 없음 + 쌓인 푸시', B);
  const navB = first(B, /^NAV/), rpB = first(B, /replay PushNotifications/);
  ok('PUSHRACE④ (통제) 결제 복귀가 아니면 푸시는 바로 옮긴다', !!navB && !!rpB && navB.t - rpB.t < 600, navB && rpB ? (navB.t - rpB.t) + 'ms 뒤' : '이동 없음');

  // ② APPLINK
  const L = url => ({ 'App:appUrlOpen': [{ url }] });
  const C1 = await run('/', L('https://playtaam.com/?invite=G1234567'), /invite=G1234567/, 5000); show('App Link ?invite=', C1.ev);
  ok('APPLINK① 루트 초대 링크 → 그 주소로 다시 연다', !!first(C1.ev, /^NAV \/\?invite=G1234567/));
  ok('APPLINK② 다시 열린 화면이 초대 코드를 채운다(종전 _autoFillInviteFromUrl)', C1.code === 'G1234567', 'codeInput=' + C1.code);
  const C2 = await run('/', L('https://taam-app.vercel.app/?ticket=1789'), /ticket=1789/, 3500); show('App Link ?ticket=', C2.ev);
  ok('APPLINK③ 루트 회차 링크 → 그 주소로 다시 연다', !!first(C2.ev, /^NAV \/\?ticket=1789/));
  const C3 = await run('/', L('https://taam-app.vercel.app/pay/?t=abc'), /pay|t=abc/, 3000);
  ok('APPLINK④ /pay/ 같은 다른 경로는 건드리지 않는다(앱은 그 링크를 받지 않는다 — 브라우저)', !first(C3.ev, /^NAV/));
  const C4 = await run('/', L('https://evil.example/?invite=X1'), /invite/, 3000);
  ok('APPLINK⑤ 남의 호스트는 열지 않는다', !first(C4.ev, /^NAV/));
  const C5 = await run('/', L('https://taam-app.vercel.app/?invite=G7654321'), /invite=G7654321/, 3000, 'window._tossReturnPendingAt = Date.now();');
  ok('APPLINK⑥ 결제 확인 중이면 열지 않는다(결제키를 잃지 않게)', !first(C5.ev, /^NAV/));
  const C6 = await run('/', L('https://taam-app.vercel.app/?toss_pay=fail&code=USER_CANCEL&orderId=' + OID), /toss_pay/, 3000);
  ok('APPLINK⑦ 결제 복귀 링크는 종전 처리(다시 열지 않음)', !first(C6.ev, /^NAV/));

  // ③ error.html?pay=1
  const ctx = await br.newContext({ viewport: { width: 390, height: 844 } }); const pg = await ctx.newPage();
  await pg.route('**/*', r => r.request().url().startsWith(BASE) ? r.continue() : r.abort());
  async function err(q) {
    await pg.goto(BASE + '/__prev?' + Math.random());   // 앞 기록 하나(결제 페이지 흉내)
    await pg.goto(BASE + '/error.html' + q);
    return pg.evaluate(() => { const bs = [...document.querySelectorAll('button')].filter(b => getComputedStyle(b).display !== 'none'); return { t: (document.getElementById('t') || document.querySelector('h1')).textContent, order: bs.map(b => b.id), first: bs[0] && bs[0].textContent, firstCls: bs[0] && bs[0].className }; });
  }
  const e1 = await err('?pay=1');
  ok('ERROR① ?pay=1 → 「이전 화면으로 · 결제 계속」이 첫 버튼 · 「TAAM 첫 화면으로」가 아래', e1.order.join(',') === 'bk,rt' && /결제 계속/.test(e1.first) && e1.firstCls === '' && /결제 페이지/.test(e1.t), JSON.stringify(e1));
  const e2 = await err('');
  ok('ERROR② ?pay=1 없으면 종전 그대로(다시 시도가 첫 버튼)', e2.order.join(',') === 'rt,bk' && /다시 시도/.test(e2.first) && /TAAM 에 연결/.test(e2.t), JSON.stringify(e2));
  await pg.goto(BASE + '/__prev?b'); await pg.goto(BASE + '/error.html?pay=1');
  await Promise.all([pg.waitForURL(/__prev\?b/), pg.click('#bk')]);
  ok('ERROR③ 「이전 화면으로 · 결제 계속」 = 이전 화면(결제 페이지)으로', /__prev\?b/.test(pg.url()), pg.url().replace(BASE, ''));
  await ctx.close();

  await br.close(); srv.close();
  console.log('──────── 실패 ' + fails);
  process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(3); });
