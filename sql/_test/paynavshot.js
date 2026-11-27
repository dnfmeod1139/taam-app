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
//   2026-11-20 적대 리뷰 4차 — 아래 ④~⑨ 는 그 앞 판(cfda4d5)에서 ❌ 다.
//   ④ PIPE-01 — App Link 를 그대로 다시 열지 않는다: 허용 키·값만 다시 만든 주소 · 조각(#access_token=)·그 밖 매개변수(logout=1) 버림 ·
//      네이티브는 주소로 세션을 받지 않는다(detectSessionInUrl:false) — 저장된 세션이 남의 것으로 바뀌지 않는다
//   ⑤ PIPE-02 — 푸시 탭 주소도 같은 규칙(+ send-push 서버가 조각·토큰 매개변수를 버린다)
//   ⑥ PIPE-03 — 카드 등록 복귀의 빌링키 교환(toss-billing-issue)이 나가기 전에는 재생된 푸시·App Link 가 페이지를 옮기지 않는다
//   ⑦ PIPE-04 — 초대 링크: 코드 화면이 떠 있으면 그 자리에서 채움 · 로그인한 회원은 열지 않음
//   ⑧ RECREATE — 결제 내비게이션 앱의 결제가 다시 만들어진 WebView 로 끊기면 「결제가 끝나지 않았어요 · 다시 결제하기」
//   ⑨ error.html?pay=1&ret= — 「결제 확인 다시 시도」가 결제키 실은 복귀 주소를 다시 연다(그 모양일 때만)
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
// 공격자 계정(남의 토큰) — /auth/v1/user 는 토큰 주인을 돌려준다
const AID = '22222222-2222-4222-8222-222222222222';
const ATT_JWT = b64u({ alg: 'HS256', typ: 'JWT' }) + '.' + b64u({ sub: AID, role: 'authenticated', aud: 'authenticated', exp: NOW + 3600, iat: NOW }) + '.YXR0';
const ATT = { id: AID, aud: 'authenticated', role: 'authenticated', email: 'attacker@example.com', app_metadata: {}, user_metadata: {}, created_at: '2026-01-01T00:00:00Z' };
const TOKFRAG = 'access_token=' + ATT_JWT + '&refresh_token=attrt&expires_in=3600&expires_at=' + (NOW + 3600) + '&token_type=bearer';

