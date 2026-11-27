// ════════════════════════════════════════════════════════════
// toss-confirm — 토스페이먼츠 결제 승인 Edge Function
// ════════════════════════════════════════════════════════════
// 작성일: 2026-08
//
// 토스 V2 결제는 2단계다.
//   ① 브라우저에서 결제창 인증 (클라이언트 키) → paymentKey 발급
//   ② 서버에서 승인 confirm (시크릿 키)  ← 이 함수
// ②가 없으면 회원이 카드 인증을 마쳐도 실제 승인이 일어나지 않고
// 미승인 건으로 자동 취소된다. 회원에게는 "결제했는데 아무것도 안 됨"이 된다.
//
// 이 함수가 지키는 것
//   · 금액 위변조 차단 — 브라우저가 보낸 금액이 아니라 payment_orders.amount 를 신뢰한다
//   · 소유권 확인    — 주문의 user_id 와 호출자 JWT 의 uid 가 같아야 한다
//   · 멱등성         — 이미 paid 인 주문은 다시 적립하지 않는다 (새로고침·뒤로가기 대비)
//   · 부분 실패 방지 — 승인 성공 후 적립에 실패하면 그 사실을 주문에 남긴다
//
// 🆕 2026-11-16 서버 대리 승인 (toss-return)
//   안드로이드에서 카카오페이 등이 크롬으로 빠지면 결제 완료 화면(successUrl)이 로그인 없는 크롬에서 열린다.
//   그 화면은 toss-return(로그인 없이 부를 수 있는 함수)을 부르고, toss-return 이 주문을 다시 본 뒤 이 함수를
//   서버 토큰(service_role)으로 부른다 — body.asOwner === true 일 때만 **주문의 주인으로** 처리한다.
//   · 서버 토큰 판정: 환경변수 SUPABASE_SERVICE_ROLE_KEY 와 같거나, 토큰의 role 클레임이 service_role.
//     클레임은 디코드만 한다 — 서명은 게이트웨이(config.toml [functions.toss-confirm] verify_jwt = true)가 이미 봤다.
//     ⚠ 이 함수의 verify_jwt 를 끄면 {"role":"service_role"} 을 적은 가짜 토큰이 통과한다 — 절대 OFF 금지.
//   · 대리 승인은 티켓 부족분(ticket_topup) 주문만. 상태·금액·멱등·예치금·좌석 검사는 회원 경로와 똑같이 탄다.
//   · 회원 JWT 경로는 그대로다 — 회원 토큰은 role 이 authenticated 라 asOwner 를 실어도 서버 경로가 되지 않는다.
//
// 🔧 2026-11-16 (적대 리뷰 S1-RV-01 · S1-RV-02) 겹친 승인 요청이 카드만 긁고 티켓은 안 붙이던 것
//   · 승인 응답이 DONE 이 아니면 결제를 먼저 조회한다 — 이 주문의 DONE 결제면 그대로 잇는다.
//   · 애매한 응답(409 IDEMPOTENT_REQUEST_PROCESSING · 5xx · 네트워크 · ALREADY_PROCESSED_PAYMENT 등)은 주문을 건드리지 않고 {retry:true}.
//   · 분명한 거절만 failed — 서버 대리 경로(로그인 없는 호출)는 결제키가 정말 이 주문의 결제일 때만.
//   · 확정은 pending 또는 failed 에서 paid 로(토스가 DONE 이라고 했다) · 0행이면 주문을 다시 읽는다 — 닫혔으면 카드 승인을 취소하고 알린다.
//   · 승인 멱등 키에 결제키를 넣는다(엉터리 결제키로 먼저 부른 응답이 진짜 승인에 되돌아오지 않게).
//   · 자동 취소가 실패한 주문(paid · *_refund_failed)은 「완료」가 아니라 그 결과를 돌려준다 · 슈퍼어드민 알림.
//
// 🔧 2026-11-16 (재검증 RC-S1-01) 잡은 뒤 · 결과 전의 「paid」를 남이 「완료」로 읽던 것
//   주문을 paid 로 잡는 순간부터 예치금 차감 · 좌석 전환(또는 좌석 상실 → 카드 취소)이 끝날 때까지 1~3초 동안, 그 주문을 읽은 쪽
//   (크롬 새로고침 → toss-return · 앱 결제 대기 시트 · 같은 결제를 다시 부른 호출)이 「결제가 완료되었습니다」라고 했다 — 끝은 seat_lost(티켓 없음)일 수 있다.
//   → 잡을 때 표시를 단다: fail_reason = 'unknown:converting:<nonce>'(티켓 부족분 주문만 · 카드 후속 판 CARD_FAIL_V2 와 같은 이름)
//     성공 길은 맨 끝(좌석 전환 뒤)에 이 표시를 지우고, 실패 길(seat_lost · deposit_short)은 그 결과로 덮어쓴다.
//   · paid 를 읽는 곳(아래 paidOrderReply — 처음 읽은 주문 · 잡기 0행 뒤 다시 읽은 주문)은 표시가 있으면:
//     ① 이 주문의 살아 있는 티켓이 있으면 → 끝난 것(표시만 남았다) · 표시를 지우고 「이미」
//     ② 표시가 3분이 안 됐으면 → 최대 약 10초 다시 읽으며 기다린다(보통 1~3초면 끝난다) · 그래도 남으면 {error:'processing', retry:true}
//     ③ 3분이 넘었으면(함수가 도중에 죽었다) → 「완료」라 하지 않는다 · 슈퍼어드민에게 한 번만 알린다(표시 끝에 ':alerted' — 조건부로 붙여 겹친 호출도 한 번)
//        {error:'processing', stale:true} — 앱·크롬은 좌석을 풀지 않고 「구매 내역 확인 · 없으면 TAAM 문의」
//   · 잡는 응답만 잃었으면(claimErr) 주문을 다시 읽어 이 호출의 표시면 그대로 잇는다(다음 호출이 영영 「처리 중」을 보지 않게).
//   · 잡을 때 metadata 를 덮지 않고 합친다(hold_purchase_id 를 지키기 — 서버 홀드 지킴 20261116_card_hold_keep.sql 이 처리 중 주문의 홀드를 그 칸으로 찾는다).
//
// 🔧 2026-11-16 (적대 리뷰 1차 · 돈) 응답을 잃은 쓰기와 실패한 환원을 「안 됐다」·「됐다」로 단정하지 않는다
//   · S1-MONEY-01 좌석 상실·예치금 부족에서 예치금 환원(RPC)이 실패하면 종전엔 삼키고 「전액 환불」이라 했다(회원 예치금이 조용히 사라짐) →
//     원장을 다시 세어 확인하고, 안 돌아갔으면 사유 〈무엇〉_dep_failed_〈카드〉 · 슈퍼어드민 「예치금 환원 실패」 알림 · 응답 deposit_refunded:false(refunded 는 둘 다 됐을 때만 true).
//   · S1-MONEY-02 예치금 차감 RPC 가 커밋된 뒤 응답만 잃으면(504 · 연결 끊김) 「0 원 뺐다」로 보고 카드를 취소해 예치금이 남의 손에 남았다 →
//     LEDGER_INSUFFICIENT(분명한 거부) 밖의 실패는 이 주문의 원장(metadata.order_id)을 다시 센다 · 다 빠졌으면 그대로 확정을 잇고 · 못 세면 _dep_unknown + 알림.
//   · S1-MONEY-03 홀드 → 구매 전환(UPDATE · 폴백 INSERT)이 커밋된 뒤 응답만 잃으면 같은 구매 id 로 다시 넣다 DUPLICATE 로 막혀 좌석 상실로 보고
//     예치금·카드를 다 돌려줬다(공짜 좌석) → 쓰기 오류마다 이 주문으로 전환된 행이 있는지 본다 · 있으면 확정 · 못 읽으면 아무것도 되돌리지 않고
//     처리 중 표시에 ':alerted' + 슈퍼어드민 「확정 결과 모름」 알림({error:'processing', stale:true}).
//   · S1-MONEY-04 처리 중 표시가 남은 채 정상 취소된 구매를 「처리가 멈췄다」로 보고 「티켓이 없으면 승인취소」 알림을 보냈다 →
//     「전환됐나」(hold 가 아닌 행이 이 주문번호를 가진다)로 본다(orderTicketConverted).
//
// 🔧 2026-11-16 (적대 리뷰 2차 · 돈) 응답을 잃은 쓰기는 **늦게 커밋될 수 있다** — 오류 직후 한 번 읽은 「없음」을 「안 됐다」로 믿지 않는다
//   1차 수정은 쓰기 오류 뒤 원장·티켓을 **바로** 한 번 다시 읽었다. 게이트웨이 504 · 연결 끊김은 PostgREST 의 트랜잭션이 아직 도는 중일 수 있어
//   (라이브 authenticator statement_timeout · lock_timeout 8초) 그 한 번은 「아직 커밋 전」을 「안 됐다」로 읽었다:
//   · S1R2-MONEY-01 차감이 늦게 커밋 → 「0 원 뺐다」 → 카드 취소 · 「전액 환불」 · 알림 없음 → 그 뒤 예치금이 빠졌다(조용한 손실)
//   · S1R2-MONEY-02 홀드 전환 · 폴백 INSERT 가 늦게 커밋 → 좌석 상실로 보고 예치금·카드를 다 돌려줬다 → 그 뒤 티켓이 살았다(공짜 좌석)
//   · S1R2-MONEY-03 환원이 늦게 커밋 → 「환원 실패 — 예치금 부여로 돌려주세요」 알림 → 운영자가 따르면 두 번 지급
//   → SQLSTATE 가 붙은 DB 오류(dbRolledBack — 트랜잭션이 롤백됐다)만 분명한 실패로 본다. 그 밖(5xx · 네트워크 · 코드 없음)은
//     쓰기를 보낸 때부터 TX_SETTLE_MS(12초 — 8초 제한 + 여유) 동안 1초마다 다시 읽는다. 그래도 안 보이면 「안 됐다」가 아니라 **모름**:
//     차감 → _dep_unknown(카드 취소 · 슈퍼어드민 「차감 결과 모름」) · 전환 → convert_unknown(아무것도 되돌리지 않고 알림) ·
//     환원 → _dep_unknown(「환원 결과 모름 — 원장의 환원 줄을 먼저 확인」 · deposit_refund_unknown).
//     단 홀드 전환(UPDATE)은 정해질 때까지 안 보이면 **같은 조건부 UPDATE 를 한 번** 다시 보낸다(status = 'hold' 일 때만 바뀌는 문장이라 겹쳐도 한 번만 반영된다) —
//     실행되지도 않은 문장(502·503) 때문에 카드·예치금만 빠진 주문을 사람이 풀지 않게. 다시 보낸 것도 오류면 그때 convert_unknown. 🔧 2026-11-21 (S1R3-MONEY-02) 폴백 INSERT 도 한 번 다시 보낸다(중복 가드가 두 줄을 막는다 — 같은 회차 추가 예외가 있을 때만 빼고).
//   · S1R2-MONEY-04 잡기(paid) 응답을 잃은 뒤 다시 읽기도 같은 방식(한 번 실패하면 손을 떼 아무도 처리하지 않던 것).
//   · S1R2-MONEY-05 좌석 상실 · 예치금 부족으로 주문을 닫는 쓰기를 확인하고(.select) 다시 한다. 끝내 못 쓰면 실제 결과(카드 취소 · 예치금 환원)를
//     담아 슈퍼어드민에게 알린다(close_unrecorded — 「이미 돌려준 것은 다시 돌려주지 마세요」). 나중에 그 주문을 읽은 쪽(paidOrderReply)은
//     처리 중 표시가 오래됐으면 토스·원장을 보고, 카드가 전부 취소됐고 이 주문으로 빠진 예치금이 없으면 「완료 모름」이 아니라 닫힌 주문으로 고쳐 적는다.
//
// 🔧 2026-11-21 (적대 리뷰 3차 · 돈) 멈춘 주문을 사람만 풀던 것 · 실행되지 않은 폴백 INSERT · 승인 기한 · 승인 거절의 좌석
//   · S1R3-MONEY-01 처리 중 표시가 남은 채 멈춘 주문(paid · unknown:* — 함수가 도중에 죽음 · 전환 결과 모름 · 잡기 응답 잃음)은 알림 한 번뿐이었고,
//     회원이 「결제하기」를 다시 누르면 새 주문이 같은 홀드를 사 **두 번 청구**됐다(어디서도 안 보였다). →
//     ① toss-order 가 같은 홀드·같은 회차에 결과 모르는 주문이 있으면 새 주문을 만들지 않는다(payment_pending)
//     ② 잡은 지(metadata.claim_at) 10분이 넘은 멈춘 주문은 읽은 쪽이 **이어받는다**(TAKEOVER_MS — Edge 실행 상한 400초 · DB 문장 8초를 한참 넘긴 때라
//        처음 함수가 살아 있을 수 없다): 표시를 새 것으로 조건부 교체(CAS — 둘이 동시에 이어받지 않는다) → 토스에서 결제를 다시 보고
//        DONE 이면 원장에 빠진 만큼(0 이면 새로 · 다 빠졌으면 건너뜀)으로 좌석 전환을 마저 한다(홀드가 남의 것이 됐거나 풀렸으면 폴백 INSERT 가
//        막혀 좌석 상실 → 예치금 환원 · 카드 자동 취소) · 전부 취소됐으면 남은 예치금을 돌려주고 닫는다. 하나라도 모르면 종전대로 알림.
//     ③ 알림 문구 — 「티켓이 있나」는 **이 주문번호로 확정된 티켓**만 센다(같은 회차를 뒤 주문이 산 티켓은 이 주문의 것이 아니다).
//   · S1R3-MONEY-02 홀드가 이미 풀려 폴백 INSERT 를 보냈는데 그 문장이 실행되지 않았다(502·503 · PGRST000~003)면 종전(406fce3~)은 「결과 모름」(카드·예치금은 빠지고
//     티켓 없음 — 사람이 풀어야 한다)이었다. 정해질 때까지 안 보이면 **한 번 다시 보낸다** — 같은 회원·같은 회차의 살아 있는 행은 중복 가드
//     (trg_taam_guard_ticket_unique · service_role 도 적용 · 회원 잠금)가 DUPLICATE_PURCHASE 로 막으므로 두 줄이 생기지 않는다. 막히면 이 주문의 행을 다시 보고
//     있으면 확정 · 없으면 좌석 상실(자동 환불). 슈퍼어드민이 그 회원·회차에 「같은 회차 추가」 예외를 줬으면 다시 보내지 않는다(그때만 두 줄이 가능).
//     PGRST000~003(연결 못 함 · 풀 대기 시간 초과 — 문장이 실행되지 않았다)은 12초를 기다리지 않는다 — 예치금 차감·환원·잡기는 분명한 실패(dbRolledBack),
//     좌석 전환·폴백 INSERT 는 「정해졌고 없다」로 보고 한 번 다시 보낸다(dbNotExecuted).
//   · S1R3-HK3-02 토스의 승인 기한(약 10분)은 **결제 인증 뒤부터**다 — 주문 시각부터 12분만 지키던 홀드가 인증을 늦게 한 결제의 확인 중에 풀렸다.
//     결제키를 처음 받은 순간(승인 요청 직전) 미결제 주문에 'unknown:approving' 을 단다(updated_at = 그 시각) — 서버 홀드 지킴이 그 시각부터 12분을 센다.
//   · S1R3-HK3-01 크롬에서 토스가 승인을 분명히 거절해 failed 로 적은 주문은 metadata.refused_at 을 단다 — 서버 홀드 지킴이 거절 뒤 12분 동안
//     그 좌석을 지킨다(크롬·앱 화면이 「같은 좌석으로 다시 결제」를 약속한다).
//
// 필요한 시크릿 (Supabase Dashboard → Edge Functions → Secrets)
//   TOSS_SECRET_KEY     = live_sk_...   국내 MID(playtauif6)
//   TOSS_SECRET_KEY_USD = live_sk_...   해외 MID(playtaamusd) — USD 승인 · KRW 정산
//   TOSS_SECRET_KEY_JPY = live_sk_...   해외 MID(playtaamjpy) — JPY 승인 · KRW 정산
//   ⚠ 코드·커밋에 절대 넣지 말 것
//
// 외화 주문(USD/JPY)의 원칙 — docs/TOSS_GOLIVE.md
//   승인은 주문의 통화·금액(amount·currency) 그대로, 원화 쪽 정산(예치금 차감·티켓
//   확정·기록)은 주문 생성 때 서버가 얼려둔 settle_krw 로 한다. 둘을 섞지 않는다.
// ════════════════════════════════════════════════════════════

