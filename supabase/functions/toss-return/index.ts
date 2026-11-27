// ═════════════════════════════════════════════════
// toss-return — 앱 밖(크롬)으로 빠진 티켓 카드 결제의 승인 대리 · 2026-11-16
// ═════════════════════════════════════════════════
// 무슨 일이 있었나(2026-11-16 · 안드로이드)
//   예치금이 모자라 부족분을 카드로 내다 결제창에서 카카오페이를 고르면, 카카오페이 페이지(kakao 주소)는 앱의 허용 주소
//   (capacitor.config.json allowNavigation = tosspayments 뿐)가 아니라 Capacitor 가 **크롬으로 넘긴다.** 카카오톡에서 승인하고
//   크롬으로 돌아가면 토스가 successUrl(taam-app.vercel.app/?toss_pay=success&paymentKey…)을 **크롬 안에서** 연다 — 크롬은 로그인이
//   안 돼 있어 toss-confirm(회원 JWT 필수)을 못 부르고 「로그인이 필요합니다」가 반복됐다. 크롬에서 로그인하면 단일 기기 규칙으로 앱이 튕긴다.
//   승인(confirm)을 안 하면 토스는 약 10분 뒤 그 결제를 버린다(돈은 안 나간다) — 좌석 홀드는 그대로 풀린다.
//
// 무엇을 하나
//   로그인 없는 결제 완료 화면(크롬)이 이 함수를 부르면, 주문을 서버가 다시 보고 toss-confirm 을 **서버 토큰으로** 부른다
//   (asOwner — toss-confirm 이 주문의 주인으로 처리한다). 금액·멱등·예치금 차감·좌석 전환·카드 자동 취소는 전부 toss-confirm 이 종전대로 한다.
//
// 로그인이 없는데 왜 안전한가(kashikiri-confirm 과 같은 틀)
//   · 승인은 결제를 **인증한 사람이 이미 한 일**의 마무리다 — 토스는 paymentKey 를 그 orderId · 그 금액으로만 발급하고, 승인은 우리 시크릿 키로
//     토스에 다시 물어 확정된다.
//   · 🔧 2026-11-21 (적대 리뷰 3차 S1R3-SEC-02) 종전 이 줄의 「남의 결제를 만들 수 없다」는 틀렸다 — 토스 클라이언트 키는 앱에 공개돼 있어
//     주문번호·금액을 아는 사람은 **자기 카드로** 그 주문의 결제창을 열어 진짜 결제키를 받을 수 있다(거절될 카드로 주문을 「실패」로 닫거나,
//     자기 카드로 회원의 주문을 대신 끝내 회원 예치금이 쓰이게). 그래서 이 경로는 **회원이 직접 연 결제창의 복귀**에만 연다:
//     앱이 결제창을 열 때 무작위 복귀 토큰(rt · 128비트)을 만들어 toss-order 에 보내고(서버는 그 해시만 metadata.rt_hash 에 적는다)
//     successUrl 에 싣는다(/?toss_pay=success&rt=…). 크롬의 결제 완료 화면이 rt 를 함께 보내고, 주문에 해시가 있으면 같아야 한다
//     (다르거나 없으면 use_app — 승인하지 않는다). 남이 자기 결제창을 열면 rt 를 모른다. 해시가 없는 옛 주문(배포 전 앱·옛 toss-order)은
//     종전대로(주문번호를 아는 사람만 — 회원 기기·주소창 기록).
//   · 티켓 부족분 주문(purpose ticket_topup · taamtkt_)만 · pending 만 · 금액이 주문 금액과 같을 때만 · 주문 60분 안만.
//   · 패키지(taampkg_) · 초대(taaminv_)는 확정 함수가 회원 세션을 요구한다 → {error:'use_app'} (앱에서 마무리).
//   · 속도 제한(taam_rate_hit) — IP 10분 30번(**맞지 않는 요청만** — 아래 S1R3-SEC-01) · 주문+결제키 10분 30번 · 주문 10분 120번. 제한기가 없거나 오류면 통과(다른 함수와 같다).
//     🔧 2026-11-21 (적대 리뷰 3차 S1R3-SEC-01) 같은 공인 IP 의 다른 기기 · 회원 브라우저에 열린 아무 웹페이지(text/plain no-cors POST — 사전 요청이 없다)가
//       엉터리 요청 30번으로 IP 몫을 먼저 다 써, 회원의 진짜 확인이 10분(토스 승인 기한) 동안 429 로 막혔다(결제는 버려지고 홀드는 풀린다 — 원래 신고 그대로).
//       → ① Origin 이 있으면 우리 오리진(또는 localhost)만 — 아니면 세기 전에 403 ② Content-Type 은 application/json 만(415) — 남의 오리진이 JSON 을 보내려면
//         사전 요청을 거쳐야 하고 CORS 가 막는다 ③ 주문을 먼저 읽고, **맞지 않는 요청**(없는 주문 · 다른 용도 · 금액 다름 · 복귀 토큰 다름 · 다른 결제키)만 IP 몫을 쓴다.
//         진짜 주문·금액(·토큰)에 맞는 요청은 IP 몫을 쓰지 않는다(주문+결제키 30 · 주문 120 만) — IP 헤더가 없어 키가 'unknown' 하나로 모이는 경우도 진짜 결제는 막히지 않는다.
//     🔧 2026-11-16 (적대 리뷰 2차 S1R2-SEC-01) IP 는 게이트웨이가 덮어쓰는 cf-connecting-ip → x-real-ip 로 센다. x-forwarded-for 의 첫 칸은
//       부르는 쪽이 마음대로 적는다(Cloudflare·게이트웨이는 진짜 주소를 뒤에 덧붙인다) — 첫 칸을 키로 쓰면 IP 제한이 통째로 비켜 갔다.
//     🔧 2026-11-16 (적대 리뷰 2차 S1R2-SEC-02) 주문 제한은 주문 + 결제키로 센다(30번) — 주문번호만 아는 사람이 엉터리 결제키로 8번을 채워
//       주인의 진짜 결제를 10분 동안 막을 수 있었고, 토스가 잠깐 애매하게 답하는 동안 회원 자신의 「다시 확인」 몇 번이 그 8번을 다 써
//       토스가 돌아온 뒤에도 승인 기한(약 10분)을 넘겨 결제가 버려졌다. 진짜 지킴은 결제키(토스가 이 주문·금액으로만 발급)다.
//       막힐 때는 남은 초(retry_after)를 함께 준다 — 화면이 「n초 뒤 다시 확인」으로 말한다.
//   · 토스에 결제키를 먼저 물어(최선 노력) **다른 주문의 결제키**·**다른 금액**이면 넘기지 않는다 — 남의 진짜 결제키로 주문을 「실패」로 굳히는 길.
//     조회가 안 되면(승인 전 404 · 네트워크) 그대로 넘긴다 — 확인되지 않은 조회 모양(승인 전 결제가 IN_PROGRESS 로 보이는지)에 결제를 걸지 않는다.
//   · 응답에는 회원 정보가 없다 — ok · already · 오류 코드 · purpose · refunded · retry 만.
//   · 🔧 2026-11-16 (재검증 RC-S1-01) paid 인데 처리 중 표시(unknown:*)가 있는 주문은 「완료」라 하지 않고 toss-confirm 에 넘긴다 —
//     승인한 호출이 아직 예치금·좌석을 처리하는 중(1~3초)이면 기다려 그 결과를, 3분 넘게 결과가 없으면 {error:'processing', stale:true}
//     (슈퍼어드민에게 한 번 알림 · 화면은 「구매 내역 확인 · 없으면 TAAM 문의」). 미결제가 아니므로 금액 외의 미결제 검사(60분 · 토스 조회)는 건너뛴다.
//   · 🔧 2026-11-16 (적대 리뷰 S1-RV-01) 엉터리 결제키로 불러도 toss-confirm 은 주문을 건드리지 않는다 — 서버 대리 경로의 거절은
//     결제키가 정말 이 주문의 결제일 때만 failed 로 적고, 겹친 승인(409)·애매한 응답은 언제나 {retry:true}(주문 그대로).
//     승인 멱등 키에 결제키가 들어가 엉터리 결제키의 응답이 진짜 승인에 되돌아오지도 않는다.
//
// 배포: config.toml [functions.toss-return] verify_jwt = false (로그인 없는 화면이 부른다 — 앱의 anon 키 sb_publishable_ 는 JWT 가 아니다).
//   toss-confirm 은 verify_jwt = true 그대로 — 이 함수가 보내는 서버 토큰의 서명은 게이트웨이가 본다.
// 시크릿: SUPABASE_URL · SUPABASE_SERVICE_ROLE_KEY · TOSS_SECRET_KEY(+ _USD/_JPY — 외화 주문의 결제키 조회용 · 없으면 조회 생략)
// ═════════════════════════════════════════════════
const VER = 'tret-2026-11-27f';   // f = 토스에서 이미 취소된 결제는 넘기지 않음(R2-SRV-01) · b = 처리 중 표시(RC-S1-01) · c = 예치금 환원 결과(card_refunded · deposit_refunded) · d = 진짜 IP · 주문+결제키 제한 · retry_after · e = 오리진·JSON · 맞지 않는 요청만 IP 몫 · 복귀 토큰(rt)
const SUPABASE_URL = Deno.env.get('SUPABASE_URL') || '';
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
const TOSS = 'https://api.tosspayments.com';
const MAX_AGE_MIN = 60;

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
function json(b: unknown, s = 200) { return new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } }); }
const SB_H = () => ({ apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}`, 'Content-Type': 'application/json' });

// 형식 — 주문번호는 toss-order(taamtkt_<ms>_<난수>) · toss-package-pay(taampkg_) · toss-invite-pay(taaminv_) 가 만든다
const RE_ORDER = /^taam([a-z]{3})_[0-9]{10,16}_[0-9A-Za-z]{1,12}$/;
const RE_PKEY = /^[A-Za-z0-9_-]{10,200}$/;
const KIND: Record<string, string> = { tkt: 'ticket', pkg: 'package', inv: 'invite', dep: 'deposit' };

// toss-confirm 의 오류 코드 중 그대로 돌려줄 것 — 그 밖은 'confirm_failed'
const PASS_CODES = new Set(['order_not_found', 'order_forbidden', 'order_not_pending', 'amount_mismatch', 'amount_mismatch_toss',
  'confirm_failed', 'deposit_short', 'seat_lost', 'order_update_failed', 'exception', 'order_lookup_failed', 'server_not_configured',
  'unauthorized', 'missing_params', 'deposit_charge_disabled', 'credit_failed', 'confirm_retry', 'order_closed', 'processing']);
// 다시 불러도 되는(멱등) 실패 — 승인이 됐을 수도 있고 안 됐을 수도 있다. 화면이 「다시 확인」을 준다
//   🔧 2026-11-16 confirm_retry = 토스 승인 응답이 애매했다(겹친 호출 409 · 5xx · 네트워크) — toss-confirm 은 주문을 건드리지 않았다
const RETRY_CODES = new Set(['order_update_failed', 'exception', 'order_lookup_failed', 'server_not_configured', 'unauthorized', 'confirm_retry']);
// 🔧 2026-11-16 (적대 리뷰 S1-RV-02) 승인 뒤 확정을 못 해 카드를 취소했다(또는 취소까지 실패했다) — 주문의 사유 칸이 결과다
//   🔧 2026-11-16 (S1-MONEY-01) 〈무엇〉_dep_failed · _dep_unknown = 쓴 예치금을 자동으로 돌려주지 못했다(또는 빠졌는지 모른다) — toss-confirm 의 CLOSED_RE 와 같다
function closedReport(o: Record<string, unknown>): Record<string, unknown> | null {
  const m = /^(seat_lost|deposit_short|amount_mismatch_toss|order_closed)(?:_dep_(failed|unknown))?_(refunded|refund_failed)$/.exec(String(o.fail_reason || ''));
  if (!m) return null;
  const card = m[3] === 'refunded', dep = !m[2];
  return { ok: false, error: m[1], refunded: card && dep, card_refunded: card, deposit_refunded: dep, purpose: 'ticket_topup', ver: VER };
}

// 🔧 2026-11-16 (S1R2-SEC-01) 진짜 주소 — Cloudflare 가 덮어쓰는 cf-connecting-ip → 게이트웨이가 덮어쓰는 x-real-ip → (둘 다 없을 때만) x-forwarded-for 의 **마지막** 칸.
//   x-forwarded-for 의 첫 칸은 부르는 쪽이 보낸 값이다(게이트웨이는 진짜 주소를 뒤에 덧붙인다) — 키로 쓰면 바꿔 가며 IP 제한을 비켜 간다
function clientIp(req: Request): string {
  const one = (v: string | null) => (v || '').split(',')[0].trim();
  let ip = one(req.headers.get('cf-connecting-ip')) || one(req.headers.get('x-real-ip'));
  if (!ip) {
    const xf = (req.headers.get('x-forwarded-for') || '').split(',').map((x) => x.trim()).filter(Boolean);
    ip = xf.length ? xf[xf.length - 1] : '';
  }
  return (ip || 'unknown').replace(/[^0-9A-Fa-f:.]/g, '').slice(0, 64) || 'unknown';
}
// 🆕 2026-11-16 (S1R2-SEC-02) 막혔을 때 그 키의 창이 끝나기까지 남은 초 — 못 읽으면 0(화면은 「잠시 후」)
async function rateRetryAfter(key: string, winMs: number): Promise<number> {
  try {
    const r = await fetch(`${SUPABASE_URL}/rest/v1/taam_rate_limits?key=eq.${encodeURIComponent(key)}&select=window_start`, { headers: SB_H(), signal: AbortSignal.timeout(4000) });
    if (!r.ok) return 0;
    const rows = await r.json().catch(() => null);
    const ws = Date.parse(String((Array.isArray(rows) && rows[0] && rows[0].window_start) || ''));
    if (!Number.isFinite(ws)) return 0;
    return Math.max(1, Math.min(Math.ceil(winMs / 1000), Math.ceil((ws + winMs - Date.now()) / 1000)));
  } catch (_e) { return 0; }
}
async function rateOk(key: string, limit: number, win: string): Promise<boolean> {
  try {
    const r = await fetch(`${SUPABASE_URL}/rest/v1/rpc/taam_rate_hit`, {
      method: 'POST', headers: SB_H(), body: JSON.stringify({ p_key: key, p_limit: limit, p_window: win }),
      signal: AbortSignal.timeout(5000),
    });
    if (!r.ok) return true;                    // 제한기 없음·오류 → 통과(다른 함수와 같다)
    const b = await r.json().catch(() => null);
    return b !== false;
  } catch (_e) { return true; }
}
// 승인 전 결제가 어떻게 조회되는지 실결제로 확인한 적이 없다 → 「분명히 다른 결제」일 때만 막고, 나머지는 넘긴다
async function tossPeek(secret: string, paymentKey: string): Promise<{ orderId: string; amount: number; status: string; balance: number } | null> {
  if (!secret) return null;
  try {
    const r = await fetch(`${TOSS}/v1/payments/${encodeURIComponent(paymentKey)}`, {
      headers: { Authorization: 'Basic ' + btoa(secret + ':') }, signal: AbortSignal.timeout(5000),
    });
    if (!r.ok) return null;
    const b = await r.json().catch(() => null);
    if (!b || typeof b !== 'object') return null;
    return { orderId: String(b.orderId || ''), amount: Number(b.totalAmount ?? NaN), status: String(b.status || ''), balance: Number(b.balanceAmount ?? NaN) };
  } catch (_e) { return null; }
}

// 🆕 2026-11-21 (S1R3-SEC-01) 우리 오리진인가 — 결제 완료 화면은 taam-app.vercel.app(또는 playtaam.com)에서 뜬다 · 로컬 시험은 localhost
function originAllowed(o: string): boolean {
  return TAAM_ORIGINS.includes(o) || /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(o);
}
// 🆕 2026-11-21 (S1R3-SEC-02) 복귀 토큰 — 앱이 만든 무작위 128비트(16진 32~64자). 주문에는 그 SHA-256 만 있다
const RE_RT = /^[0-9a-f]{32,64}$/;
async function sha256Hex(s: string): Promise<string> {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s));
  return Array.from(new Uint8Array(d)).map((b) => b.toString(16).padStart(2, '0')).join('');
}
function sameHex(a: string, b: string): boolean {   // 상수 시간 비교(길이가 같을 때)
  if (a.length !== b.length) return false;
  let x = 0;
  for (let i = 0; i < a.length; i++) x |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return x === 0;
}

async function handle(req: Request): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ ok: false, error: 'method_not_allowed' }, 405);
  if (!SUPABASE_URL || !SERVICE_KEY) return json({ ok: false, error: 'server_not_configured', retry: true, ver: VER });

  // 🔧 2026-11-21 (적대 리뷰 3차 S1R3-SEC-01) 세기 전에 거른다 — 브라우저는 교차 오리진 POST(no-cors 포함)에 Origin 을 싣는다.
  //   남의 오리진(또는 'null')이면 403 · JSON 이 아니면 415(남의 오리진이 JSON 을 보내려면 사전 요청이 필요하고 CORS 가 거절한다)
  const origin = req.headers.get('Origin');
  if (origin !== null && !originAllowed(origin)) return json({ ok: false, error: 'forbidden_origin', ver: VER }, 403);
  const ctype = String(req.headers.get('Content-Type') || '').split(';')[0].trim().toLowerCase();
  if (ctype !== 'application/json') return json({ ok: false, error: 'unsupported_media_type', ver: VER }, 415);

  const body = await req.json().catch(() => ({})) as Record<string, unknown>;
  const orderId = String(body.orderId ?? '').trim();
  const paymentKey = String(body.paymentKey ?? '').trim();
  const amtRaw = String(body.amount ?? '').trim();
  const rt = String(body.rt ?? '').trim().toLowerCase();

  const m = RE_ORDER.exec(orderId);
  if (!m) return json({ ok: false, error: 'bad_params', ver: VER });
  const kind = KIND[m[1]] || 'other';
  // 패키지·초대는 확정 함수가 회원 세션을 요구한다 — 앱에서 마무리한다
  if (kind !== 'ticket') return json({ ok: false, error: 'use_app', kind, ver: VER });
  if (!RE_PKEY.test(paymentKey) || !/^[0-9]{1,12}$/.test(amtRaw)) return json({ ok: false, error: 'bad_params', ver: VER });
  const amount = Number(amtRaw);
  if (!(amount > 0)) return json({ ok: false, error: 'bad_params', ver: VER });
  if (rt && !RE_RT.test(rt)) return json({ ok: false, error: 'bad_params', ver: VER });

  // ── 주문 — 서버가 다시 본다 ──
  //   🔧 2026-11-21 (S1R3-SEC-01) 속도 제한보다 **먼저** 읽는다 — 맞지 않는 요청만 IP 몫을 쓰게
  let order: Record<string, unknown> | null = null;
  try {
    const r = await fetch(`${SUPABASE_URL}/rest/v1/payment_orders?order_id=eq.${encodeURIComponent(orderId)}`
      + '&select=order_id,user_id,purpose,amount,currency,status,payment_key,fail_reason,metadata,created_at', { headers: SB_H(), signal: AbortSignal.timeout(8000) });
    if (!r.ok) return json({ ok: false, error: 'order_lookup_failed', retry: true, ver: VER });
    const rows = await r.json().catch(() => null);
    if (!Array.isArray(rows)) return json({ ok: false, error: 'order_lookup_failed', retry: true, ver: VER });
    order = rows[0] || null;
  } catch (_e) { return json({ ok: false, error: 'order_lookup_failed', retry: true, ver: VER }); }

  // ── 맞지 않는 요청 — IP 몫(10분 30번)을 쓰고 답한다 ──
  //   (엉터리 주문번호 훑기 · 남의 주문의 금액·토큰 맞히기를 늦춘다. 진짜 결제는 이 몫을 쓰지 않으므로 남이 이 몫을 다 써도 막히지 않는다)
  const ipKey = 'toss_return_ip:' + clientIp(req);
  const miss = async (out: Record<string, unknown>): Promise<Response> => {
    if (!(await rateOk(ipKey, 30, '10 minutes'))) {
      const ra = await rateRetryAfter(ipKey, 10 * 60000);
      return json({ ok: false, error: 'rate_limited', retry: true, ...(ra > 0 ? { retry_after: ra } : {}), ver: VER }, 429);
    }
    return json({ ...out, ver: VER });
  };
  if (!order) return await miss({ ok: false, error: 'order_not_found' });
  if (String(order.purpose || '') !== 'ticket_topup') return await miss({ ok: false, error: 'use_app', kind: 'other' });
  if (amount !== Number(order.amount)) return await miss({ ok: false, error: 'amount_mismatch' });   // 주문을 failed 로 굳히지 않는다 — 로그인 없는 호출이 남의 주문을 닫지 못하게
  // 🆕 2026-11-21 (S1R3-SEC-02) 복귀 토큰 — 주문에 해시가 있으면 같아야 한다(회원이 직접 연 결제창의 복귀만). 다르거나 없으면 승인하지 않는다
  const md = (order.metadata && typeof order.metadata === 'object') ? order.metadata as Record<string, unknown> : {};
  const rtHash = String(md.rt_hash || '').toLowerCase();
  if (rtHash) {
    if (!rt || !sameHex(await sha256Hex(rt), rtHash)) {
      console.warn('[toss-return] 복귀 토큰이 없거나 다름 — 승인하지 않음', orderId, rt ? 'mismatch' : 'missing');
      return await miss({ ok: false, error: 'use_app', kind: 'ticket' });
    }
  }
  const pkRec = String(order.payment_key || '');
  if (pkRec && pkRec !== paymentKey) return await miss({ ok: false, error: 'order_not_pending' });   // 이미 다른 결제키로 승인된 주문

  // ── 속도 제한 — 주문+결제키 · 주문 ──
  //   🔧 2026-11-16 (S1R2-SEC-02) 주문 키는 결제키까지(엉터리 결제키가 진짜 결제의 몫을 쓰지 못하게) · 30번
  //   🆕 2026-11-21 (S1R3-SEC-01) 주문 전체 120번 — 토큰이 없는 옛 주문을 아는 사람이 결제키를 바꿔 가며 토스 호출을 무한히 부르지 못하게
  const ordKey = 'toss_return_order:' + orderId + ':' + paymentKey;
  const ordAllKey = 'toss_return_ordall:' + orderId;
  const ordOk = await rateOk(ordKey, 30, '10 minutes');
  const allOk = ordOk ? await rateOk(ordAllKey, 120, '10 minutes') : true;
  if (!ordOk || !allOk) {
    const ra = await rateRetryAfter(ordOk ? ordAllKey : ordKey, 10 * 60000);
    return json({ ok: false, error: 'rate_limited', retry: true, ...(ra > 0 ? { retry_after: ra } : {}), ver: VER }, 429);
  }

  const st = String(order.status || '');
  // 🔧 2026-11-16 (재검증 RC-S1-01) paid 인데 처리 중 표시(unknown:*)가 있다 — 승인한 호출이 아직 예치금·좌석을 처리하는 중이거나(1~3초) 도중에 멈췄다.
  //   「완료」라 하지 않고 toss-confirm 에 넘긴다 — 그쪽이 티켓을 보고 · 기다리고(약 10초) · 오래됐으면 슈퍼어드민에게 한 번 알린다(processing · stale)
  let paidMarked = false;
  if (st === 'paid') {
    // 이미 승인됐다(앱이 먼저 했거나 이 화면을 다시 열었다) — 같은 결제키일 때만 「완료」(다른 결제키는 위에서 거절했다)
    // 🔧 2026-11-16 (S1-RV-02) 승인은 됐는데 티켓을 못 붙이고 자동 취소까지 실패한 주문(paid · seat_lost_refund_failed 등)은 「완료」가 아니다
    const cr = closedReport(order);
    if (cr) return json(cr);
    if (!String(order.fail_reason || '').startsWith('unknown:')) return json({ ok: true, already: true, purpose: 'ticket_topup', ver: VER });
    paidMarked = true;
  }
  if (!paidMarked && st !== 'pending') {
    // 승인 뒤 좌석·예치금 문제로 카드를 취소한 주문을 다시 열었다 — 「결제 실패」가 아니라 그 결과를 말한다(같은 결제키일 때만)
    const pk0 = String(order.payment_key || '');
    const cr = (!pk0 || pk0 === paymentKey) ? closedReport(order) : null;
    if (cr) return json(cr);
    return json({ ok: false, error: 'order_not_pending', status: st === 'canceled' || st === 'failed' ? st : 'closed', ver: VER });
  }
  // 미결제(pending) 주문만 — 처리 중 표시가 있는 paid 주문은 결제키가 주문에 적힌 것과 같다는 것을 위에서 봤다(토스에 다시 묻지 않는다)
  if (!paidMarked) {
    const created = Date.parse(String(order.created_at || ''));
    if (!Number.isFinite(created) || Date.now() - created > MAX_AGE_MIN * 60000) return json({ ok: false, error: 'expired', ver: VER });

    // ── 토스에 결제키를 먼저 물어본다(최선 노력) — 분명히 다른 결제면 넘기지 않는다 ──
    const cur = String(order.currency || 'KRW').toUpperCase();
    const secret = cur === 'KRW' ? (Deno.env.get('TOSS_SECRET_KEY') || '') : (Deno.env.get('TOSS_SECRET_KEY_' + cur) || '');
    const peek = await tossPeek(secret, paymentKey);
    if (peek && peek.orderId && peek.orderId !== orderId) {
      console.warn('[toss-return] 결제키가 다른 주문의 것 — 넘기지 않음', orderId);
      return json({ ok: false, error: 'payment_mismatch', ver: VER });
    }
    if (peek && peek.orderId === orderId && Number.isFinite(peek.amount) && peek.amount !== Number(order.amount)) {
      console.warn('[toss-return] 결제키 금액이 주문과 다름 — 넘기지 않음', orderId);
      return json({ ok: false, error: 'amount_mismatch', ver: VER });
    }
    // 🆕 2026-11-27 (출시 검토 2차 R2-SRV-01) 토스에서 이미 취소된 결제 — 넘기지 않는다. 같은 멱등 키의 승인 요청은 토스가 저장한 첫 DONE 을 돌려줘
    //   옛 toss-confirm 은 그걸로 잡고 예치금을 뺀 뒤 티켓을 만들었다(운영자가 「결과 모름」 알림을 보고 승인취소한 결제). 미결제 주문은 아직 아무것도 안 뺐다
    if (peek && peek.orderId === orderId) {
      const allCanceled = peek.status === 'CANCELED' || (peek.status === 'PARTIAL_CANCELED' && peek.balance === 0);
      if (allCanceled) {
        console.warn('[toss-return] 토스에서 이미 전부 취소된 결제 — 넘기지 않음', orderId);
        return json({ ok: false, error: 'order_closed', refunded: true, card_refunded: true, deposit_refunded: true, purpose: 'ticket_topup', ver: VER });
      }
      if (peek.status === 'PARTIAL_CANCELED') {
        // 일부만 취소된 결제 — 자동으로 좌석을 붙이지 않는다(TAAM 이 확인한다 · 다시 확인해도 소용없다)
        console.warn('[toss-return] 토스에서 일부 취소된 결제 — 넘기지 않음', orderId);
        return json({ ok: false, error: 'processing', paid: true, stale: true, purpose: 'ticket_topup', ver: VER });
      }
    }
  }

  // ── toss-confirm 을 서버 토큰으로 — 주문의 주인으로 처리된다(asOwner) ──
  let d: Record<string, unknown> | null = null;
  try {
    const r = await fetch(`${SUPABASE_URL}/functions/v1/toss-confirm`, {
      method: 'POST',
      headers: { ...SB_H(), 'x-taam-via': 'toss-return' },
      body: JSON.stringify({ paymentKey, orderId, amount: Number(order.amount), asOwner: true }),
      signal: AbortSignal.timeout(40000),
    });
    d = await r.json().catch(() => null);
    if (!d || typeof d !== 'object') {
      console.warn('[toss-return] toss-confirm 응답 없음', orderId, r.status);
      return json({ ok: false, error: 'confirm_unreachable', retry: true, ver: VER });
    }
  } catch (e) {
    console.warn('[toss-return] toss-confirm 호출 실패', orderId, String((e as Error)?.message || e).slice(0, 120));
    return json({ ok: false, error: 'confirm_unreachable', retry: true, ver: VER });
  }

  if (d.ok === true) return json({ ok: true, already: d.already === true, purpose: 'ticket_topup', ver: VER });
  const code0 = String(d.error || '');
  const code = PASS_CODES.has(code0) ? code0 : 'confirm_failed';
  const out: Record<string, unknown> = { ok: false, error: code, purpose: 'ticket_topup', ver: VER };
  if (typeof d.refunded === 'boolean') out.refunded = d.refunded;
  if (typeof d.card_refunded === 'boolean') out.card_refunded = d.card_refunded;         // 🆕 2026-11-16 (S1-MONEY-01) 카드 · 예치금을 따로
  if (typeof d.deposit_refunded === 'boolean') out.deposit_refunded = d.deposit_refunded;
  // 🔧 2026-11-16 (RC-S1-01) processing — 카드는 승인됐고 처리 결과를 아직 모른다. stale = 3분 넘게 결과가 없다(슈퍼어드민에게 알렸다 · 다시 확인해도 소용없다)
  if (code === 'processing') { out.paid = true; if (d.stale === true) out.stale = true; }
  if (!out.stale && (RETRY_CODES.has(code) || d.retry === true)) out.retry = true;
  console.warn('[toss-return] 승인 실패', orderId, code0);
  return json(out);
}

// 우리 오리진만 — 결제 완료 화면은 taam-app.vercel.app(또는 playtaam.com)에서 뜬다
const TAAM_ORIGINS = ['https://taam-app.vercel.app', 'https://playtaam.com', 'https://www.playtaam.com'];
function taamOrigin(req: Request): string {
  const o = req.headers.get('Origin') || '';
  if (TAAM_ORIGINS.includes(o) || /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(o)) return o;
  return TAAM_ORIGINS[0];
}
Deno.serve(async (req: Request) => {
  let res: Response;
  try { res = await handle(req); }
  catch (e) { console.error('[toss-return] 예외', String((e as Error)?.message || e).slice(0, 200)); res = json({ ok: false, error: 'exception', retry: true, ver: VER }); }
  try { res.headers.set('Access-Control-Allow-Origin', taamOrigin(req)); res.headers.append('Vary', 'Origin'); } catch (_e) { /* 잠긴 응답 */ }
  return res;
});