(async () => {
  await new Promise(r => srv.listen(0, '127.0.0.1', r));
  const BASE = 'http://127.0.0.1:' + srv.address().port;
  const br = await chromium.launch({ executablePath: '/opt/pw-browsers/chromium' });

  // retained: { 'Plugin:event': [data] } — 처음 문서에서만 · watch: 문서 이동을 적을 주소 정규식
  async function run(startPath, retained, watch, waitMs, preset, opts) {
    opts = opts || {};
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
        if (/\/functions\/v1\/toss-billing-issue/.test(u)) { rec('toss-billing-issue REQUEST'); return new Promise(r => setTimeout(r, 350)).then(() => J('{"ok":true,"cardCompany":"테스트","cardNumber":"1234"}')); }
        if (/\/auth\/v1\/user/.test(u)) { const au = String(rq.headers()['authorization'] || ''); return J(JSON.stringify(au.indexOf(ATT_JWT) >= 0 ? ATT : USER)); }
        if (/\/rest\/v1\/payment_orders/.test(u)) { rec('payment_orders READ'); return J(opts.orders ? JSON.stringify([opts.orders]) : '[]'); }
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
            (window.__capL = window.__capL || {})[key] = (window.__capL[key] || []).concat([cb]);   // 나중에 쏠 이벤트(테스트가 부른다)
            q.forEach(d => setTimeout(() => { try { window.__rec && __rec('replay ' + key); cb(d); } catch (e) {} }, 2));
            return Promise.resolve({ remove: () => Promise.resolve() });
          },
          removeAllListeners: () => Promise.resolve()
        };
        return new Proxy(Object.assign(base, extra || {}), { get(o, k) { if (k in o) return o[k]; if (k === 'then') return undefined; return () => Promise.resolve({}); } });
      }
      const P = { App: mk('App'), SplashScreen: mk('SplashScreen'), StatusBar: mk('StatusBar'), SocialLogin: mk('SocialLogin'),
        PushNotifications: mk('PushNotifications', { requestPermissions: () => Promise.resolve({ receive: 'granted' }), checkPermissions: () => Promise.resolve({ receive: 'granted' }), register: () => Promise.resolve() }) };
      if (!a.noPayNav) P.TaamPayNav = mk('TaamPayNav');   // 결제 내비게이션 앱(1.04) — 끄면 옛 앱(1.03)
      window.Capacitor = { isNativePlatform: () => true, getPlatform: () => 'android', Plugins: P, isPluginAvailable: n => n in P, registerPlugin: n => P[n] || mk(n), convertFileSrc: u => u };
      if (a.preset) try { (new Function(a.preset))(); } catch (e) {}
      const iv = setInterval(() => {
        if (typeof window._tossConfirmPayment === 'function' && !window._tossConfirmPayment.__p) {
          const real = window._tossConfirmPayment; const f = function () { window.__rec && __rec('_tossConfirmPayment called'); return real.apply(this, arguments); };
          f.__p = 1; window._tossConfirmPayment = f; clearInterval(iv);
        }
      }, 2);
    }, { retained, sess: SESS, preset: preset || '', noPayNav: !!opts.noPayNav });
    t0 = Date.now(); rec('goto ' + startPath);
    await pg.goto(BASE + startPath, { waitUntil: 'commit' });
    await pg.waitForTimeout(waitMs);
    let code = null; try { code = await pg.evaluate(() => { const i = document.getElementById('codeInput'); return i ? i.value : null; }); } catch (e) {}
    let x = null; if (opts.hook) { try { x = await opts.hook(pg, rec); } catch (e) { x = { err: String(e && e.message || e) }; } }
    let tok = null; try { tok = await pg.evaluate(() => { try { return JSON.parse(localStorage.getItem('sb-edfsmzbcixfnqabrsvut-auth-token') || 'null'); } catch (e) { return 'bad'; } }); } catch (e) {}
    await ctx.close();
    return { ev, code, x, tokUser: tok && tok.user ? tok.user.id : (tok && tok.access_token ? 'tok' : null) };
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

  // ④ PIPE-01 — App Link 를 그대로 다시 열지 않는다 · 네이티브는 주소로 세션을 받지 않는다
  const D1 = await run('/', L('https://playtaam.com/?ticket=1789#' + TOKFRAG), /ticket=1789/, 5000); show('App Link ?ticket=#access_token=', D1.ev);
  ok('PIPE01① App Link 의 조각(#access_token=…)으로 저장된 세션이 남의 계정으로 바뀌지 않는다', !!first(D1.ev, /^NAV \/\?ticket=1789$/) && D1.tokUser === UID, 'NAV=' + ((first(D1.ev, /^NAV/) || {}).k) + ' · 세션=' + D1.tokUser);
  const D2 = await run('/', L('https://taam-app.vercel.app/?ticket=1789&' + TOKFRAG + '&logout=1&debug=1'), /ticket=1789/, 5000);
  const nD2 = first(D2.ev, /^NAV/);
  ok('PIPE01② 쿼리의 토큰 · logout=1 · debug= 는 버리고 허용 키만 다시 만든 주소(/?ticket=1789)로 연다', !!nD2 && nD2.k === 'NAV /?ticket=1789' && D2.tokUser === UID, (nD2 ? nD2.k : '이동 없음').slice(0, 90) + ' · 세션=' + D2.tokUser);
  const D3 = await run('/?ticket=1789#' + TOKFRAG, {}, /^$/, 4000);
  ok('PIPE01③ (깊이 방어) 네이티브 앱은 주소의 #access_token= 으로 세션을 갈아 끼우지 않는다(detectSessionInUrl:false)', D3.tokUser === UID, '세션=' + D3.tokUser);
  const D4 = await run('/', L('https://taam-app.vercel.app/?ticket=<script>'), /ticket/, 2500);
  ok('PIPE01④ 값 모양이 아닌 키(?ticket=<script>)는 열지 않는다', !first(D4.ev, /^NAV/));

  // ⑤ PIPE-02 — 푸시 탭 주소도 같은 규칙
  const PA = { 'PushNotifications:pushNotificationActionPerformed': [{ actionId: 'tap', notification: { data: { url: '/?ticket=777#' + TOKFRAG } } }] };
  const E1 = await run('/', PA, /ticket=777/, 5000); show('푸시 ?ticket=#access_token=', E1.ev);
  ok('PIPE02① 푸시 주소의 조각(#access_token=)으로 세션이 바뀌지 않는다 · /?ticket=777 로 연다', !!first(E1.ev, /^NAV \/\?ticket=777$/) && E1.tokUser === UID, '세션=' + E1.tokUser);
  const PB = { 'PushNotifications:pushNotificationActionPerformed': [{ actionId: 'tap', notification: { data: { url: '/?ticket=777&' + TOKFRAG + '&logout=1' } } }] };
  const E2 = await run('/', PB, /ticket=777/, 5000);
  const nE2 = first(E2.ev, /^NAV/);
  ok('PIPE02② 푸시 주소의 토큰·logout 매개변수는 버린다', !!nE2 && nE2.k === 'NAV /?ticket=777' && E2.tokUser === UID, (nE2 ? nE2.k : '이동 없음').slice(0, 90));
  const PC = { 'PushNotifications:pushNotificationActionPerformed': [{ actionId: 'tap', notification: { data: { url: '/?open_ticket_hist=1' } } }] };
  const E3 = await run('/', PC, /open_ticket_hist/, 3500);
  ok('PIPE02③ (통제) 평범한 푸시 주소(/?open_ticket_hist=1)는 그대로 연다', !!first(E3.ev, /^NAV \/\?open_ticket_hist=1$/));

  // ⑥ PIPE-03 — 카드 등록 복귀: 빌링키 교환 전에 재생된 푸시·App Link 가 페이지를 옮기지 않는다
  const BILL = '/?toss_billing=success&n=N1&customerKey=ck_1&authKey=ak_1';
  const BP = "if(!sessionStorage.getItem('__bn')){sessionStorage.setItem('__bn','1');sessionStorage.setItem('taam_bill_nonce','N1');}";
  const F1 = (await run(BILL, PUSH, /ticket=777/, 6500, BP)).ev; show('카드 등록 복귀 + 쌓인 푸시', F1);
  const rqF1 = first(F1, /toss-billing-issue REQUEST/), nvF1 = first(F1, /^NAV/);
  ok('PIPE03① 카드 등록 복귀 + 쌓인 푸시 — 빌링키 교환(toss-billing-issue)이 나간다', !!rqF1, rqF1 ? rqF1.t + 'ms' : '안 나감');
  ok('PIPE03② 푸시 이동은 교환 요청 뒤(버리지 않는다)', !!nvF1 && !!rqF1 && nvF1.t >= rqF1.t, nvF1 ? nvF1.t + 'ms' : '이동 없음');
  const F2 = (await run(BILL, L('https://taam-app.vercel.app/?ticket=1789'), /ticket=1789/, 5500, BP)).ev; show('카드 등록 복귀 + 쌓인 App Link', F2);
  const rqF2 = first(F2, /toss-billing-issue REQUEST/), nvF2 = first(F2, /^NAV/);
  ok('PIPE03③ 카드 등록 복귀 + 쌓인 App Link — 교환이 나가고, 그 전에 페이지를 옮기지 않는다', !!rqF2 && (!nvF2 || nvF2.t >= rqF2.t), (rqF2 ? rqF2.t + 'ms' : '교환 안 나감') + ' · ' + (nvF2 ? 'NAV ' + nvF2.t + 'ms' : '이동 없음'));

  // ⑦ PIPE-04 — 초대 링크
  const fire = (url) => async (pg) => {
    await pg.evaluate(() => { try { openCode(); } catch (e) {} });
    await pg.waitForTimeout(600);
    await pg.evaluate(u => { const i = document.getElementById('codeInput'); if (i) i.focus(); ((window.__capL || {})['App:appUrlOpen'] || []).forEach(cb => cb({ url: u })); }, url);
    await pg.waitForTimeout(1600);
    return pg.evaluate(() => ({ code: (document.getElementById('codeInput') || {}).value, cs: getComputedStyle(document.getElementById('codeScreen')).display }));
  };
  const G1 = await run('/', {}, /invite=/, 2500, '', { hook: fire('https://playtaam.com/?invite=G1234567') });
  ok('PIPE04① 초대 코드 화면이 떠 있을 때 초대 링크 → 새로고침 없이 그 자리에서 코드를 채운다(종전: 「입력 중」이라 버림)', !first(G1.ev, /^NAV/) && G1.x && G1.x.code === 'G1234567' && G1.x.cs !== 'none', JSON.stringify(G1.x));
  const AUTHED = "if(!sessionStorage.getItem('__au')){sessionStorage.setItem('__au','1');localStorage.setItem('authedSession','1');}";
  const G2 = await run('/', L('https://playtaam.com/?invite=G7654321'), /invite=G7654321/, 4500, AUTHED, { hook: async pg => pg.evaluate(() => getComputedStyle(document.getElementById('codeScreen')).display) });
  ok('PIPE04② 로그인한 회원의 초대 링크 → 다시 열지 않는다(가입 화면이 앱을 덮지 않는다)', !first(G2.ev, /^NAV/) && G2.x === 'none', 'codeScreen=' + G2.x);

  // ⑧ RECREATE — 결제 내비게이션 앱의 결제가 다시 만들어진 WebView 로 끊겼다
  const H1 = await run('/', {}, /__prev/, 2500, '', { hook: async pg => {
    await pg.evaluate(o => { sessionStorage.setItem('toss_trip', '1'); sessionStorage.setItem('toss_trip_order', o); sessionStorage.setItem('toss_trip_at', String(Date.now())); }, OID);
    await pg.goto(BASE + '/__prev?toss');   // 앱 화면이 토스 결제창으로 떠난다(pagehide)
    return pg.evaluate(() => ({ rec: localStorage.getItem('taam_paynav_trip'), wv: sessionStorage.getItem('taam_wv') }));
  } });
  let rec1 = null; try { rec1 = JSON.parse(H1.x && H1.x.rec); } catch (e) {}
  ok('RECREATE① 결제창으로 떠날 때(pagehide) 주문 · 시각 · 이 WebView 표시를 localStorage 에 남긴다', !!rec1 && rec1.oid === OID && !!rec1.wv && rec1.wv === H1.x.wv, JSON.stringify(H1.x));
  const recPreset = (wv, extra) => "if(!sessionStorage.getItem('__rp')){sessionStorage.setItem('__rp','1');localStorage.setItem('authedSession','1');"
    + "localStorage.setItem('taam_paynav_trip', JSON.stringify({ oid: " + JSON.stringify(OID) + ", at: Date.now() - 20000, wv: " + JSON.stringify(wv) + " }));" + (extra || '') + "}";
  const sheet = async pg => {
    let shown = false;
    for (let i = 0; i < 30 && !shown; i++) { shown = await pg.evaluate(() => !!document.getElementById('pnInterruptPop')); if (!shown) await pg.waitForTimeout(500); }
    const info = await pg.evaluate(() => { const w = document.getElementById('pnInterruptPop'); return { text: w ? w.innerText : '', pay: !!document.getElementById('pnInterruptPay'), rec: localStorage.getItem('taam_paynav_trip') }; });
    if (info.pay) { await pg.evaluate(() => { window._taamOpenTicketById = id => { window.__opened = id; }; document.getElementById('pnInterruptPay').click(); }); info.opened = await pg.evaluate(() => window.__opened || null); }
    info.shown = shown;
    return info;
  };
  const H2 = await run('/', {}, /^$/, 1500, recPreset('old-webview'), { orders: { status: 'pending', metadata: { ticket_id: '1789' } }, hook: sheet });
  ok('RECREATE② 다시 만들어진 WebView + 주문 pending → 「결제가 끝나지 않았어요」(청구 안 됨) 시트 · 기억 지움', H2.x && H2.x.shown && /결제가 끝나지 않았어요/.test(H2.x.text) && /청구되지 않아요/.test(H2.x.text) && !H2.x.rec, JSON.stringify(H2.x).slice(0, 160));
  ok('RECREATE③ 「다시 결제하기」 = 그 회차를 연다(같은 좌석으로 다시 결제)', H2.x && H2.x.opened === '1789', String(H2.x && H2.x.opened));
  ok('RECREATE④ 「크롬으로 돌아가」 문구는 쓰지 않는다', H2.x && !/크롬/.test(H2.x.text));
  // 기억이 지워질 때까지(로그인·스플래시를 기다렸다 주문을 읽는다 · 최대 20초) 본 뒤 1초 더 — 시트가 떴는지
  const quiet = async pg => {
    for (let i = 0; i < 40; i++) { if (!(await pg.evaluate(() => localStorage.getItem('taam_paynav_trip')))) break; await pg.waitForTimeout(500); }
    await pg.waitForTimeout(1000);
    return pg.evaluate(() => ({ pop: !!document.getElementById('pnInterruptPop'), rec: localStorage.getItem('taam_paynav_trip') }));
  };
  const H3 = await run('/', {}, /^$/, 500, recPreset('w-same', "sessionStorage.setItem('taam_wv','w-same');"), { orders: { status: 'pending', metadata: { ticket_id: '1789' } }, hook: quiet });
  ok('RECREATE⑤ 같은 WebView 로 돌아왔으면(뒤로·취소) 시트 없음 · 기억만 지움(종전 처리)', H3.x && !H3.x.pop && !H3.x.rec && !first(H3.ev, /payment_orders READ/), JSON.stringify(H3.x));
  const H4 = await run(RET, {}, /^$/, 500, recPreset('old-webview'), { orders: { status: 'pending', metadata: { ticket_id: '1789' } }, hook: quiet });
  ok('RECREATE⑥ 결제 복귀 주소(되살린 결제 페이지가 마침) = 시트 없음 · 기억 지움 · 주문을 따로 읽지 않음 · 승인 요청은 종전대로', H4.x && !H4.x.pop && !H4.x.rec
     && !first(H4.ev, /payment_orders READ/) && !!first(H4.ev, /toss-confirm REQUEST/), JSON.stringify(H4.x));
  const H5 = await run('/', {}, /^$/, 500, recPreset('old-webview'), { orders: { status: 'paid', metadata: { ticket_id: '1789' } }, hook: quiet });
  ok('RECREATE⑦ 주문 paid = 시트 없음(처리됨 알림) · 기억 지움', H5.x && !H5.x.pop && !H5.x.rec && !!first(H5.ev, /payment_orders READ/), JSON.stringify(H5.x));
  const H6 = await run('/', {}, /^$/, 500, recPreset('old-webview'), { orders: null, hook: quiet });
  ok('RECREATE⑧ 이 계정의 주문이 아님(읽히지 않음) = 조용히 기억만 지움', H6.x && !H6.x.pop && !H6.x.rec, JSON.stringify(H6.x));
  const H7 = await run('/', {}, /^$/, 9000, recPreset('old-webview'), { noPayNav: true, orders: { status: 'pending', metadata: { ticket_id: '1789' } }, hook: async pg => pg.evaluate(() => ({ pop: !!document.getElementById('pnInterruptPop'), rec: localStorage.getItem('taam_paynav_trip') })) });
  ok('RECREATE⑨ 결제 내비게이션이 없는 앱(1.03)·웹 = 아무 일도 안 한다(1단계의 대기 시트가 맡는다)', H7.x && !H7.x.pop && !first(H7.ev, /payment_orders READ/), JSON.stringify(H7.x));

  // ⑩ INTEG — 출시 후보 통합(2026-11-21): 1단계 「결제 완료 복귀 기억」(taam_tossret_pend · 15분 · 로그인 없는 마무리의 「다시 확인」·「처리 중」)이
  //    _tossPayPending() 을 참으로 두는 동안에도, 승인이 돌고 있지 않으면 푸시 탭·App Link 는 곧 옮긴다(기억은 sessionStorage — 옮긴 페이지가 이어 확인).
  //    통합 전 판(9022927)에서는 ❌ — 푸시는 3분 기다리다 버려졌고 App Link 는 「지금은 열 수 없어요」였다
  const PUSHL = 'PushNotifications:pushNotificationActionPerformed';
  const pendHook = (url, kind) => async (pg, rec) => {
    await pg.evaluate(a => { _tossRetPendSet({ pk: a.pk, oid: a.oid, amt: 400000, rt: '', n: 3 }); window._tossConfirmRunning = false; window._tossReturnPendingAt = 0; try { document.activeElement && document.activeElement.blur(); } catch (e) {} }, { pk: PK, oid: OID });
    const st = await pg.evaluate(() => ({ pend: !!_tossRetPendGet(), payPending: _tossPayPending() }));
    rec('fire');
    if (kind === 'push') await pg.evaluate(a => { ((window.__capL || {})[a.k] || []).forEach(cb => cb({ actionId: 'tap', notification: { data: { url: a.u } } })); }, { k: PUSHL, u: url });
    else await pg.evaluate(u => { ((window.__capL || {})['App:appUrlOpen'] || []).forEach(cb => cb({ url: u })); }, 'https://taam-app.vercel.app' + url);
    await pg.waitForTimeout(2000);
    return st;
  };
  const I1 = await run('/', {}, /ticket=888/, 2500, '', { hook: pendHook('/?ticket=888', 'push') });
  const f1 = first(I1.ev, /^fire/), n1 = first(I1.ev, /^NAV/);
  ok('INTEG① (전제) 복귀 기억이 남아 _tossPayPending() 이 참', !!(I1.x && I1.x.pend && I1.x.payPending), JSON.stringify(I1.x));
  ok('INTEG② 그 동안 누른 푸시 — 승인이 돌지 않으면 곧 옮긴다(3분 기다리다 버리지 않는다)', !!f1 && !!n1 && n1.t - f1.t < 1500, n1 && f1 ? (n1.t - f1.t) + 'ms 뒤' : '이동 없음');
  const I2 = await run('/', {}, /ticket=901/, 2500, '', { hook: pendHook('/?ticket=901', 'link') });
  ok('INTEG③ 그 동안 받은 App Link(?ticket=) — 연다', !!first(I2.ev, /^NAV/), first(I2.ev, /^NAV/) ? 'NAV' : '이동 없음');
  const I3 = await run('/', {}, /ticket=902/, 2500, '', { hook: async pg => {
    await pg.evaluate(() => { window._tossConfirmRunning = true; try { document.activeElement && document.activeElement.blur(); } catch (e) {} });
    await pg.evaluate(u => { ((window.__capL || {})['App:appUrlOpen'] || []).forEach(cb => cb({ url: u })); }, 'https://taam-app.vercel.app/?ticket=902');
    await pg.waitForTimeout(1500); return null; } });
  ok('INTEG④ (통제) 승인이 도는 중이면 App Link 를 열지 않는다', !first(I3.ev, /^NAV/));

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
  // ⑨ error.html?pay=1&ret= — 결제 복귀 주소 실패(S2R3-IOS-1 · 안드로이드 같은 처리)
  const RETURL = 'https://taam-app.vercel.app/?toss_pay=success&paymentKey=' + PK + '&orderId=' + OID + '&amount=400000';
  const e4 = await err('?pay=1&ret=' + encodeURIComponent(RETURL));
  ok('RET① ?pay=1&ret=<결제 복귀 주소> → 「결제 확인 다시 시도」가 첫 버튼 · 「TAAM 첫 화면으로」 아래 · 이전 화면 없음', e4.order.join(',') === 'rk,rt' && /결제 확인 다시 시도/.test(e4.first) && /결제 확인을 마치지/.test(e4.t), JSON.stringify(e4));
  let gone = null; const onReq = rq => { if (/taam-app\.vercel\.app/.test(rq.url())) gone = rq.url(); };
  pg.on('request', onReq); await pg.click('#rk', { timeout: 1500 }).catch(() => {}); await pg.waitForTimeout(600); pg.off('request', onReq);
  ok('RET② 그 버튼 = 결제키 실은 복귀 주소를 그대로 다시 연다(승인 요청이 이어진다)', gone === RETURL, String(gone));
  for (const [nm, bad] of [['조각(#access_token=)', RETURL + '#access_token=x'], ['남의 호스트', 'https://evil.example/?toss_pay=success&paymentKey=k'],
                          ['javascript:', 'javascript:alert(1)'], ['결제 키 없음', 'https://taam-app.vercel.app/?ticket=1'], ['따옴표', 'https://taam-app.vercel.app/?toss_pay=success&x="><b>']]) {
    const eb = await err('?pay=1&ret=' + encodeURIComponent(bad));
    ok('RET③ 모양이 아닌 ret(' + nm + ') = 다시 시도 버튼 없음 · 종전 결제 안내(?pay=1)', eb.order.join(',') === 'bk,rt', JSON.stringify(eb.order));
  }
  await ctx.close();

  // ⑤-2 send-push 서버 — 알림 url 의 조각·토큰 매개변수를 버린다(S2R3-PIPE-02 서버 쪽 · 파일에서 함수를 떼어 돌린다)
  {
    const sp = fs.readFileSync(path.join(ROOT, 'supabase/functions/send-push/index.ts'), 'utf8');
    const a = sp.indexOf('const AUTH_URL_PARAMS'), b = sp.indexOf('Deno.serve(');
    ok('SENDPUSH① 알림 url 정리 함수가 있고 상향 알림 url 에 쓴다', a >= 0 && /safe = stripAuthFromPushPath\(safe\);/.test(sp));
    if (a >= 0) {
      const f = new Function(sp.slice(a, b).replace(/\(path: string\): string/, '(path)') + '; return stripAuthFromPushPath;')();
      ok('SENDPUSH② /?ticket=1#access_token= · &access_token= · ?code=&type= → 조각·토큰 버림 · 앱 키는 그대로',
         f('/?ticket=1#' + TOKFRAG) === '/?ticket=1' && f('/?ticket=1&' + TOKFRAG) === '/?ticket=1' && f('/?code=a&type=recovery') === '/'
         && f('/?open_ticket_hist=1') === '/?open_ticket_hist=1' && f('/?tchg=PAYH-1-2') === '/?tchg=PAYH-1-2' && f('/') === '/');
    }
  }

  await br.close(); srv.close();
  console.log('──────── 실패 ' + fails);
  process.exit(fails ? 1 : 0);
})().catch(e => { console.error(e); process.exit(3); });