import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

// 🆕 2026-11-16 서버(service_role) 토큰인가 — 환경변수 키와 같거나 role 클레임이 service_role.
//   클레임은 디코드만 한다(서명은 게이트웨이 verify_jwt=true 가 본다 — notify-restock · send-push 와 같은 방식)
function isServiceToken(t: string, svc: string): boolean {
  const tok = String(t || '').trim();
  if (!tok) return false;
  if (svc && tok === svc) return true;
  try {
    const seg = tok.split('.')[1] || '';
    const pad = seg.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat((4 - seg.length % 4) % 4);
    const claims = JSON.parse(atob(pad));
    return !!claims && claims.role === 'service_role';
  } catch (_e) { return false; }
}

// ── 🆕 2026-11-16 토스 호출 · 애매한 응답 판정 (toss-invite-pay 와 같은 규칙) ──
type TossRes = { ok: boolean; status: number; body: Record<string, any> };
async function tossFetch(secret: string, path: string, method: string, body?: unknown, idem?: string): Promise<TossRes> {
  const h: Record<string, string> = { 'Authorization': 'Basic ' + btoa(`${secret}:`), 'Content-Type': 'application/json' };
  if (idem) h['Idempotency-Key'] = idem;
  try {
    const r = await fetch('https://api.tosspayments.com' + path, { method, headers: h, body: body ? JSON.stringify(body) : undefined });
    const j = await r.json().catch(() => ({}));
    return { ok: r.ok, status: r.status, body: (j && typeof j === 'object') ? j as Record<string, any> : {} };
  } catch (_e) {
    return { ok: false, status: 0, body: { code: 'NETWORK_ERROR' } };   // 네트워크 — 애매(승인됐을 수 있다)
  }
}
function tossConfirmCall(secret: string, paymentKey: string, orderId: string, amount: number): Promise<TossRes> {
  const idem = (`taam-confirm-${orderId}-${paymentKey}`).slice(0, 300);
  return tossFetch(secret, '/v1/payments/confirm', 'POST', { paymentKey, orderId, amount }, idem);
}
function tossGetPayment(secret: string, paymentKey: string): Promise<TossRes> {
  return tossFetch(secret, `/v1/payments/${encodeURIComponent(paymentKey)}`, 'GET');
}
// 승인 실패가 「다시 해 볼 일」인가(승인이 실제로 됐을 수 있다) — 분명한 거절(카드 거절·한도·없는 결제 등 4xx)만 실패로 굳힌다
const TOSS_RETRY = /^(ALREADY_PROCESSED_PAYMENT|PROVIDER_ERROR|FAILED_INTERNAL_SYSTEM_PROCESSING|FAILED_PAYMENT_INTERNAL_SYSTEM_PROCESSING|UNKNOWN_PAYMENT_ERROR|NETWORK_ERROR|IDEMPOTENT_REQUEST_PROCESSING)$/;
function tossAmbiguous(t: TossRes): boolean {
  return t.status === 0 || t.status >= 500 || t.status === 409 || TOSS_RETRY.test(String(t.body?.code || '')) || (t.ok && t.body?.status !== 'DONE');
}
// 주문에 남길 토스 응답 — 고른 칸만
function pickToss(t: Record<string, any>) {
  return { status: t?.status ?? null, code: t?.code ?? null, message: typeof t?.message === 'string' ? t.message.slice(0, 200) : null,
           orderId: t?.orderId ?? null, totalAmount: t?.totalAmount ?? null, method: t?.method ?? null };
}
// 승인은 됐는데 확정하지 못하고 카드를 취소했다(또는 취소까지 실패했다) — 그 결과를 회원 화면이 그대로 말하게
//   🔧 2026-11-16 (S1-MONEY-01) 사유 가운데 _dep_failed · _dep_unknown = 쓴 예치금을 자동으로 돌려주지 못했다(또는 빠졌는지 모른다) —
//     refunded 는 「전부 자동으로 돌아갔다」일 때만 true(옛 앱이 「전액 환불됩니다」라고 말하지 않게) · card_refunded · deposit_refunded 를 따로 준다
const CLOSED_RE = /^(seat_lost|deposit_short|amount_mismatch_toss|order_closed)(?:_dep_(failed|unknown))?_(refunded|refund_failed)$/;
function closedReport(o: Record<string, any> | null, orderId: string): Record<string, unknown> | null {
  const m = CLOSED_RE.exec(String(o?.fail_reason || ''));
  if (!m) return null;
  const card = m[3] === 'refunded', dep = !m[2];
  return { ok: false, error: m[1], refunded: card && dep, card_refunded: card, deposit_refunded: dep, orderId };
}

// ── 🆕 2026-11-16 (RC-S1-01) 처리 중 표시 ──
const MARK_PREFIX = 'unknown:';          // 카드 후속 판(CARD_FAIL_V2)과 같은 접두어 — 앱·결제 내역이 「결과 확인 중」으로 읽는다
const MARK_STALE_MS = 3 * 60000;         // 이보다 오래된 표시 = 함수가 도중에 죽었다(정상은 1~3초)
const MARK_WAIT_TRIES = 10;              // 젊은 표시를 기다리는 횟수(1초 간격 · 약 10초)
// 🆕 2026-11-21 (S1R3-MONEY-01) 잡은 지 이만큼 지난 멈춘 주문은 읽은 쪽이 이어받는다 — Edge 실행 상한(400초) · DB 문장 상한(8초)을 한참 넘긴 때다
const TAKEOVER_MS = Number(Deno.env.get('TAAM_TAKEOVER_MS') || '') || 10 * 60000;
// 🆕 2026-11-21 (S1R3-HK3-02) 결제키를 처음 받은 미결제 주문의 표시 — 서버 홀드 지킴이 이 표시를 단 때(updated_at)부터 승인 기한을 센다(카드 후속 판과 같은 이름)
const APPROVING_MARK = MARK_PREFIX + 'approving';
const sleepMs = (ms: number) => new Promise((r) => setTimeout(r, ms));
// 🆕 2026-11-16 (적대 리뷰 2차 S1R2-MONEY-01~04) 응답을 잃은 쓰기가 늦게 커밋될 수 있는 시간 — 라이브 authenticator 의 statement_timeout · lock_timeout(8초) + 여유.
//   이 시간이 지나면 그 문장은 커밋됐거나 롤백됐다. (하네스는 TAAM_TX_SETTLE_MS 로 줄인다 — 운영에는 두지 않는다)
const TX_SETTLE_MS = Number(Deno.env.get('TAAM_TX_SETTLE_MS') || '') || 12000;
// PostgreSQL SQLSTATE(5글자)가 붙은 오류 = DB 가 문장을 거절해 트랜잭션이 롤백됐다(분명히 안 됐다).
//   코드 없음(게이트웨이 5xx · 연결 끊김 · PGRST*) · 연결 오류(08xxx)는 결과를 모른다 — 늦게 커밋될 수 있다
function dbRolledBack(err: unknown): boolean {
  const c = String((err as Record<string, unknown> | null)?.code ?? '');
  // 🆕 2026-11-21 (적대 리뷰 3차 S1R3-MONEY-02) PostgREST 자체 오류 PGRST000~003 = DB 에 붙지 못했다(연결 · 스키마 캐시 · 풀 대기 시간 초과) — 문장이 실행되지 않았다
  if (dbNotExecuted(err)) return true;
  return /^[0-9A-Z]{5}$/.test(c) && !/^08/.test(c);
}
// 🆕 2026-11-21 (S1R3-MONEY-02) 문장이 DB 에 닿지도 않았다(PGRST000~003) — 롤백(거절)과 달리 「같은 문장을 다시 보내면 된다」(좌석 전환 · 폴백 INSERT 는 한 번 다시 보낸다)
function dbNotExecuted(err: unknown): boolean {
  return /^PGRST00[0-3]$/.test(String((err as Record<string, unknown> | null)?.code ?? ''));
}
// 쓰기를 보낸 때(sentAt)부터 TX_SETTLE_MS 까지 1초마다 read 를 다시 부른다 — done 이 참이면 그 값, 끝내 아니면 마지막 값
async function readUntilSettled<T>(sentAt: number, read: () => Promise<T>, done: (v: T) => boolean): Promise<T> {
  let v = await read();
  while (!done(v) && Date.now() < sentAt + TX_SETTLE_MS) {
    await sleepMs(Math.max(50, Math.min(1000, sentAt + TX_SETTLE_MS - Date.now())));
    v = await read();
  }
  return v;
}
function markAgeMs(o: Record<string, any>): number {
  // 잡은 시각 = updated_at(trg_touch_payment_orders) — 없으면 승인 시각 → 주문 시각. 읽을 수 없으면 「오래됨」으로 본다(완료라 하지 않는 쪽)
  const t = Date.parse(String(o?.updated_at || o?.approved_at || o?.created_at || ''));
  return Number.isFinite(t) ? Math.max(0, Date.now() - t) : Number.MAX_SAFE_INTEGER;
}
// 이 주문으로 좌석 전환이 끝났나(확정된 적이 있나) — found true · false · null(못 읽음)
//   🔧 2026-11-16 (S1-MONEY-04) 「지금 살아 있나」가 아니라 「전환됐었나」로 본다 — 확정 뒤 회원이 정상 취소한 티켓(cancelled)도 전환의 증거다.
//     종전엔 처리 중 표시가 남은 채 취소된 구매를 「처리가 멈췄다」로 읽어 슈퍼어드민에게 「티켓이 없으면 승인취소」 알림을 보냈다(과환불 유도).
//   order_id 는 홀드 → active 전환(UPDATE) · 폴백 INSERT 가 status 와 함께 한 문장으로 적는다. 회원은 이 칸을 못 쓴다
//   (결제 사실 칸 가드 — INSERT 때 지움 · UPDATE 때 되돌림) → hold 가 아닌 행이 이 주문번호를 가지면 전환이 커밋된 것이다.
//   🔧 2026-11-20 (적대 리뷰 2차 S1R2-MONEY-04 와 같은 결) 읽기가 한 번 실패했다고 「모름」으로 끝내지 않는다 — 한 번 더 읽는다(원장 다시 세기 ledgerTakenForOrder 와 같다).
//     DB 가 분명히 거절한 전환(좌석 매진 등)인데 이 읽기 한 번이 실패하면 자동 환불 대신 「결과 모름」(사람이 풀어야 한다)이 됐다
async function orderTicketConverted(admin: ReturnType<typeof createClient>, userId: string, orderId: string): Promise<{ found: boolean | null; purchaseId: string }> {
  for (let i = 0; i < 2; i++) {
    try {
      const { data, error } = await admin.from('tickets').select('purchase_id,status')
        .eq('user_id', userId).eq('extra_data->>order_id', orderId).limit(5);
      if (!error && Array.isArray(data)) {
        const row = data.find((t: Record<string, unknown>) => String(t?.status || '').toLowerCase() !== 'hold');
        return row ? { found: true, purchaseId: String(row.purchase_id || '') } : { found: false, purchaseId: '' };
      }
    } catch (_e) { /* 아래에서 한 번 더 */ }
    if (i === 0) await sleepMs(600);
  }
  return { found: null, purchaseId: '' };
}
// 🆕 2026-11-16 (S1-MONEY-02 · 01) 이 주문으로 실제로 빠진 예치금(주머니별) — 원장이 근거다. null = 못 읽음
//   차감 줄(ticket_purchase · 음수)에서 이 주문의 환원 줄(ticket_refund · 양수)을 뺀다. 차감·환원 RPC 의 응답을 잃었을 때 다시 센다
async function ledgerTakenForOrder(admin: ReturnType<typeof createClient>, userId: string, orderId: string): Promise<{ fromMem: number; fromGen: number } | null> {
  for (let i = 0; i < 2; i++) {
    try {
      const { data, error } = await admin.from('deposit_transactions').select('deposit_type,change_type,amount')
        .eq('user_id', userId).eq('metadata->>order_id', orderId).in('change_type', ['ticket_purchase', 'ticket_refund']).limit(50);
      if (!error && Array.isArray(data)) {
        let mem = 0, gen = 0;
        for (const r of data as Record<string, unknown>[]) {
          const a = Number(r.amount) || 0;
          const pocket = String(r.deposit_type || '') === 'membership' ? 'm' : 'g';
          let d = 0;
          if (r.change_type === 'ticket_purchase' && a < 0) d = -a;
          else if (r.change_type === 'ticket_refund' && a > 0) d = -a;
          if (pocket === 'm') mem += d; else gen += d;
        }
        return { fromMem: Math.max(0, mem), fromGen: Math.max(0, gen) };
      }
    } catch (_e) { /* 아래에서 한 번 더 */ }
    if (i === 0) await sleepMs(700);
  }
  return null;
}
// 🆕 2026-11-16 (S1-MONEY-01) 차감한 예치금을 돌려주고 결과를 본다 — 'ok' · 'failed' · 'unknown'
//   RPC 가 실패했으면 원장을 다시 세어(응답만 잃었을 수 있다) 이 주문으로 빠진 돈이 남았는지 본다.
//   🔧 2026-11-16 (적대 리뷰 2차 S1R2-MONEY-03) DB 가 거절한 오류(SQLSTATE · 롤백)만 'failed' — 코드 없는 실패(504 · 연결 끊김)는 환원이 늦게 커밋될 수 있다:
//     정해질 때까지(TX_SETTLE_MS) 원장을 다시 보고, 그래도 남았으면 'unknown'(「환원 실패」라 하지 않는다 — 운영자가 이미 돌아간 돈을 또 부여하지 않게)
async function refundDepositChecked(
  admin: ReturnType<typeof createClient>, userId: string, parts: { fromMem: number; fromGen: number },
  orderId: string, purchaseId: string, why?: string,
): Promise<'ok' | 'failed' | 'unknown'> {
  if (Math.max(0, Math.round(parts.fromMem || 0)) + Math.max(0, Math.round(parts.fromGen || 0)) <= 0) return 'ok';
  const sentAt = Date.now();
  try {
    await refundDeposit(admin, userId, parts, orderId, purchaseId, why);
    return 'ok';
  } catch (e) {
    const back = (v: { fromMem: number; fromGen: number } | null) => !!v && v.fromMem + v.fromGen <= 0;
    if (dbRolledBack(e)) {
      const left = await ledgerTakenForOrder(admin, userId, orderId);
      if (back(left)) { console.warn('[deposit] 환원은 거절됐지만 원장엔 돌아가 있다', orderId); return 'ok'; }
      return 'failed';
    }
    const left = await readUntilSettled(sentAt, () => ledgerTakenForOrder(admin, userId, orderId), back);
    if (back(left)) { console.warn('[deposit] 환원 응답은 잃었지만 원장에 들어갔다', orderId); return 'ok'; }
    console.error('[deposit] 환원 결과 모름(응답을 잃음 · 원장에 아직 안 보임)', orderId);
    return 'unknown';
  }
}
// 승인 뒤 확정을 못 해 닫은 주문의 사유 — 〈무엇〉[_dep_failed|_dep_unknown]_〈refunded|refund_failed〉
//   카드 쪽(refunded · refund_failed)이 언제나 끝이다 — 「/_refund_failed$/ = 카드 취소 실패」로 읽는 곳(앱 · 결제 내역)이 그대로 맞는다
function closeReason(base: string, canceled: boolean, dep: 'ok' | 'failed' | 'unknown'): string {
  return base + (dep === 'ok' ? '' : '_dep_' + dep) + (canceled ? '_refunded' : '_refund_failed');
}
// 🆕 2026-11-16 (적대 리뷰 2차 S1R2-MONEY-05) 주문을 닫는 쓰기 — 바뀐 줄을 돌려받아 확인하고(.select) 실패하면 두 번 더 한다(같은 값이라 겹쳐도 같다).
//   끝내 확인 못 하면 마지막으로 읽어 이미 그 값이면 됐다고 본다. false = 기록 못 함(처리 중 표시가 남는다 — 호출자가 실제 결과를 담아 알린다)
async function writeOrderClose(admin: ReturnType<typeof createClient>, orderId: string, patch: { status: string; fail_reason: string }): Promise<boolean> {
  for (let a = 0; a < 3; a++) {
    if (a) await sleepMs(600);
    try {
      const { data, error } = await admin.from('payment_orders').update(patch).eq('order_id', orderId).select('order_id');
      if (!error && Array.isArray(data) && data.length) return true;
      if (error) console.warn('[toss-confirm] 주문 닫기 쓰기 실패', orderId, a + 1, String(error.message || '').slice(0, 120));
    } catch (e) { console.warn('[toss-confirm] 주문 닫기 쓰기 예외', orderId, a + 1, String((e as Error)?.message || e).slice(0, 120)); }
  }
  try {
    const { data } = await admin.from('payment_orders').select('status, fail_reason').eq('order_id', orderId).maybeSingle();
    if (data && data.status === patch.status && String(data.fail_reason || '') === patch.fail_reason) return true;
  } catch (_e) { /* 아래 */ }
  console.error('[toss-confirm] 주문 닫기를 기록하지 못했다 — 처리 중 표시가 남는다', orderId, patch.fail_reason);
  return false;
}
const ORDER_COLS = 'order_id,user_id,purpose,amount,currency,status,payment_key,fail_reason,metadata,approved_at,updated_at,created_at';
// 🆕 2026-11-16 (S1R2-MONEY-05) 처리 중 표시가 오래된 주문 — 카드가 토스에서 전부 취소됐고 이 주문으로 빠진 예치금이 없으면(원장 0) 닫힌 주문으로 고쳐 적는다.
//   하나라도 모르면(토스 조회 실패 · 원장 못 읽음 · 아직 승인 상태 · 예치금이 남음) 손대지 않는다(null) — 사람(슈퍼어드민 알림)이 본다
async function repairClosedOrder(admin: ReturnType<typeof createClient>, row: Record<string, any>, orderId: string, userId: string, fr: string): Promise<Record<string, unknown> | null> {
  try {
    const pk = String(row?.payment_key || '');
    if (!pk) return null;
    const cur = String(row?.currency || 'KRW').toUpperCase();
    const secret = Deno.env.get(cur === 'KRW' ? 'TOSS_SECRET_KEY' : 'TOSS_SECRET_KEY_' + cur) || '';
    if (!secret) return null;
    const t = await tossGetPayment(secret, pk);
    const b = t.body || {};
    if (!t.ok || String(b.orderId || '') !== orderId) return null;
    const allCanceled = b.status === 'CANCELED' || (b.status === 'PARTIAL_CANCELED' && Number(b.balanceAmount) === 0);
    if (!allCanceled) return null;
    const left = await ledgerTakenForOrder(admin, userId, orderId);
    if (!left || left.fromMem + left.fromGen !== 0) return null;
    const reason = closeReason('order_closed', true, 'ok');
    const { data } = await admin.from('payment_orders').update({ status: 'canceled', fail_reason: reason })
      .eq('order_id', orderId).eq('status', 'paid').eq('fail_reason', fr).select('order_id');
    if (!Array.isArray(data) || !data.length) return null;
    console.warn('[toss-confirm] 닫기 기록만 빠진 주문을 고쳐 적었다(토스 전부 취소 · 원장 0)', orderId, fr);
    return closedReport({ fail_reason: reason }, orderId);
  } catch (_e) { return null; }
}
// 🆕 2026-11-21 (S1R3-MONEY-01) 잡은 뒤 지난 시간 — metadata.claim_at(이 판부터 잡을 때 적는다). 없거나 못 읽으면 null(이어받지 않는다 — 알림만)
function claimAgeMs(o: Record<string, any>): number | null {
  const md = (o?.metadata && typeof o.metadata === 'object') ? o.metadata as Record<string, unknown> : {};
  const t = Date.parse(String(md.claim_at || ''));
  return Number.isFinite(t) ? Math.max(0, Date.now() - t) : null;
}
// 🆕 2026-11-21 (적대 리뷰 3차 S1R3-MONEY-01) 멈춘 주문 이어받기 — 처리 중 표시(unknown:*)가 남은 채 잡은 지 10분이 넘었고 이 주문으로 전환된 티켓이 없다.
//   종전엔 슈퍼어드민 알림 한 번뿐이었다 — 회원이 「결제하기」를 다시 누르면 새 주문이 같은 홀드를 사 두 번 청구됐다(toss-order 가 이제 그 새 주문을 막는다).
//   ① 토스에서 이 결제를 다시 본다(이 주문의 결제 · DONE 또는 전부 취소만 — 그 밖·못 읽음은 손대지 않는다)
//   ② 표시를 새 것으로 조건부 교체(CAS — 둘이 동시에 이어받지 않는다 · claim_at 도 새로 · 이어받은 쪽이 또 죽으면 10분 뒤 다시)
//   ③ (이어받기 전에) 원장에서 이 주문으로 빠진 예치금을 센다 — 카드가 전부 취소됐으면 닫는다(남은 예치금이 있으면 운영자가 이미 「예치금 부여」로
//      돌려줬을 수 있어 **돌려주지는 않고** 사유 order_closed_dep_unknown_refunded 로 닫는다 — 🔧 2026-11-21 출시 검토 S1SRV-R1-01: 종전엔 손을 떼 울타리가 24시간 막았다) · DONE 이면 0(아직 안 뺐다 → 종전대로 뺀다) 또는 deposit_used 전부(이미 뺐다 → 그 몫으로)로
//      좌석 전환을 마저 한다(settleTopup — 홀드가 아직 hold 면 전환 · 남의 주문이 가졌거나 풀렸으면 폴백 INSERT 가 중복·매진으로 막혀 좌석 상실 → 환원 · 자동 취소).
//      그 밖의 몫(일부만 빠짐)은 짐작하지 않는다 — 알림.
//   null = 이어받지 않았다(종전대로 알림 · stale).
async function healStuckOrder(
  admin: ReturnType<typeof createClient>, row: Record<string, any>, orderId: string, userId: string, fr: string,
): Promise<Response | null> {
  try {
    const pk = String(row?.payment_key || '');
    if (!pk || row?.purpose !== 'ticket_topup') return null;
    const cur = String(row?.currency || 'KRW').toUpperCase();
    const secret = Deno.env.get(cur === 'KRW' ? 'TOSS_SECRET_KEY' : 'TOSS_SECRET_KEY_' + cur) || '';
    if (!secret) return null;
    const t = await tossGetPayment(secret, pk);
    const b = t.body || {};
    if (!t.ok || String(b.orderId || '') !== orderId) return null;
    const expected = Number(row.amount);
    const tot = Number(b.totalAmount);
    const bal = Number(b.balanceAmount);
    const allCanceled = b.status === 'CANCELED' || (b.status === 'PARTIAL_CANCELED' && bal === 0);
    const done = b.status === 'DONE' && (!Number.isFinite(tot) || tot === expected) && (!Number.isFinite(bal) || bal === expected);
    if (!allCanceled && !done) return null;
    // ③ 원장 — 이어받기 전에 읽는다(읽기만). 못 읽으면 손대지 않는다
    const md0 = (row.metadata && typeof row.metadata === 'object') ? row.metadata as Record<string, unknown> : {};
    const taken = await ledgerTakenForOrder(admin, userId, orderId);
    if (!taken) return null;
    const takenSum = taken.fromMem + taken.fromGen;
    const depositUsed = Math.max(0, Number(md0.deposit_used || 0));
    // 카드가 전부 취소됐는데 이 주문으로 빠진 예치금이 남아 있다 — 운영자가 이미 「예치금 부여」로 돌려줬을 수 있다(그 줄에는 주문번호가 없다).
    //   자동으로 또 돌려주지 않는다(두 번 지급).
    //   🔧 2026-11-21 (출시 검토 S1SRV-R1-01) 그래도 주문은 **닫는다** — 종전엔 여기서 손을 떼(null) 주문이 paid · unknown:*:alerted 로 영원히 남았고,
    //     toss-order 의 울타리가 그 주문을 「결과 모름」으로 보고 같은 회차 카드 결제를 24시간 막았다(운영자가 알림 문구대로 카드 승인취소 · 예치금 부여를 한 뒤에도).
    //     사유 order_closed_dep_unknown_refunded = 카드는 취소됨 · 예치금은 자동으로 돌려주지 않았다(돌아갔는지 모름) — 앱은 「TAAM 이 확인해 돌려드립니다」(deposit_refunded:false).
    //     돈은 움직이지 않는다. 처음 알리는 주문(:alerted 아님)이면 슈퍼어드민에게 「예치금 확인」을 한 번 알린다(아래)
    // 일부만 빠졌다 — 짐작하지 않는다
    if (done && takenSum !== 0 && takenSum !== depositUsed) return null;
    // ② 이어받는다 — 표시가 그대로일 때만(CAS)
    const nonce = (globalThis.crypto && typeof crypto.randomUUID === 'function') ? crypto.randomUUID().slice(0, 12) : String(Date.now());
    const newMark = MARK_PREFIX + 'converting:' + nonce;
    const { data: took } = await admin.from('payment_orders')
      .update({ fail_reason: newMark, metadata: { ...md0, claim_nonce: nonce, claim_at: new Date().toISOString(), takeover_of: fr.slice(0, 120) } })
      .eq('order_id', orderId).eq('status', 'paid').eq('fail_reason', fr).select('order_id');
    if (!Array.isArray(took) || !took.length) {
      // 다른 호출이 먼저 이어받았거나 그 사이 끝났다 — 그쪽이 처리한다(다시 부르면 결과)
      return json({ ok: false, error: 'processing', paid: true, retry: true, orderId, reason: '결제를 확인하고 있습니다 — 잠시 후 구매 내역을 확인해 주세요' });
    }
    console.warn('[toss-confirm] 멈춘 주문을 이어받는다', orderId, fr, b.status, 'ledger=', takenSum);
    const order = { ...row, fail_reason: newMark, metadata: { ...md0, claim_nonce: nonce } };
    if (allCanceled) {
      // 카드는 이미 전부 취소됐다(자동 취소 뒤 기록만 못 함 · 운영자가 상점관리자에서 취소) — 닫는다.
      //   이 주문으로 남은 예치금이 없으면 order_closed_refunded · 남아 있으면 order_closed_dep_unknown_refunded(자동으로 돌려주지 않는다 — 위)
      const depLeft = takenSum > 0;
      const reason = closeReason('order_closed', true, depLeft ? 'unknown' : 'ok');
      const recorded = await writeOrderClose(admin, orderId, { status: 'canceled', fail_reason: reason });
      if (depLeft) {
        // 처음 알리는 주문이면(이미 「결과 모름」 알림을 보낸 주문은 그 문구가 「예치금이 남아 있으면 「예치금 부여」로 돌려주세요」라고 했다) 슈퍼어드민에게 한 번
        if (!/:alerted$/.test(fr) || !recorded) {
          await alertAdmins(admin, order, 'closed_dep_left', expected, { canceled: true, dep: 'unknown', depAmt: takenSum, unrecorded: !recorded }).catch(() => {});
        }
      } else if (!recorded) {
        await alertAdmins(admin, order, 'order_closed', expected, { canceled: true, dep: 'ok', depAmt: 0, unrecorded: true }).catch(() => {});
      }
      return json(closedReport({ fail_reason: reason }, orderId));
    }
    return await settleTopup(admin, userId, order, orderId, {
      secretKey: secret, tk: pk, approved: expected, expected, orderCur: cur, mark: newMark,
      takenBefore: takenSum > 0 ? taken : null,
    });
  } catch (e) {
    console.error('[toss-confirm] 이어받기 예외 — 손대지 않음', orderId, String((e as Error)?.message || e).slice(0, 160));
    return null;
  }
}
// paid 주문을 읽은 쪽의 답 — 처음 읽은 주문(멱등) · 잡기 0행 뒤 다시 읽은 주문(겹친 호출) 모두
async function paidOrderReply(
  admin: ReturnType<typeof createClient>, order: Record<string, any>, row0: Record<string, any>,
  orderId: string, userId: string, expected: number,
): Promise<Response> {
  let row = row0;
  for (let i = 0; ; i++) {
    const cr = closedReport(row, orderId);
    if (cr) return json(cr);
    if (row.status !== 'paid') return json({ ok: false, error: 'order_not_pending', status: row.status });
    const fr = String(row.fail_reason || '');
    if (!fr.startsWith(MARK_PREFIX)) {
      return json({ ok: true, already: true, orderId, amount: expected, purpose: order.purpose });
    }
    // ① 끝났는데 표시만 남았다(표시를 지우는 마지막 문장이 실패) — 티켓이 근거
    //   🔧 2026-11-16 (S1-MONEY-04) 이 주문으로 전환된 행이면(그 뒤 회원이 취소했어도) 끝난 것이다
    const cv = await orderTicketConverted(admin, userId, orderId);
    if (cv.found === true) {
      await admin.from('payment_orders').update({ fail_reason: null })
        .eq('order_id', orderId).eq('status', 'paid').eq('fail_reason', fr);
      return json({ ok: true, already: true, orderId, amount: expected, purpose: order.purpose });
    }
    const alerted = /:alerted$/.test(fr);
    const age = markAgeMs(row);
    // ② 젊은 표시 — 처리하는 호출이 곧 끝낸다. 다시 읽으며 기다린다
    if (!alerted && age < MARK_STALE_MS && i < MARK_WAIT_TRIES) {
      await sleepMs(1000);
      const { data: nx, error: nxErr } = await admin.from('payment_orders').select(ORDER_COLS).eq('order_id', orderId).maybeSingle();
      if (nxErr || !nx) {
        return json({ ok: false, error: 'processing', paid: true, retry: true, orderId, reason: '결제를 확인하고 있습니다 — 잠시 후 구매 내역을 확인해 주세요' });
      }
      row = nx as Record<string, any>;
      continue;
    }
    // ③ 오래된 표시 — 함수가 도중에 죽었다(또는 아주 느리다). 완료라 하지 않는다 · 슈퍼어드민에게 한 번만
    if (alerted || age >= MARK_STALE_MS) {
      // 🆕 2026-11-21 (적대 리뷰 3차 S1R3-MONEY-01) 잡은 지 TAKEOVER_MS(10분)가 넘었고 이 주문의 티켓이 없다 — 처음 함수는 살아 있을 수 없다.
      //   이 호출이 이어받아 끝낸다(좌석 전환 · 또는 좌석 상실로 환원·자동 취소). 하나라도 모르면 null — 종전대로 알림 · stale
      const ca = claimAgeMs(row);
      if (cv.found === false && ca !== null && ca >= TAKEOVER_MS) {
        const healed = await healStuckOrder(admin, { ...order, ...row }, orderId, userId, fr);
        if (healed) return healed;
      }
      // 🆕 2026-11-16 (적대 리뷰 2차 S1R2-MONEY-05) 닫기 기록만 못 한 주문인가 — 좌석 상실·예치금 부족으로 카드를 취소하고 예치금을 돌려준 뒤
      //   그 결과를 주문에 적는 쓰기가 실패하면 표시가 남는다. 처음 알리기 전에 한 번: 티켓이 정말 없고(false) · 토스에서 이 결제가 전부 취소됐고 ·
      //   이 주문으로 빠진 예치금이 남아 있지 않으면(원장 0) 닫힌 주문으로 고쳐 적고 그 결과를 돌려준다(「결과 모름 — 돌려주세요」 알림을 보내지 않는다)
      if (!alerted && cv.found === false) {
        const fixed = await repairClosedOrder(admin, row, orderId, userId, fr);
        if (fixed) return json(fixed);
      }
      if (!alerted) {
        const { data: fl } = await admin.from('payment_orders').update({ fail_reason: (fr + ':alerted').slice(0, 300) })
          .eq('order_id', orderId).eq('status', 'paid').eq('fail_reason', fr).select('order_id');
        if (Array.isArray(fl) && fl.length) {
          console.error('[toss-confirm] 처리 중 표시가 오래됐다 — 함수가 도중에 멈춘 듯 · 슈퍼어드민 알림', orderId, fr);
          await alertAdmins(admin, { ...order, ...row }, 'processing_stale', Number(order.amount)).catch(() => {});
        }
      }
      return json({ ok: false, error: 'processing', paid: true, stale: true, orderId,
                    reason: '카드 결제는 승인됐는데 처리 결과를 확인하지 못했습니다 — 구매 내역을 확인해 주시고, 없으면 TAAM 에 문의해 주세요' });
    }
    return json({ ok: false, error: 'processing', paid: true, retry: true, orderId, reason: '결제를 확인하고 있습니다 — 잠시 후 구매 내역을 확인해 주세요' });
  }
}

async function handle(req: Request): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });

  try {
    // 기본(국내) 시크릿. 외화 주문이면 주문 조회 후 통화별 시크릿으로 바꾼다 —
    // 토스는 MID 마다 키가 달라서, 국내 키로 외화 승인 호출하면 무조건 거절된다.
    let secretKey = Deno.env.get('TOSS_SECRET_KEY');
    if (!secretKey) {
      console.error('[toss-confirm] TOSS_SECRET_KEY 미설정');
      return json({ ok: false, error: 'server_not_configured' });
    }

    const body = await req.json().catch(() => ({}));
    const orderId = String(body.orderId || '').trim();
    const paymentKey = String(body.paymentKey || '').trim();
    // 클라이언트가 보낸 금액은 참고만 한다. 신뢰 기준은 DB 의 amount 다.
    const clientAmount = Number(body.amount || 0);

    if (!orderId || !paymentKey) {
      return json({ ok: false, error: 'missing_params' });
    }

    // ── 호출자 신원 확인 ──
    const authHeader = req.headers.get('Authorization') || '';
    if (!authHeader.startsWith('Bearer ')) {
      return json({ ok: false, error: 'unauthorized' }, 401);
    }

    const admin = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
    );

    // 🆕 2026-11-16 서버 대리 승인(toss-return) — 서버 토큰 + asOwner 일 때만. 주인은 주문을 읽은 뒤 정한다
    const asServer = body.asOwner === true
      && isServiceToken(authHeader.replace('Bearer ', ''), Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '');
    let user: { id: string };
    if (asServer) {
      user = { id: '' };
    } else {
    const { data: userData, error: userErr } = await admin.auth.getUser(
      authHeader.replace('Bearer ', ''),
    );
    const member = userData?.user;
    if (userErr || !member) {
      return json({ ok: false, error: 'unauthorized' }, 401);
    }
    user = member;
    }

    // ── 주문 조회 ──
    const { data: order, error: orderErr } = await admin
      .from('payment_orders')
      .select('*')
      .eq('order_id', orderId)
      .maybeSingle();

    if (orderErr) {
      console.error('[toss-confirm] 주문 조회 실패', orderErr);
      return json({ ok: false, error: 'order_lookup_failed' });
    }
    if (!order) {
      return json({ ok: false, error: 'order_not_found' });
    }
    if (asServer) {
      // 서버 대리 승인은 티켓 부족분 주문만 — 그 밖의 용도는 회원이 앱에서 승인한다
      if (order.purpose !== 'ticket_topup' || !order.user_id) {
        console.warn('[toss-confirm] 서버 대리 승인 거절 — 용도', orderId, order.purpose);
        return json({ ok: false, error: 'order_forbidden' }, 403);
      }
      user = { id: String(order.user_id) };
      console.log('[toss-confirm] 서버 대리 승인(toss-return) — 주문의 주인으로', orderId);
    }
    if (order.user_id !== user.id) {
      console.warn('[toss-confirm] 주문 소유자 불일치', orderId, order.user_id, user.id);
      return json({ ok: false, error: 'order_forbidden' }, 403);
    }

    // ── 멱등: 이미 승인된 주문 ──
    //   결제창 복귀 URL 은 새로고침·뒤로가기로 여러 번 열릴 수 있다.
    //   여기서 막지 않으면 예치금이 두 번 적립된다.
    if (order.status === 'paid') {
      // 🔧 2026-11-16 승인은 됐는데 확정을 못 해 자동 취소까지 실패한 주문(paid · seat_lost_refund_failed 등)을 「완료」로 말하지 않는다
      // 🔧 2026-11-16 (RC-S1-01) 처리 중 표시(unknown:*)가 있으면 「완료」가 아니다 — 기다리거나(젊음) 알린다(오래됨)
      return await paidOrderReply(admin, order, order, orderId, user.id, Number(order.amount));
    }
    if (order.status !== 'pending') {
      // 다른 호출이 승인 뒤 좌석·예치금 문제로 카드를 취소했다(canceled · seat_lost_refunded 등) — 그 결과를 그대로 알려 준다
      const cr = closedReport(order, orderId);
      if (cr) return json(cr);
      return json({ ok: false, error: 'order_not_pending', status: order.status });
    }

    // ── 외화 주문 → 통화별 시크릿 키 선택 ──
    const orderCur = String(order.currency || 'KRW').toUpperCase();
    if (orderCur !== 'KRW') {
      const fxSecret = Deno.env.get('TOSS_SECRET_KEY_' + orderCur);
      if (!fxSecret) {
        console.error('[toss-confirm] TOSS_SECRET_KEY_' + orderCur + ' 미설정');
        return json({ ok: false, error: 'server_not_configured', currency: orderCur });
      }
      secretKey = fxSecret;
    }

    const expected = Number(order.amount);
    if (clientAmount && clientAmount !== expected) {
      // 브라우저가 다른 금액을 주장하고 있다. 승인을 시도하지 않는다.
      console.warn('[toss-confirm] 금액 불일치', orderId, clientAmount, expected);
      await admin.from('payment_orders')
        .update({ status: 'failed', fail_reason: 'amount_mismatch_client' })
        .eq('order_id', orderId).eq('status', 'pending');
      return json({ ok: false, error: 'amount_mismatch' });
    }

    // ── 토스 승인 ──
    //   Idempotency-Key 로 토스 쪽 중복 승인도 막는다.
    //   🔧 2026-11-16 키에 결제키를 넣는다 — 같은 결제(주문 + 결제키)의 겹친 호출은 종전대로 한 번만 승인되고,
    //     주문번호만 아는 사람이 엉터리 결제키로 먼저 부른 응답(404)이 회원의 진짜 승인에 그대로 되돌아오지 않는다.
    //     키를 바꾼 뒤에도 옛 키로 이미 승인된 결제는 ALREADY_PROCESSED_PAYMENT → 아래 조회로 DONE 을 잇는다.
    // 🆕 2026-11-21 (적대 리뷰 3차 S1R3-HK3-02) 결제키를 처음 받았다 — 승인을 요청하기 전에 미결제 주문에 'unknown:approving' 을 단다(한 번만 · 이미 표시가 있으면 그대로).
    //   토스의 승인 기한(약 10분)은 결제 **인증** 뒤부터다. 서버 홀드 지킴(20261116_card_hold_keep.sql)은 표시를 단 때(updated_at)부터 12분 지키고,
    //   toss-order 는 그동안 같은 홀드로 새 카드 주문을 만들지 않는다(애매한 승인이 뒤늦게 될 수 있다 — 두 번 청구 방지). 실패해도 승인은 그대로 한다
    if (order.purpose === 'ticket_topup' && !order.fail_reason) {
      try {
        await admin.from('payment_orders').update({ fail_reason: APPROVING_MARK })
          .eq('order_id', orderId).eq('status', 'pending').is('fail_reason', null);
      } catch (_ae) { /* 표시는 부가 — 승인은 계속 */ }
    }
    // 🆕 2026-11-27 (출시 검토 2차 R2-SRV-01) 이 주문에 앞선 승인 요청이 있었다(처리 표시가 이미 달려 있다) — 같은 멱등 키의 응답은 토스가 저장한
    //   **첫 응답**이다(15일). 그 사이 운영자가 상점관리자에서 승인취소했어도 DONE 이 그대로 돌아온다 → 잡기 전에 토스의 지금 상태를 다시 본다(아래)
    const priorAttempt = order.fail_reason != null && String(order.fail_reason) !== '';
    let toss = await tossConfirmCall(secretKey, paymentKey, orderId, expected);
    let freshDone = false;   // DONE 을 승인 응답이 아니라 지금 조회로 확인했다

    if (!toss.ok || toss.body.status !== 'DONE') {
      // 🔧 2026-11-16 (적대 리뷰 S1-RV-01) 승인 응답이 DONE 이 아니라고 바로 주문을 failed 로 굳히지 않는다.
      //   같은 결제의 승인 요청이 겹치면(크롬 「다시 확인」 · 앱과 크롬 · 40초 제한 뒤 재호출) 뒤 요청은 토스에서
      //   409 IDEMPOTENT_REQUEST_PROCESSING 을 받는다 — 종전엔 그걸로 pending 주문을 failed 로 만들고, 곧 DONE 을 받은
      //   앞 요청은 확정(.eq pending)이 0행이라 「이미 처리됨」으로 끝났다: 카드는 승인됐는데 예치금·좌석·자동 취소·알림이 하나도 없었다.
      //   → 결제를 먼저 조회한다. 이 주문의 DONE 결제면 그대로 잇고, 애매한 응답(409·5xx·네트워크·처리 중)이면 아무것도 쓰지 않고 retry.
      const lk = await tossGetPayment(secretKey, paymentKey);
      const lkMine = lk.ok && String(lk.body?.orderId || '') === orderId;   // 이 결제키가 정말 이 주문의 결제다
      if (lkMine && lk.body?.status === 'DONE') {
        console.warn('[toss-confirm] 승인 응답은 DONE 이 아니었지만 조회하니 승인됨 — 잇는다', orderId, toss.status, toss.body?.code);
        toss = { ok: true, status: 200, body: lk.body };
        freshDone = true;
      } else if (tossAmbiguous(toss)) {
        const code = String(toss.body?.code || ('http_' + toss.status)).slice(0, 80);
        console.warn('[toss-confirm] 승인 결과가 애매하다 — 주문을 건드리지 않고 다시 확인', orderId, code);
        return json({ ok: false, error: 'confirm_retry', retry: true, reason: code });
      } else {
        const reason = String(toss.body?.message || toss.body?.code || `http_${toss.status}`);
        console.warn('[toss-confirm] 승인 실패', orderId, reason);
        // 회원 경로: 종전대로 failed. 서버 대리 경로(로그인 없는 호출): 결제키가 정말 이 주문의 결제일 때만 —
        //   주문번호만 아는 사람이 엉터리 결제키로 회원 주문을 닫지 못하게
        //   🆕 2026-11-21 (적대 리뷰 3차 S1R3-HK3-01) 토스의 거절로 닫았다는 표시(metadata.refused_at)를 단다 — 서버 홀드 지킴이 거절 뒤 12분 동안 그 좌석을 지킨다
        //     (크롬 · 앱 화면이 「같은 좌석으로 다시 결제」를 약속한다 · 앱 안 결제창에서 거절된 것(failUrl)은 주문이 pending 그대로라 이미 지켜졌다)
        if (!asServer || lkMine) {
          await admin.from('payment_orders')
            .update({ status: 'failed', fail_reason: reason.slice(0, 300),
                      metadata: { ...((order.metadata || {}) as Record<string, unknown>), toss: pickToss(toss.body), refused_at: new Date().toISOString() } })
            .eq('order_id', orderId).eq('status', 'pending');
        }
        return json({ ok: false, error: 'confirm_failed', reason: reason.slice(0, 200) });
      }
    }
    // 🆕 2026-11-27 (출시 검토 2차 R2-SRV-01) 앞선 승인 요청이 있던 주문의 DONE 은 저장된 첫 응답일 수 있다 — 토스의 **지금** 상태로 다시 확인하고 잡는다.
    //   종전: 승인 결과 모름(pending · unknown:approving) 알림을 받은 운영자가 상점관리자에서 승인취소한 뒤 회원이 「다시 확인」(크롬) · 다시 부름(앱)을 하면
    //   같은 멱등 키로 저장된 DONE 이 돌아와 잡고 → 예치금을 빼고 티켓을 만들었다(카드 몫은 이미 환불됨 — 그만큼 TAAM 손실 · 회원에게는 「결제 완료」).
    //   · 전부 취소(CANCELED · PARTIAL_CANCELED 잔액 0) → 주문을 닫는다(canceled · order_closed_refunded) — 예치금·좌석은 건드리지 않는다(미결제 주문은 아직 아무것도 안 뺐다)
    //   · 그 밖(일부 취소 · 금액 다름 · 다른 상태 · 조회 실패) → 손대지 않고 confirm_retry
    //   첫 승인 요청(표시 없음)은 종전대로 — 그 DONE 은 방금 받은 응답이다
    if (priorAttempt && !freshDone) {
      const fr = await tossGetPayment(secretKey, String(toss.body?.paymentKey || paymentKey));
      const fb = fr.body || {};
      if (!fr.ok || String(fb.orderId || '') !== orderId) {
        console.warn('[toss-confirm] 앞선 승인 요청이 있던 주문 — 지금 상태 조회 실패 · 손대지 않고 다시 확인', orderId, fr.status);
        return json({ ok: false, error: 'confirm_retry', retry: true, reason: 'recheck_failed' });
      }
      const fbal = Number(fb.balanceAmount);
      const allCanceled = fb.status === 'CANCELED' || (fb.status === 'PARTIAL_CANCELED' && fbal === 0);
      if (allCanceled) {
        // 🔧 2026-11-27 (출시 검토 3차 R3-SRV-LEDGERREAD) 미결제(pending) 주문은 아직 예치금을 뺀 적이 없다 — 잡기(pending→paid) 뒤에만 빼고 paid 가 pending 으로 돌아오는 길은 없다.
        //   종전: 원장 읽기가 실패하면(5xx 두 번) 「예치금 모름」으로 닫아 회원에게 「TAAM 이 확인 후 돌려드립니다」가 뜨고 알림도 없었다 → 읽기 실패는 「없음」(ok)으로 본다.
        //   원장에 이 주문 차감이 실제로 보이면(회원이 RPC 로 위조한 줄 정도뿐) 「모름」으로 닫고 슈퍼어드민에게 한 번 알린다(healStuckOrder 와 같은 알림)
        const taken = await ledgerTakenForOrder(admin, user.id, orderId);
        const takenSum = taken ? (taken.fromMem + taken.fromGen) : 0;
        const dep: 'ok' | 'unknown' = takenSum > 0 ? 'unknown' : 'ok';
        const reason = closeReason('order_closed', true, dep);
        console.warn('[toss-confirm] 저장된 DONE 이 돌아왔지만 토스에서는 이미 전부 취소됨 — 잡지 않고 주문을 닫는다', orderId, fb.status);
        const { data: closed } = await admin.from('payment_orders')
          .update({ status: 'canceled', fail_reason: reason,
                    metadata: { ...((order.metadata && typeof order.metadata === 'object') ? order.metadata as Record<string, unknown> : {}), toss: pickToss(fb), canceled_seen_at: new Date().toISOString() } })
          .eq('order_id', orderId).in('status', ['pending', 'failed']).select('order_id');
        if (!Array.isArray(closed) || !closed.length) {
          // 그 사이 다른 호출이 주문을 바꿨다 — 그 결과를 말한다(잡혔으면 paidOrderReply 가 처리 표시·결과를 본다)
          const { data: cur2 } = await admin.from('payment_orders').select(ORDER_COLS).eq('order_id', orderId).maybeSingle();
          if (cur2 && cur2.status === 'paid') return await paidOrderReply(admin, order, cur2 as Record<string, any>, orderId, user.id, expected);
          const cr2 = cur2 ? closedReport(cur2, orderId) : null;
          if (cr2) return json(cr2);
        }
        if (dep === 'unknown') {
          await alertAdmins(admin, order, 'closed_dep_left', expected, { canceled: true, dep: 'unknown', depAmt: takenSum,
            unrecorded: !(Array.isArray(closed) && closed.length) }).catch(() => {});
        }
        return json(closedReport({ fail_reason: reason }, orderId));
      }
      if (fb.status !== 'DONE' || (Number.isFinite(fbal) && fbal !== expected) || (Number.isFinite(Number(fb.totalAmount)) && Number(fb.totalAmount) !== expected)) {
        console.warn('[toss-confirm] 앞선 승인 요청이 있던 주문 — 토스의 지금 상태가 완료·전액이 아니다 · 손대지 않음', orderId, fb.status, fbal);
        return json({ ok: false, error: 'confirm_retry', retry: true, reason: 'recheck_' + String(fb.status || 'unknown').slice(0, 40) });
      }
      toss = { ok: true, status: 200, body: { ...toss.body, ...fb } };
    }
    const tossBody = toss.body;
    // 토스가 알려 준 주문·결제키로만 움직인다 — 다른 주문의 결제가 돌아왔으면 아무것도 잡지도 취소하지도 않는다
    if (tossBody.orderId && String(tossBody.orderId) !== orderId) {
      console.error('[toss-confirm] 토스 응답의 주문번호가 다르다 — 손대지 않음', orderId, tossBody.orderId);
      return json({ ok: false, error: 'confirm_retry', retry: true, reason: 'payment_mismatch' });
    }
    const tk = String(tossBody.paymentKey || paymentKey);

    // 토스가 실제로 승인한 금액을 한 번 더 대조한다 (방어적)
    const approved = Number(tossBody.totalAmount ?? tossBody.balanceAmount ?? 0);
    if (approved !== expected) {
      // 🔧 2026-11-16 승인된(DONE) 다른 금액 — 종전엔 failed 로만 적고 카드 승인을 그대로 뒀다. 승인을 취소한다
      console.error('[toss-confirm] 승인 금액 불일치', orderId, approved, expected);
      const canceled = await cancelTossPayment(secretKey, tk, '승인 금액 불일치');
      await admin.from('payment_orders')
        .update({ status: canceled ? 'canceled' : 'paid', payment_key: tk,
                  fail_reason: 'amount_mismatch_toss' + (canceled ? '_refunded' : '_refund_failed'), metadata: { toss: tossBody } })
        .eq('order_id', orderId).in('status', ['pending', 'failed']);
      if (!canceled) await alertAdmins(admin, order, 'amount_mismatch_toss', approved).catch(() => {});
      return json({ ok: false, error: 'amount_mismatch_toss', refunded: canceled });
    }

    // ── 주문을 paid 로 확정 ──
    //   상태 조건을 걸어, 동시에 두 요청이 들어와도 한쪽만 성공하게 한다 (적립 이중 실행 방지).
    //   🔧 2026-11-16 pending 또는 failed — 이 결제는 토스가 승인(DONE)했다. 그 사이 다른 호출이 이 주문을 failed 로 적었으면
    //     (옛 판의 겹친 호출 · 엉터리 결제키) 그건 틀린 기록이다. 그대로 두면 돈은 빠졌는데 티켓·예치금·자동 취소가 없다.
    //   🔧 2026-11-16 (RC-S1-01) 티켓 부족분은 처리 중 표시(unknown:converting:<nonce>)를 단다 — 결과가 날 때까지 아무도 「완료」로 읽지 않게.
    //     metadata 는 덮지 않고 합친다(hold_purchase_id 등 주문 때 값을 지킨다 — 서버 홀드 지킴이 처리 중 주문의 홀드를 이 칸으로 찾는다)
    const isTk = order.purpose === 'ticket_topup';
    const nonce = (globalThis.crypto && typeof crypto.randomUUID === 'function') ? crypto.randomUUID().slice(0, 12) : String(Date.now());
    const mark = isTk ? MARK_PREFIX + 'converting:' + nonce : null;
    const claimAt = Date.now();
    const { data: claimed, error: claimErr } = await admin
      .from('payment_orders')
      .update({
        status: 'paid',
        payment_key: tk,
        method: tossBody.method || null,
        receipt_url: tossBody.receipt?.url || null,
        approved_at: tossBody.approvedAt || new Date().toISOString(),
        fail_reason: mark,
        // 🆕 2026-11-21 (S1R3-MONEY-01) claim_at — 잡은 시각. 멈춘 주문을 이어받을 때(TAKEOVER_MS) 이 시각부터 센다(updated_at 은 알림 표시에도 바뀐다)
        metadata: { ...((order.metadata && typeof order.metadata === 'object') ? order.metadata as Record<string, unknown> : {}), toss: tossBody, claim_nonce: nonce, claim_at: new Date(claimAt).toISOString() },
      })
      .eq('order_id', orderId)
      .in('status', ['pending', 'failed'])
      .select('order_id')
      .maybeSingle();

    let claimedOk = !!claimed && !claimErr;
    if (claimErr) {
      console.error('[toss-confirm] 주문 확정 실패', orderId, claimErr);
      // 🔧 2026-11-16 (RC-S1-01) 응답만 잃었을 수 있다 — 주문에 이 호출의 표시가 적혀 있으면 이 호출이 잡은 것이다(그대로 잇는다)
      // 🔧 2026-11-16 (적대 리뷰 2차 S1R2-MONEY-04) 다시 읽기를 한 번만 하면 그 한 번이 실패하는 순간 「잡았는데 손을 뗀다」 — 아무도 처리하지 않고
      //   카드만 승인된 채(예치금·좌석 그대로) 3분 뒤 「결과 모름」이 됐다. 몇 번 더 읽는다. 코드 없는 실패(5xx · 네트워크)는 잡기 자체가 늦게
      //   커밋될 수 있어 정해질 때까지(TX_SETTLE_MS) 본다 — 이 호출의 표시가 보이면 잇고, 남이 잡았거나 끝내 그대로면 종전대로 「다시」
      if (mark) {
        const readMe = async (): Promise<Record<string, any> | null> => {
          try {
            const { data, error } = await admin.from('payment_orders').select('status, fail_reason').eq('order_id', orderId).maybeSingle();
            return error ? null : ((data as Record<string, any>) || null);
          } catch (_e) { return null; }
        };
        const mine = (me: Record<string, any> | null) => !!me && me.status === 'paid' && String(me.fail_reason || '') === mark;
        const decided = (me: Record<string, any> | null) => mine(me) || (!!me && me.status !== 'pending' && me.status !== 'failed');
        let me: Record<string, any> | null = null;
        if (dbRolledBack(claimErr)) {
          for (let a = 0; a < 3 && !me; a++) { if (a) await sleepMs(600); me = await readMe(); }
        } else {
          me = await readUntilSettled(claimAt, readMe, decided);
        }
        if (mine(me)) {
          console.warn('[toss-confirm] 잡기 응답을 잃었지만 이 호출이 잡았다 — 잇는다', orderId);
          claimedOk = true;
        }
      }
      // 다시 부르면 같은 결제키·같은 멱등 키 → 토스가 저장한 DONE 응답 → 확정을 잇는다
      if (!claimedOk) return json({ ok: false, error: 'order_update_failed', paid: true, retry: true });
    }
    if (!claimedOk) {
      // 🔧 2026-11-16 주문을 다시 읽는다 — 종전엔 무조건 「이미 처리됨」이었다(카드 승인을 쥔 채로)
      const { data: cur } = await admin.from('payment_orders')
        .select(ORDER_COLS).eq('order_id', orderId).maybeSingle();
      // 못 읽었거나 아직 pending·failed(확정 문장이 왜인지 안 먹었다) — 카드를 취소하지 않는다. 다시 부르면 같은 결제로 확정을 잇는다
      if (!cur || cur.status === 'pending' || cur.status === 'failed') return json({ ok: false, error: 'order_update_failed', paid: true, retry: true });
      if (cur.status === 'paid') {
        // 다른 요청이 먼저 확정했다 — 그쪽이 예치금·좌석을 처리한다(자동 취소까지 실패한 주문이면 그 결과를 말한다)
        //   🔧 2026-11-16 (RC-S1-01) 그쪽이 아직 처리 중이면(표시) 끝날 때까지 기다린다 — 「완료」라고 먼저 말하지 않는다
        return await paidOrderReply(admin, order, cur as Record<string, any>, orderId, user.id, expected);
      }
      // 다른 요청이 승인 뒤 좌석·예치금 문제로 이미 카드를 취소했다(같은 결제 · 같은 취소 키)
      const cr = closedReport(cur, orderId);
      if (cr) return json(cr);
      // 주문이 닫혔는데 이 결제는 승인됐다 — 승인을 취소하고 알린다
      console.error('[toss-confirm] 승인됐는데 주문이 닫혀 있다 — 카드 승인 취소', orderId, cur.status, cur.fail_reason);
      const canceled = await cancelTossPayment(secretKey, tk, '주문이 닫혀 구매 불가');
      await admin.from('payment_orders')
        .update({ fail_reason: 'order_closed' + (canceled ? '_refunded' : '_refund_failed') })
        .eq('order_id', orderId).eq('status', String(cur.status));
      if (!canceled) await alertAdmins(admin, order, 'order_closed', approved).catch(() => {});
      return json({ ok: false, error: 'order_closed', refunded: canceled, orderId });
    }

    // ── 티켓 부족분 카드 결제 → 티켓 직접 구매 ──
    //   정책: 카드로 들어온 돈은 예치금을 거치지 않고 그 자리에서 티켓을 산다.
    //   총액 = 예치금 사용분(deposit_used) + 카드 결제분(shortage).
    //   좌석은 "결제하기" 시점에 이미 홀드로 잡혀 있으므로, 여기서는 그 홀드를
    //   실제 구매(status='active')로 전환하기만 하면 된다 — 좌석이 비지 않는다.
    if (order.purpose === 'ticket_topup') {
      return await settleTopup(admin, user.id, order as Record<string, any>, orderId, { secretKey, tk, approved, expected, orderCur, mark, takenBefore: null });
    }

    // deposit_charge (예치금 카드 충전) 는 현재 정책에서 쓰지 않는다.
    //   예치금 충전은 계좌이체 전용. 남겨두되 도달하면 안내만 한다.
    if (order.purpose === 'deposit_charge') {
      await admin.from('payment_orders')
        .update({ fail_reason: 'deposit_charge_disabled' }).eq('order_id', orderId);
      return json({ ok: false, error: 'deposit_charge_disabled', paid: true, orderId });
    }

    return json({ ok: true, orderId, amount: expected, purpose: order.purpose });

  } catch (e) {
    console.error('[toss-confirm] 예외', e);
    return json({ ok: false, error: 'exception' });   // 원문은 로그에만 (2026-09-14)
  }
}

// 🔒 2026-09-14 CORS — 우리 오리진만 허용한다.
//   Bearer 방식이라 브라우저가 자격을 자동으로 싣진 않지만, 회원 세션이 열린 다른 오리진
//   (프리뷰 배포·서드파티 페이지의 XSS)에서 fetch 로 부르는 것을 브라우저가 막게 한다.
//   서버-서버 호출(cron·내부 send-push·LINE·Auth 훅)은 Origin 헤더가 없어 영향 없다.
//   네이티브 앱은 server.url 이 taam-app.vercel.app 이라 그 오리진으로 온다.
const TAAM_ORIGINS = ['https://taam-app.vercel.app', 'https://playtaam.com', 'https://www.playtaam.com'];
function taamOrigin(req: Request): string {
  const o = req.headers.get('Origin') || '';
  if (TAAM_ORIGINS.includes(o) || /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(o)) return o;
  return TAAM_ORIGINS[0];
}
serve(async (req: Request) => {
  const res = await handle(req);
  try { res.headers.set('Access-Control-Allow-Origin', taamOrigin(req)); res.headers.append('Vary', 'Origin'); } catch (_e) { /* 헤더 잠긴 응답이면 그대로 */ }
  return res;
});


// ── 예치금 차감 (멤버십 먼저, 부족분 일반) ──
//   🔧 2026-09-14 원장 서버화 4단계: profiles 를 직접 고치고 원장을 따로 넣던 것을
//   RPC taam_apply_deposit_delta 한 번으로 바꿨다 — 잔액 이동과 원장이 한 트랜잭션이고
//   balance_after 는 서버가 센다. service_role 호출은 서버가 슈퍼어드민과 같게 본다
//   (sql/ledger_close_member_insert.sql). 읽은 뒤 잔액이 줄어 모자라면 서버가
//   LEDGER_INSUFFICIENT 로 거부하므로 한 번 다시 읽어 재시도하고, 그래도 안 되면 0 을
//   돌려 호출자가 deposit_short 로 처리한다(카드 승인 취소).
async function deductDeposit(
  admin: ReturnType<typeof createClient>,
  userId: string,
  want: number,
  meta: Record<string, unknown>,
): Promise<{ deducted: number; fromMem: number; fromGen: number; unknown?: boolean }> {
  const none = { deducted: 0, fromMem: 0, fromGen: 0 };
  for (let attempt = 0; attempt < 2; attempt++) {
    const { data: prof } = await admin.from('profiles')
      .select('membership_deposit_balance, general_deposit_balance')
      .eq('id', userId).maybeSingle();
    if (!prof) return none;

    const mem = Number(prof.membership_deposit_balance || 0);
    const gen = Number(prof.general_deposit_balance || 0);
    const deduct = Math.min(want, mem + gen);
    if (deduct <= 0) return none;

    const fromMem = Math.min(mem, deduct);
    const fromGen = deduct - fromMem;
    const label = String(meta.restaurant_name || '티켓');
    const entries: Record<string, unknown>[] = [];
    if (fromMem > 0) {
      entries.push({ deposit_type: 'membership', change_type: 'ticket_purchase', amount: -fromMem,
        description: label + ' 카드결제 · 멤버십 예치금 차감', metadata: { ...meta, portion: 'membership' } });
    }
    if (fromGen > 0) {
      entries.push({ deposit_type: 'general', change_type: 'ticket_purchase', amount: -fromGen,
        description: label + ' 카드결제 · 일반 예치금 차감', metadata: { ...meta, portion: 'general' } });
    }
    const sentAt = Date.now();
    const { data, error } = await admin.rpc('taam_apply_deposit_delta', {
      p_user_id: userId, p_mem_delta: -fromMem, p_gen_delta: -fromGen, p_entries: entries,
    });
    if (!error) {
      // 서버가 실제로 움직인 만큼만 「뺐다」고 한다 (prev_* 는 4단계 함수부터 온다)
      const d = (data || {}) as Record<string, number>;
      const realMem = (typeof d.prev_mem === 'number') ? Math.max(0, d.prev_mem - Number(d.mem || 0)) : fromMem;
      const realGen = (typeof d.prev_gen === 'number') ? Math.max(0, d.prev_gen - Number(d.gen || 0)) : fromGen;
      return { deducted: realMem + realGen, fromMem: realMem, fromGen: realGen };
    }
    const msg = String(error.message || '');
    if (/LEDGER_INSUFFICIENT/.test(msg)) {
      // 서버가 거부했다(롤백) — 분명히 안 빠졌다. 한 번 다시 읽어 재시도
      if (attempt === 0) { console.warn('[deposit] 결제 중 잔액 변동 — 다시 읽어 재시도', userId); continue; }
      return none;
    }
    // 🔧 2026-11-16 (S1-MONEY-02) 그 밖의 실패는 「안 빠졌다」가 아니다 — 차감이 커밋된 뒤 응답만 잃었을 수 있다(504 · 연결 끊김).
    //   종전엔 0 으로 보고 카드를 취소해 「전액 환불」이라 했는데 원장의 차감 줄은 남아 회원이 예치금을 잃었다.
    //   → 이 주문의 원장을 다시 센다(차감 줄은 metadata.order_id 를 갖는다). 못 세면 unknown — 호출자가 슈퍼어드민에게 알린다
    // 🔧 2026-11-16 (적대 리뷰 2차 S1R2-MONEY-01) 「바로 한 번」 세면 아직 커밋 전인 차감을 0 으로 읽었다(늦은 커밋 → 조용한 손실).
    //   DB 가 거절한 오류(SQLSTATE · 롤백)면 그대로 한 번 센다(분명히 안 됐다 — 0 이 맞다).
    //   코드 없는 실패(5xx · 네트워크)는 보낸 만큼 원장에 보일 때까지(TX_SETTLE_MS) 다시 세고, 끝내 모자라면 「0 원」이 아니라 unknown
    console.error('[deposit] 차감 RPC 실패 — 원장을 다시 센다', msg.slice(0, 200));
    const oid = String(meta.order_id || '');
    if (!oid) return { ...none, unknown: true };
    const sent = fromMem + fromGen;
    if (dbRolledBack(error)) {
      const taken0 = await ledgerTakenForOrder(admin, userId, oid);
      if (!taken0) return { ...none, unknown: true };
      return { deducted: taken0.fromMem + taken0.fromGen, fromMem: taken0.fromMem, fromGen: taken0.fromGen };
    }
    const taken = await readUntilSettled(sentAt, () => ledgerTakenForOrder(admin, userId, oid), (v) => !!v && v.fromMem + v.fromGen >= sent);
    if (!taken || taken.fromMem + taken.fromGen < sent) {
      console.error('[deposit] 차감 결과 모름(응답을 잃음 · 원장에 ' + (taken ? (taken.fromMem + taken.fromGen) : '?') + ' / ' + sent + ')', oid);
      return { ...none, unknown: true };
    }
    return { deducted: taken.fromMem + taken.fromGen, fromMem: taken.fromMem, fromGen: taken.fromGen };
  }
  return none;
}

// 좌석 상실·예치금 부족 시 차감한 예치금을 되돌린다 — **뺀 주머니로** (종전엔 전부 일반으로 갔다)
async function refundDeposit(
  admin: ReturnType<typeof createClient>,
  userId: string,
  parts: { fromMem: number; fromGen: number },
  orderId: string,
  purchaseId?: string,
  why = '좌석 만료 취소 · 예치금 환원',
): Promise<void> {
  const mem = Math.max(0, Math.round(parts.fromMem || 0));
  const gen = Math.max(0, Math.round(parts.fromGen || 0));
  if (mem + gen <= 0) return;
  const md: Record<string, unknown> = { order_id: orderId };
  if (purchaseId) md.purchase_id = purchaseId;
  const entries: Record<string, unknown>[] = [];
  if (mem > 0) entries.push({ deposit_type: 'membership', change_type: 'ticket_refund', amount: mem, description: why, metadata: md });
  if (gen > 0) entries.push({ deposit_type: 'general',    change_type: 'ticket_refund', amount: gen, description: why, metadata: md });
  const { error } = await admin.rpc('taam_apply_deposit_delta', {
    p_user_id: userId, p_mem_delta: mem, p_gen_delta: gen, p_entries: entries,
  });
  if (error) {
    // 돈이 걸린 실패 — 조용히 넘기지 않는다. 호출자는 catch 로 흐름을 잇고 이 줄이 증거가 된다.
    console.error('[deposit] 환원 RPC 실패 — 수동 확인 필요', userId, orderId, mem, gen, String(error.message).slice(0, 200));
    throw error;
  }
}

// 좌석 홀드 → 실제 구매. 홀드가 있으면 UPDATE, 없으면(만료) 새로 INSERT 하며
//   좌석 트리거가 재검증한다. 트리거가 거부하면 좌석이 없는 것이다.
async function convertHoldToActive(
  admin: ReturnType<typeof createClient>,
  userId: string,
  holdId: string,
  order: Record<string, unknown>,
  total: number,
  cardPaid: number,
  depositUsed: number,
): Promise<{ ok: true; purchaseId: string } | { ok: false; reason: string; ambiguous?: boolean }> {
  const meta = (order.metadata || {}) as Record<string, unknown>;
  const oid = String(order.order_id || '');
  // 🔧 2026-11-16 (S1-MONEY-03) 쓰기 문장이 오류를 돌려줬을 때 — 커밋됐는데 응답만 잃었을 수 있다(504 · 연결 끊김).
  //   이 주문번호로 전환된 행이 있으면 성공이다. 못 읽으면 결과 모름(ambiguous — 호출자는 환불·취소하지 않는다)
  // 🔧 2026-11-16 (적대 리뷰 2차 S1R2-MONEY-02) 「바로 한 번」 읽은 「없음」은 아직 커밋 전일 수 있다 — 홀드 UPDATE 가 늦게 커밋되는 사이 폴백 INSERT 가
  //   살아 있는 홀드에 DUPLICATE 로 막혀(가드는 그 UPDATE 를 기다리지 않는다) 좌석 상실로 다 돌려준 뒤 티켓이 살았다(공짜 좌석).
  //   DB 가 거절한 오류(SQLSTATE · 롤백)만 「정말 안 됐다」(null — 폴백 INSERT · 좌석 상실로 간다). 코드 없는 실패(5xx · 네트워크)는
  //   정해질 때까지(TX_SETTLE_MS) 다시 보고, 그래도 안 보이면 ambiguous(결과 모름 — 폴백 INSERT 도 · 환불·취소도 하지 않는다)
  //   settledAbsent = 응답을 잃은 쓰기가 정해질 때(TX_SETTLE_MS)까지 기다렸고, 읽기는 됐는데 전환된 행이 없다(그 문장은 롤백됐거나 실행되지 않았다)
  const recheck = async (why: string, err: unknown, sentAt: number): Promise<{ ok: true; purchaseId: string } | { ok: false; reason: string; ambiguous?: boolean; settledAbsent?: boolean } | null> => {
    if (!oid) return (dbRolledBack(err) && !dbNotExecuted(err)) ? null : { ok: false, reason: why + ' (결과 확인 불가)', ambiguous: true };
    // 🆕 2026-11-21 (S1R3-MONEY-02) 실행되지 않은 문장(PGRST000~003) — 기다릴 것 없이 한 번 확인하고, 없으면 「정해졌고 없다」(호출자가 같은 문장을 한 번 다시 보낸다)
    if (dbNotExecuted(err)) {
      const cv0 = await orderTicketConverted(admin, userId, oid);
      if (cv0.found === true) return { ok: true, purchaseId: cv0.purchaseId || holdId };
      if (cv0.found === null) return { ok: false, reason: why + ' (결과 확인 실패)', ambiguous: true };
      return { ok: false, reason: why + ' (실행되지 않음)', ambiguous: true, settledAbsent: true };
    }
    const coded = dbRolledBack(err);
    const cv = coded
      ? await orderTicketConverted(admin, userId, oid)
      : await readUntilSettled(sentAt, () => orderTicketConverted(admin, userId, oid), (v) => v.found === true);
    if (cv.found === true) { console.warn('[toss-confirm] 전환 응답은 잃었지만 커밋됐다', oid, why); return { ok: true, purchaseId: cv.purchaseId || holdId }; }
    if (cv.found === null) return { ok: false, reason: why + ' (결과 확인 실패)', ambiguous: true };
    if (!coded) { console.error('[toss-confirm] 전환 결과 모름(응답을 잃음 · 정해질 때까지 안 보임)', oid, why); return { ok: false, reason: why + ' (응답 잃음 · 결과 모름)', ambiguous: true, settledAbsent: true }; }
    return null;   // 정말 안 됐다(DB 가 거절 — 롤백)
  };
  const orderCur = String(order.currency || 'KRW').toUpperCase();
  const extra = {
    seatHold: false, cardPaid, depositUsed,
    buyerRole: 'user',
    agencyFee: Number(meta.agency_fee || 0),
    paidBy: 'card+deposit', order_id: order.order_id,
    // 외화 결제 흔적 — 환불(카드 원거래 취소)은 이 통화·이 금액 그대로 한다.
    //   cardPaid 는 원화 정산액(settle_krw)이고, 실제 카드 승인은 card_amount_fx 였다.
    ...(orderCur !== 'KRW' ? { card_currency: orderCur, card_amount_fx: Number(order.amount) || 0 } : {}),
  };

  if (holdId) {
    const upAt = Date.now();
    const holdToActive = () => admin.from('tickets')
      .update({ status: 'active', price: total, extra_data: extra })
      .eq('purchase_id', holdId).eq('user_id', userId).eq('status', 'hold')
      .select('purchase_id');
    const { data: up, error: upErr } = await holdToActive();
    if (!upErr && up && up.length) return { ok: true, purchaseId: holdId };
    if (upErr) {
      // 🔧 2026-11-16 (S1-MONEY-03) 응답을 잃었을 수 있다 — 바로 INSERT 하면 방금 active 가 된 내 행에 DUPLICATE_PURCHASE 로 막혀 좌석 상실(공짜 좌석)이 됐다
      const rc = await recheck('hold_update: ' + String(upErr.message || '').slice(0, 120), upErr, upAt);
      if (rc && !rc.ok && rc.settledAbsent) {
        // 🔧 2026-11-20 (적대 리뷰 2차 S1R2-MONEY-02 다듬기) 정해질 때까지 기다렸는데도 전환된 행이 없다 — 그 문장은 롤백됐거나 실행되지 않았다(502·503 · 연결 끊김).
        //   여기서 바로 「결과 모름」으로 끝내면 카드·예치금은 빠졌는데 티켓이 없는 주문을 사람이 손으로 풀어야 한다(2차 수정 전에는 좌석 상실로 자동 환불됐다).
        //   같은 조건부 UPDATE(status = 'hold' 일 때만)를 **한 번** 다시 보낸다 — 어느 순서로 겹쳐도 안전하다:
        //     · 앞 문장이 아직 시작 전이면 이 문장이 바꾸고 앞 문장은 0행 · 앞 문장이 도는 중이면 이 문장은 그 행의 잠금을 기다렸다가 0행(앞이 커밋) 또는 1행(앞이 롤백)
        //   다시 보낸 문장이 오류면(코드가 있든 없든 — 잠금 대기 시간 초과는 앞 문장이 아직 도는 중일 수 있다) 결과 모름. 0행이면 전환된 행을 다시 보고, 없으면 홀드가 풀린 것이다(아래 폴백 INSERT)
        let up2: unknown = null, up2Err: unknown = null;
        try { const r2 = await holdToActive(); up2 = r2.data; up2Err = r2.error; } catch (e) { up2Err = e; }
        if (!up2Err && Array.isArray(up2) && up2.length) {
          console.warn('[toss-confirm] 홀드 전환을 다시 보내 확정했다(앞 문장은 반영되지 않았다)', oid);
          return { ok: true, purchaseId: holdId };
        }
        if (up2Err) {
          console.error('[toss-confirm] 홀드 전환 재시도도 실패 — 결과 모름', oid, String((up2Err as Error)?.message || up2Err).slice(0, 120));
          return { ok: false, reason: 'hold_update(retry): ' + String((up2Err as Error)?.message || up2Err).slice(0, 120), ambiguous: true };
        }
        const cv2 = await orderTicketConverted(admin, userId, oid);
        if (cv2.found === true) { console.warn('[toss-confirm] 재시도는 0행 — 앞 문장이 커밋돼 있었다', oid); return { ok: true, purchaseId: cv2.purchaseId || holdId }; }
        if (cv2.found === null) return { ok: false, reason: 'hold_update(retry): 결과 확인 실패', ambiguous: true };
        // 홀드가 더는 hold 가 아니고 이 주문의 티켓도 없다 = 그 사이 홀드가 풀렸다 → 아래에서 새로 INSERT 시도
      } else if (rc) return rc;
    }
    // 홀드가 이미 만료/취소됨 → 아래에서 새로 INSERT 시도
  }

  // 홀드 없음(만료) → 좌석 트리거로 재검증하며 INSERT
  const pid = holdId || ('PAYC-' + String(meta.ticket_id || '') + '_' + Date.now());
  const insRow = {
    user_id: userId,
    restaurant_id: String(meta.restaurant_id || ''),
    restaurant_name: meta.restaurant_name || '',
    ticket_product_id: String(meta.ticket_id || ''),
    reservation_date: null,
    party_size: Number(meta.pax || 0),
    price: total,
    status: 'active',
    purchase_id: pid,
    extra_data: extra,
    created_at: new Date().toISOString(),
  };
  const insAt = Date.now();
  const { error: insErr } = await admin.from('tickets').insert(insRow);
  if (insErr) {
    // 🔧 2026-11-16 (S1-MONEY-03) INSERT 가 커밋된 뒤 응답만 잃었을 수도 있다
    const rc = await recheck('insert: ' + String(insErr.message || insErr).slice(0, 120), insErr, insAt);
    if (rc && !rc.ok && rc.settledAbsent) {
      // 🔧 2026-11-21 (적대 리뷰 3차 S1R3-MONEY-02) 정해질 때까지(TX_SETTLE_MS) 기다렸는데 이 주문의 행이 없다 — 그 INSERT 는 롤백됐거나 실행되지 않았다(502·503).
      //   종전(406fce3~)은 여기서 「결과 모름」(카드·예치금은 빠지고 티켓 없음 — 사람이 풀어야 한다)이었다. 라이브 main 은 좌석 상실로 자동 환불했다.
      //   **한 번** 다시 보낸다 — 중복 가드(trg_taam_guard_ticket_unique)가 service_role 에도 걸리고 회원 잠금으로 직렬화해, 같은 회원·같은 회차의 살아 있는 행이 있으면
      //   DUPLICATE_PURCHASE 로 막는다(두 줄이 생기지 않는다). 단 슈퍼어드민이 그 회원·회차에 「같은 회차 추가」 예외를 줬으면 두 줄이 가능하다 — 그때(또는 못 읽으면)는 종전대로 결과 모름
      const exc = await dupExceptionOpen(admin, userId, String(meta.ticket_id || ''));
      if (exc !== false) { console.warn('[toss-confirm] 폴백 INSERT 재시도 안 함 — 같은 회차 추가 예외', exc === null ? '(읽기 실패)' : '', oid); return rc; }
      let e2: unknown = null;
      try { const r2 = await admin.from('tickets').insert({ ...insRow, created_at: new Date().toISOString() }); e2 = r2.error; } catch (e) { e2 = e; }
      if (!e2) { console.warn('[toss-confirm] 폴백 INSERT 를 다시 보내 확정했다(앞 문장은 반영되지 않았다)', oid); return { ok: true, purchaseId: pid }; }
      const m2 = String((e2 as Error)?.message || e2).slice(0, 160);
      if (/DUPLICATE_PURCHASE/.test(m2)) {
        // 같은 회원·같은 회차의 살아 있는 행이 있다 — 이 주문의 행이면 확정(앞 문장이 결국 커밋), 아니면 좌석은 남의 것(좌석 상실 · 자동 환불)
        const cv3 = await orderTicketConverted(admin, userId, oid);
        if (cv3.found === true) return { ok: true, purchaseId: cv3.purchaseId || pid };
        if (cv3.found === null) return { ok: false, reason: 'insert(retry): ' + m2 + ' (결과 확인 실패)', ambiguous: true };
        return { ok: false, reason: 'insert(retry): ' + m2 };
      }
      // 🔧 2026-11-21 (출시 검토 S1SRV-R1-03) 다시 보낸 문장도 실행되지 않았다(PGRST000~003 — 풀 대기 시간 초과 등) — 거절(매진)이 아니다.
      //   종전엔 dbRolledBack 이 이것도 참이라 좌석이 남아 있는데 좌석 상실(카드 자동 취소 · 「좌석 매진」 안내)로 끝냈다.
      //   홀드 전환 재시도(위)와 같이 결과 모름으로 둔다 — 아무것도 되돌리지 않고 알림 · 10분 뒤 이어받기가 좌석 전환(또는 좌석 상실)을 마친다
      if (dbNotExecuted(e2)) {
        console.error('[toss-confirm] 폴백 INSERT 재시도도 실행되지 않음 — 결과 모름', oid, m2);
        return { ok: false, reason: 'insert(retry): ' + m2 + ' (실행되지 않음)', ambiguous: true };
      }
      if (dbRolledBack(e2)) return { ok: false, reason: 'insert(retry): ' + m2 };   // 분명히 거절(SQLSTATE — 매진 등) — 좌석 상실
      console.error('[toss-confirm] 폴백 INSERT 재시도도 결과 모름', oid, m2);
      return { ok: false, reason: 'insert(retry): ' + m2, ambiguous: true };
    }
    if (rc) return rc;
    return { ok: false, reason: String(insErr.message || insErr).slice(0, 200) };
  }
  return { ok: true, purchaseId: pid };
}
// 🆕 2026-11-21 (S1R3-MONEY-02) 이 회원·이 회차에 살아 있는 「같은 회차 추가」 구매 규정 예외가 있나 — true · false · null(못 읽음).
//   표가 없는 DB(구매 규정 예외 전)는 false. service_role 은 RLS 를 지나 읽는다
async function dupExceptionOpen(admin: ReturnType<typeof createClient>, userId: string, tid: string): Promise<boolean | null> {
  if (!tid) return false;
  try {
    const { data, error } = await admin.from('purchase_rule_exceptions').select('allow_dup, expires_at, revoked_at')
      .eq('user_id', userId).eq('ticket_product_id', tid).eq('allow_dup', true).limit(20);
    if (error) {
      const c = String((error as Record<string, unknown>).code || '');
      return (c === '42P01' || c === 'PGRST205') ? false : null;
    }
    const now = Date.now();
    return (Array.isArray(data) ? data : []).some((x: Record<string, unknown>) =>
      !x.revoked_at && (!x.expires_at || !(Date.parse(String(x.expires_at)) <= now)));
  } catch (_e) { return null; }
}

// 토스 결제 취소 (좌석 상실 시 환불)
async function cancelTossPayment(secretKey: string, paymentKey: string, reason: string): Promise<boolean> {
  try {
    const basic = btoa(`${secretKey}:`);
    const res = await fetch(`https://api.tosspayments.com/v1/payments/${paymentKey}/cancel`, {
      method: 'POST',
      headers: {
        'Authorization': `Basic ${basic}`,
        'Content-Type': 'application/json',
        'Idempotency-Key': `taam-cancel-${paymentKey}`,
      },
      body: JSON.stringify({ cancelReason: reason }),
    });
    if (res.ok) return true;
    // 🔧 2026-11-16 이미 취소된 결제(상점관리자 · 다른 호출)는 취소된 것이다
    const b = await res.json().catch(() => ({}));
    return String((b as Record<string, unknown>)?.code || '') === 'ALREADY_CANCELED_PAYMENT';
  } catch (e) {
    console.error('[toss-confirm] 결제 취소 실패', e);
    return false;
  }
}

// ── 🆕 2026-11-16 자동 취소 실패 → 슈퍼어드민(벨 + 푸시) ──
//   카드는 승인됐는데 티켓을 붙이지 못했고 자동 취소도 안 됐다 — 상점관리자에서 승인취소해야 한다.
//   알림 type 은 앱의 「좌석 전환 실패」와 같은 seat_hold_convert_failed(누르면 그 회원 원장 — payload.actor_id).
//   🔧 2026-11-16 (S1-MONEY-01 · 02 · 03) opts — canceled(카드 자동 취소 됐나) · dep(쓴 예치금: ok · failed 돌려주지 못함 · unknown 빠졌는지 모름) · depAmt
//     code 'convert_unknown' = 카드 승인·예치금 차감 뒤 좌석 전환 결과를 확인하지 못했다(아무것도 되돌리지 않았다)
async function alertAdmins(
  admin: ReturnType<typeof createClient>,
  order: Record<string, any>,
  code: string,
  amount: number,
  opts: { canceled?: boolean; dep?: 'ok' | 'failed' | 'unknown'; depAmt?: number; depPhase?: 'deduct' | 'refund'; unrecorded?: boolean } = {},
) {
  const meta = (order?.metadata || {}) as Record<string, unknown>;
  const rest = String(meta.restaurant_name || '티켓');
  const amt = (String(order?.currency || 'KRW').toUpperCase() === 'KRW' ? '₩' : String(order?.currency) + ' ') + Number(amount || order?.amount || 0).toLocaleString('en-US');
  const why = code === 'seat_lost' ? '좌석 매진' : code === 'deposit_short' ? '예치금 변동' : code === 'order_closed' ? '주문이 닫힘' : '승인 금액 불일치';
  const stale = code === 'processing_stale';   // 🆕 2026-11-16 (RC-S1-01) 잡은 뒤 처리가 3분 넘게 끝나지 않았다(함수가 도중에 멈춤)
  const cvUnknown = code === 'convert_unknown';
  const cardFailed = opts.canceled === false || (opts.canceled === undefined && !stale && !cvUnknown);
  const dep = opts.dep || 'ok';
  // 🆕 2026-11-16 (적대 리뷰 2차 S1R2-MONEY-03) dep 'unknown' 이 어느 단계의 모름인가 — deduct(차감 응답을 잃음) · refund(환원 응답을 잃음 — 이미 돌아갔을 수 있다)
  const refundUnknown = dep === 'unknown' && opts.depPhase === 'refund';
  const depTxt = '₩' + Math.max(0, Number(opts.depAmt || meta.deposit_used || 0)).toLocaleString('en-US');
  const head = rest + ' · 주문 ' + String(order?.order_id || '') + ' · ' + amt;
  let title: string, body: string, kind: string;
  if (code === 'closed_dep_left') {
    // 🆕 2026-11-21 (출시 검토 S1SRV-R1-01) 멈춘 주문을 이어받으려 했더니 토스에서 이 결제는 이미 전부 취소돼 있다(상점관리자 · 앞 호출의 자동 취소) —
    //   주문은 닫았다. 이 주문으로 빠진 예치금은 원장에 환원 줄이 없어 그대로 남아 있다 — 자동으로 돌려주지 않았다(운영자가 이미 「예치금 부여」로 돌려줬을 수 있다)
    kind = 'closed_dep_left';
    title = '⚠ 카드 결제 취소된 주문을 닫음 — 예치금 확인 필요';
    body = head + ' — 토스에서 이 결제는 이미 전부 취소돼 있어 주문을 닫았습니다(같은 회차를 다시 결제할 수 있습니다). 이 주문으로 빠진 예치금 ' + depTxt
      + ' 은 자동으로 돌려주지 않았습니다(원장에 이 주문의 「예치금 환원」 줄이 없습니다). 「예치금 부여」로 이미 돌려줬으면 다시 하지 마시고, 아니면 회원 원장을 확인해 돌려주세요.'
      + (opts.unrecorded ? ' ※ 주문 닫기 기록이 실패해 이 주문이 「처리 중」으로 남았을 수 있습니다 — 다음에 회원이 같은 회차를 결제하려 할 때 다시 닫습니다.' : '');
  } else if (stale || cvUnknown) {
    kind = stale ? 'processing_stale' : 'convert_unknown';
    title = '⚠ 티켓 카드 결제 확정 결과 모름 — 확인 필요';
    // 🔧 2026-11-16 (S1R2-MONEY-05) 무턱대고 「돌려주세요」라 하지 않는다 — 처리 중 표시는 이미 카드를 취소하고 예치금을 돌려준 뒤 기록만 못 한 주문에도 남을 수 있다
    body = head + (stale
      ? ' — 카드는 승인됐는데 예치금 차감·좌석 확정 처리의 결과가 기록되지 않았습니다(3분 넘게 결과 없음).'
      : ' — 카드는 승인됐고 예치금(' + depTxt + ')도 빠졌는데 좌석 확정 결과를 확인하지 못했습니다(아무것도 되돌리지 않았습니다).')
      // 🔧 2026-11-21 (적대 리뷰 3차 S1R3-MONEY-01) 「티켓이 있나」는 **이 주문번호로 확정된 티켓**만 센다 — 회원이 같은 회차를 뒤 주문으로 다시 사면
      //   그 회원에게 티켓이 생겨, 종전 문구(「티켓이 없고 …면 승인취소」)대로면 이 주문의 카드·예치금을 그대로 두게 됐다(두 번 청구)
      + ' 먼저 이 주문(' + String(order?.order_id || '') + ')으로 확정된 티켓이 있는지(티켓 extra_data.order_id 가 이 주문번호 — 같은 회차를 뒤 주문으로 다시 산 티켓은 이 주문의 티켓이 아닙니다) ·'
      + ' 회원 원장(이 주문의 예치금 차감·환원 줄) · 토스 상점관리자(이 결제의 취소 여부)를 확인하세요 —'
      + ' 이 주문의 티켓이 없고 카드가 아직 승인 상태면 승인취소, 이 주문으로 빠진 예치금이 아직 남아 있으면 「예치금 부여」로 돌려주세요(이미 처리된 것은 다시 하지 마세요).'
      + ' 손으로 처리하려면 토스 승인취소를 먼저 하세요 — 잡은 지 10분이 지나면 회원이 결제를 다시 확인하거나 같은 회차를 다시 결제하려 할 때 서버가 이 주문을 이어받아'
      + ' 승인된 결제는 좌석 확정(또는 좌석 상실 → 자동 취소·환원)으로 마치고, 이미 취소된 결제는 닫기만 합니다(남은 예치금은 자동으로 돌려주지 않습니다).';
  } else if (!cardFailed) {
    kind = refundUnknown ? 'deposit_refund_unknown' : dep === 'unknown' ? 'deposit_unknown' : dep === 'failed' ? 'deposit_refund_failed' : 'close_unrecorded';
    title = refundUnknown ? '⚠ 예치금 환원 결과 모름 — 원장 확인 필요'
      : dep === 'unknown' ? '⚠ 예치금 차감 결과 모름 — 원장 확인 필요'
      : dep === 'failed' ? '⚠ 예치금 환원 실패 — 원장에서 수동 부여 필요'
      : '⚠ 티켓 카드 결제 취소 — 주문 기록만 실패(다시 처리하지 마세요)';
    body = head + ' · ' + why + ' — 카드 승인은 자동 취소했습니다. '
      + (refundUnknown
        ? '차감한 예치금 ' + depTxt + ' 의 환원 요청 응답을 잃었습니다 — 실제로는 돌아갔을 수 있습니다. 「예치금 부여」 전에 회원 원장에서 이 주문의 「예치금 환원」(ticket_refund) 줄을 먼저 확인하고, 그 줄이 없을 때만 돌려주세요.'
        : dep === 'unknown'
        ? '예치금 차감 응답을 잃어 실제로 빠졌는지 모릅니다 — 회원 원장에서 이 주문의 차감 줄을 확인하고, 빠졌으면 「예치금 부여」로 돌려주세요.'
        : dep === 'failed'
        ? '차감한 예치금 ' + depTxt + ' 를 자동으로 돌려주지 못했습니다 — 회원 원장(예치금)에서 확인하고 「예치금 부여」로 돌려주세요.'
        : (Number(opts.depAmt || 0) > 0 ? '차감한 예치금 ' + depTxt + ' 도 자동으로 돌려줬습니다. ' : ''));
  } else {
    kind = 'cancel_failed';
    title = '⚠ 티켓 카드 결제 자동 취소 실패 — 상점관리자 확인 필요';
    body = head + ' · ' + why + ' — 카드는 승인됐는데 티켓이 붙지 않았고 자동 취소도 실패했습니다. 토스 상점관리자에서 승인취소해 주세요.'
      + (dep === 'failed' ? ' 차감한 예치금 ' + depTxt + ' 도 돌려주지 못했습니다 — 「예치금 부여」로 돌려주세요.'
        : refundUnknown ? ' 차감한 예치금 ' + depTxt + ' 의 환원 결과도 모릅니다 — 원장에서 이 주문의 「예치금 환원」 줄을 먼저 확인하고, 없을 때만 「예치금 부여」로 돌려주세요.'
        : dep === 'unknown' ? ' 예치금이 빠졌는지도 모릅니다 — 회원 원장에서 이 주문의 차감 줄을 확인해 주세요.'
        : (Number(opts.depAmt || 0) > 0 ? ' 차감한 예치금 ' + depTxt + ' 는 자동으로 돌려줬습니다.' : ''));
  }
  // 🆕 2026-11-16 (S1R2-MONEY-05) 주문을 닫는 기록을 못 했다 — 이 주문은 「처리 중」으로 남아 3분 뒤 「결과 모름」 알림이 또 올 수 있다. 실제 결과를 여기 적어 둔다
  if (opts.unrecorded && !stale && !cvUnknown && code !== 'closed_dep_left') {
    body += ' ※ 주문 기록을 고치지 못해 이 주문이 「처리 중」으로 남았습니다 — 실제 처리 결과: 카드 ' + (opts.canceled ? '승인 자동 취소 완료' : '승인 취소 실패')
      + ' · 예치금 ' + (dep === 'ok' ? (Number(opts.depAmt || 0) > 0 ? '자동 환원 완료' : '차감 없음') : dep === 'failed' ? '환원 실패' : refundUnknown ? '환원 결과 모름' : '차감 결과 모름')
      + '. 나중에 「확정 결과 모름」 알림이 와도 위 결과대로 이미 처리된 것은 다시 하지 마세요.';
  }
  try {
    const { data: sups } = await admin.from('profiles').select('id').in('role', ['superadmin', 'super_admin']);
    const rows = (sups || []).map((p: { id: string }) => ({
      user_id: p.id, type: 'seat_hold_convert_failed', title, body, url: '/',
      payload: { order_id: order?.order_id, actor_id: order?.user_id, via: 'toss-confirm', kind, code, dep, ...(opts.unrecorded ? { unrecorded: true } : {}) },
    }));
    if (rows.length) await admin.from('notifications').insert(rows);
  } catch (_e) { /* 벨은 부가 — 푸시는 계속 */ }
  const base = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!base || !key) return;
  for (const role of ['superadmin', 'super_admin']) {
    try {
      await fetch(base + '/functions/v1/send-push', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + key },
        body: JSON.stringify({ to: 'role:' + role, payload: { title, body, url: '/', category: 'seat_hold_convert_failed', tag: ((stale || cvUnknown) ? 'taam-cstale-' : 'taam-cfail-') + String(order?.order_id || '') } }),
      });
    } catch (_e) { /* 다음 */ }
  }
}

// ── 구매 알림 → 슈퍼어드민 ─────────────────────────────────
//   send-push 를 서버에서 서버로 부른다(service role). 실패해도 구매에는 영향 없다.
//   role 문자열이 환경마다 'superadmin'/'super_admin' 으로 갈려 양쪽에 보낸다
//   (클라이언트의 예치금 경로와 같은 규칙).
async function notifyAdmins(
  admin: ReturnType<typeof createClient>,
  buyerId: string,
  info: { rest: string; pax: number; amount: number; purchaseId: string },
) {
  const base = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!base || !key) return;
  let who = '회원';
  try {
    // 이름을 못 찾으면 「회원님이 구매했습니다」로 나가 누가 샀는지 알 수 없다.
    //   실제로 display_name 이 빈 회원이 여럿이라 그 알림이 계속 나갔다.
    //   ① 프로필 이름 → ② 이 구매에 적힌 이름 → ③ 번호 뒷자리 순으로 찾는다.
    const { data } = await admin.from('profiles')
      .select('display_name, phone').eq('id', buyerId).maybeSingle();
    if (data && data.display_name && String(data.display_name).trim()) {
      who = String(data.display_name).trim();
    } else {
      const { data: tk } = await admin.from('tickets')
        .select('buyer_name, buyer_phone').eq('purchase_id', info.purchaseId).maybeSingle();
      if (tk && tk.buyer_name && String(tk.buyer_name).trim()) {
        who = String(tk.buyer_name).trim();
      } else {
        const tail = String((data && data.phone) || (tk && tk.buyer_phone) || '')
          .replace(/[^0-9]/g, '').slice(-4);
        if (tail) who = '회원 ' + tail;
      }
    }
  } catch (_e) { /* 이름은 장식 — 못 읽어도 보낸다 */ }
  const body = who + '님 · ' + info.rest + (info.pax ? ' · ' + info.pax + '인' : '')
             + ' · \u20A9' + Number(info.amount || 0).toLocaleString() + ' (카드)';
  const title = '\uD83C\uDFAB ' + who + '님이 티켓을 구매했습니다';
  // 🆕 2026-09-14 벨(알림 내역)에도 남긴다.
  //   예치금 결제는 앱이 taam_notify_admins 로 이력 + 푸시를 남기는데, 카드 결제는 여기서
  //   푸시만 보내고 있었다 — 슈퍼어드민 벨을 열면 카드 구매만 빠져 있었다. 같은 모양(한 슈퍼어드민당
  //   한 줄, 구매자 제외)으로 넣는다. 그 RPC 는 auth.uid() 가 필요해 서버에서는 직접 INSERT 한다.
  try {
    const { data: sups } = await admin.from('profiles').select('id')
      .in('role', ['superadmin', 'super_admin']).neq('id', buyerId);
    const rows = (sups || []).map((p: { id: string }) => ({
      user_id: p.id, type: 'ticket_purchased', title, body, url: '/',
      payload: { purchase_id: info.purchaseId, pax: info.pax, amount: info.amount, buyer: who,
                 paid_by: 'card', actor_id: buyerId, via: 'toss-confirm' },
    }));
    if (rows.length) {
      const { error } = await admin.from('notifications').insert(rows);
      if (error) console.warn('[notifyAdmins] 벨 이력 INSERT 실패(푸시는 보낸다):', error.message);
    }
  } catch (_e) { /* 이력은 부가 — 푸시는 계속 */ }
  for (const role of ['superadmin', 'super_admin']) {
    try {
      await fetch(base + '/functions/v1/send-push', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + key },
        body: JSON.stringify({
          to: 'role:' + role,
          payload: {
            title,
            body,
            url: '/',
            category: 'ticket_purchased',
            tag: 'taam-tpurchase-' + info.purchaseId,
          },
        }),
      });
    } catch (_e) { /* 한쪽 실패해도 다른 쪽은 보낸다 */ }
  }
}

// ── 티켓 부족분 카드 결제의 정산(예치금 차감 → 좌석 전환 → 끝 표시 지움) ──
//   🔧 2026-11-21 (적대 리뷰 3차 S1R3-MONEY-01) 승인 직후(handle)와 멈춘 주문 이어받기(healStuckOrder)가 같은 길을 쓰게 함수로 뺐다.
//   takenBefore = 이 주문으로 이미 빠진 예치금(원장 · 이어받기) — 있으면 다시 빼지 않고 그 몫으로 확정·환원한다. null 이면 종전대로 deposit_used 를 뺀다.
type SettleCtx = { secretKey: string; tk: string; approved: number; expected: number; orderCur: string; mark: string | null; takenBefore: { fromMem: number; fromGen: number } | null };
async function settleTopup(
  admin: ReturnType<typeof createClient>, userId: string, order: Record<string, any>, orderId: string, c: SettleCtx,
): Promise<Response> {
  const user = { id: userId };
  const { secretKey, tk, approved, expected, orderCur, mark } = c;
  const meta = (order.metadata || {}) as Record<string, unknown>;
  const total = Number(meta.total || 0);
  const depositUsed = Math.max(0, Number(meta.deposit_used || 0));
  const holdId = String(meta.hold_purchase_id || '');
  // 원화 쪽 정산 금액 — 외화 주문은 승인액(expected)이 $·¥ 라서 그대로 쓰면
  // 원장이 통째로 어긋난다. 주문 생성 때 얼려둔 settle_krw 를 쓴다.
  const cardPaid = (orderCur === 'KRW') ? expected : (Number(order.settle_krw) || 0);

  // ① 예치금 사용분 차감 (있으면). 결제 진행 중 잔액이 줄었을 수 있으니
  //   실제 잔액을 다시 읽어 그만큼만 뺀다 (음수 방지 · 회원 불리 방지).
  let deductedDeposit = 0;
  let deductedParts = { fromMem: 0, fromGen: 0 };
  if (c.takenBefore) {
    // 🆕 2026-11-21 (S1R3-MONEY-01) 이어받기 — 앞 호출이 이미 뺀 예치금(원장)으로 확정한다(다시 빼지 않는다 · 좌석 상실이면 이 몫을 돌려준다)
    deductedParts = { fromMem: Math.max(0, Number(c.takenBefore.fromMem) || 0), fromGen: Math.max(0, Number(c.takenBefore.fromGen) || 0) };
    deductedDeposit = deductedParts.fromMem + deductedParts.fromGen;
  } else if (depositUsed > 0) {
    const ded = await deductDeposit(admin, user.id, depositUsed, {
      purchase_id: holdId, ticket_id: meta.ticket_id, restaurant_name: meta.restaurant_name,
      party_size: meta.pax, order_id: orderId,
    });
    deductedDeposit = ded.deducted;
    deductedParts = { fromMem: ded.fromMem, fromGen: ded.fromGen };
    if (ded.unknown || ded.deducted < depositUsed) {
      // 🔒 2026-09-13: 덜 냈으면 확정하지 않는다. 종전에는 부족분을 경고만 남기고
      //   정가(total)로 티켓을 붙여, 예치금이 결제 중에 줄어든 회원이 덜 내고 확정됐다.
      //   좌석 상실과 같은 처리 — 뺀 예치금 환원 · 카드 승인 취소 · 주문 canceled.
      // 🔧 2026-11-16 (S1-MONEY-02) 차감 응답을 잃었으면 원장으로 다시 센 값이 ded 다(deductDeposit) — 원장도 못 읽었으면 ded.unknown:
      //   빠졌는지 모른다. 카드는 취소하고 「예치금 차감 결과 모름」으로 슈퍼어드민에게 알린다(종전엔 0 으로 보고 「전액 환불」이라 했다)
      // 🔧 2026-11-16 (S1-MONEY-01) 예치금 환원이 실패하면 삼키지 않는다 — 사유에 _dep_failed · 슈퍼어드민 알림 · deposit_refunded:false
      console.warn('[toss-confirm] 예치금 부족(결제 중 변동) — 확정 취소', ded.deducted, '/', depositUsed, ded.unknown ? '(차감 결과 모름)' : '', orderId);
      let dep: 'ok' | 'failed' | 'unknown' = 'ok';
      if (ded.unknown) dep = 'unknown';
      else if (ded.deducted > 0) dep = await refundDepositChecked(admin, user.id, ded, orderId, holdId, '예치금 부족 취소 · 예치금 환원');
      const canceled = await cancelTossPayment(secretKey, tk, '예치금 부족으로 구매 불가');
      // 🔧 2026-11-16 (적대 리뷰 2차 S1R2-MONEY-05) 닫는 쓰기를 확인하며 다시 한다 — 못 쓰면 처리 중 표시가 남아 나중에 읽은 쪽이 「결과 모름」을 말하고
      //   슈퍼어드민에게 이미 돌려준 돈을 돌려주라고 했다. 끝내 못 쓰면 실제 결과를 담아 알린다(recorded:false)
      const recorded = await writeOrderClose(admin, orderId, { status: canceled ? 'canceled' : 'paid', fail_reason: closeReason('deposit_short', canceled, dep) });
      // 🆕 2026-11-16 자동 취소(카드) · 예치금 환원 중 하나라도 안 됐다 — 슈퍼어드민이 손으로 처리해야 한다
      if (!canceled || dep !== 'ok' || !recorded) await alertAdmins(admin, order, 'deposit_short', approved, { canceled, dep, depAmt: ded.deducted, depPhase: ded.unknown ? 'deduct' : 'refund', unrecorded: !recorded }).catch(() => {});
      return json({ ok: false, error: 'deposit_short', refunded: canceled && dep === 'ok', card_refunded: canceled, deposit_refunded: dep === 'ok', orderId,
                    deducted: ded.deducted, needed: depositUsed });
    }
  }

  // ② 좌석 홀드를 실제 구매로 전환
  let conv = await convertHoldToActive(admin, user.id, holdId, order, total, cardPaid, deductedDeposit);

  if (!conv.ok) {
    // 🔧 2026-11-16 (S1-MONEY-03) 환불·취소하기 전에 이 주문의 전환이 실제로 됐는지 본다 — 전환 문장이 커밋됐는데 응답만 잃었으면
    //   종전엔 좌석 상실로 보고 예치금을 돌려주고 카드도 취소해 회원이 공짜 좌석을 가졌다. 못 읽으면(null) 아무것도 돌려주지 않는다(아래 「결과 모름」)
    const cv = await orderTicketConverted(admin, user.id, orderId);
    if (cv.found === true) {
      console.warn('[toss-confirm] 전환 응답은 실패였지만 이 주문의 티켓이 있다 — 확정으로 잇는다', orderId, conv.reason);
      conv = { ok: true, purchaseId: cv.purchaseId || holdId };
    } else if (conv.ambiguous || cv.found === null) {
      // 결과를 모른다 — 카드·예치금을 그대로 두고(되돌리면 공짜 좌석이 될 수 있다) 처리 중 표시에 ':alerted' 를 붙이고 슈퍼어드민에게 바로 알린다.
      //   읽는 쪽(크롬 · 앱 · 다시 부름)은 「처리 결과 모름」(stale) — 티켓이 보이면 paidOrderReply ① 이 표시를 지우고 「이미」로 끝낸다
      console.error('[toss-confirm] 좌석 전환 결과를 확인하지 못했다 — 카드·예치금 그대로 · 슈퍼어드민 알림', orderId, conv.reason);
      if (mark) {
        await admin.from('payment_orders').update({ fail_reason: (mark + ':alerted').slice(0, 300) })
          .eq('order_id', orderId).eq('status', 'paid').eq('fail_reason', mark);
      }
      await alertAdmins(admin, order, 'convert_unknown', approved, { depAmt: deductedDeposit }).catch(() => {});
      return json({ ok: false, error: 'processing', paid: true, stale: true, orderId,
                    reason: '카드 결제는 승인됐는데 처리 결과를 확인하지 못했습니다 — 구매 내역을 확인해 주시고, 없으면 TAAM 에 문의해 주세요' });
    }
  }

  if (!conv.ok) {
    // 좌석이 사라졌다(홀드 만료 등). 돈을 그냥 삼킬 수 없으므로:
    //   차감한 예치금을 되돌리고 · 카드 결제를 취소하고 · 회원에게 알린다.
    // 🔧 2026-11-16 (S1-MONEY-01) 예치금 환원 실패를 삼키지 않는다 — 사유 seat_lost_dep_failed_* · 슈퍼어드민 알림 · deposit_refunded:false
    const dep = deductedDeposit > 0 ? await refundDepositChecked(admin, user.id, deductedParts, orderId, holdId) : 'ok';
    const canceled = await cancelTossPayment(secretKey, tk, '좌석 만료로 구매 불가');
    // 🔧 2026-11-16 (S1R2-MONEY-05) 닫는 쓰기를 확인하며 다시 한다 · 끝내 못 쓰면 실제 결과를 담아 알린다
    const recorded = await writeOrderClose(admin, orderId, { status: canceled ? 'canceled' : 'paid', fail_reason: closeReason('seat_lost', canceled, dep) });
    if (!canceled || dep !== 'ok' || !recorded) await alertAdmins(admin, order, 'seat_lost', approved, { canceled, dep, depAmt: deductedDeposit, depPhase: 'refund', unrecorded: !recorded }).catch(() => {});   // 🆕 2026-11-16 자동 취소·환원 실패 — 손으로 처리해야 한다
    console.error('[toss-confirm] 승인 후 좌석 상실', orderId, conv.reason, 'card_cancel=', canceled, 'deposit=', dep);
    return json({ ok: false, error: 'seat_lost', refunded: canceled && dep === 'ok', card_refunded: canceled, deposit_refunded: dep === 'ok', orderId });
  }

  // 🔧 2026-11-16 (RC-S1-01) 결과가 났다(티켓 확정) — 처리 중 표시를 지운다. 그 사이 「오래됨」으로 ':alerted' 가 붙었어도 지운다.
  //   못 지우면 한 번 더 · 그래도 남으면 읽는 쪽이 이 주문의 티켓을 보고 지운다(paidOrderReply ① · 앱도 티켓을 근거로 완료라 한다)
  if (mark) {
    for (let a = 0; a < 2; a++) {
      const { error: clrErr } = await admin.from('payment_orders').update({ fail_reason: null })
        .eq('order_id', orderId).eq('status', 'paid').in('fail_reason', [mark, mark + ':alerted']);
      if (!clrErr) break;
      console.warn('[toss-confirm] 처리 중 표시 지우기 실패', orderId, String(clrErr.message || '').slice(0, 120));
    }
  }

  // 🆕 구매 성공 → 슈퍼어드민 푸시.
  //   예치금 결제는 클라이언트(completePurchase)가 보내지만, 카드 결제는
  //   승인이 서버에서 끝나므로 여기서 보내야 한다 — 안 보내면 카드 구매만
  //   조용히 지나간다 (실제로 그랬다).
  notifyAdmins(admin, user.id, {
    rest: String(meta.restaurant_name || '티켓'),
    pax: Number(meta.pax || 0),
    amount: cardPaid,
    purchaseId: conv.purchaseId,
  }).catch((e) => console.warn('[toss-confirm] 관리자 푸시 실패(구매는 정상):', e));

  return json({
    ok: true, orderId, amount: expected, purpose: 'ticket_topup',
    total, depositUsed: deductedDeposit, cardPaid,
    purchaseId: conv.purchaseId,
    ticket: meta,
  });
}
