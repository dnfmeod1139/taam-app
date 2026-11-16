-- ============================================================================
-- 20261116_card_hold_keep.sql — 카드 결제가 진행 중인 좌석 홀드는 5분 정리에서 빼 둔다 (2026-11-16 · 카카오페이 크롬 왕복)
-- ============================================================================
-- 왜 (운영자 신고 2026-11-16 · 안드로이드)
--   예치금이 모자라 부족분을 카드로 내다 카카오페이를 고르면 결제가 크롬 → 카카오톡 → (크롬 또는 앱)으로 오간다.
--   이 왕복은 5분을 자주 넘긴다. 그런데 좌석 홀드(PAYH-)는 「결제하기」를 누른 순간(created_at)부터 5분이면
--   1분 크론 taam_expire_seat_holds 가 무조건 cancelled 로 바꾼다 — 회원이 아직 결제를 마치는 중인데도.
--   그러면 ① 승인(toss-confirm)이 홀드를 못 찾아 좌석을 새로 INSERT 하고 정원·재구매·중복 가드가 다시 걸려
--   막히면 카드 자동 취소(seat_lost — 회원 카드에 승인·취소 문자) · 같은 구매 id 의 행이 둘 남는다,
--   ② 매진이던 회차면 그 홀드가 풀리는 순간 soldout → active 가 되어 **전 회원에게 「취소표가 나왔습니다」 푸시**가 나간다
--   (그 자리는 곧 결제가 끝나 다시 찬다). 운영자는 「홀드가 시간이 지나면 풀려 버린다」로 봤다.
--
-- 어떻게 — 정리 규칙에 예외 하나만 더한다(나머지는 라이브 본문 그대로)
--   PAYH- 홀드가 5분이 지났어도 아래가 **모두** 맞으면 이번 정리에서 뺀다(다음 분에 다시 본다):
--     · 홀드가 만들어진 지 20분이 안 됐다(절대 상한 — 어떤 경우에도 created_at + 20분을 넘겨 지키지 않는다)
--     · 패키지 홀드가 아니다(extra_data 에 pkg 가 없다 — 패키지는 자기 주문·묶음 시각 규칙이 따로 있다 · 종전 그대로)
--     · **그 홀드의 주인이 만든** 티켓 부족분 카드 주문(payment_orders · purpose ticket_topup · metadata.hold_purchase_id = 이 홀드
--       또는 metadata.card_dep.hold = 이 홀드 — 카드 후속 판 CARD_FAIL_V2 의 toss-confirm 은 잡을 때 metadata 를 {toss, claim_nonce, card_dep} 로 덮는다)이
--       12분 안에 만들어졌고, 아직 결과가 안 났다:
--         status pending 이고 fail_reason 이 비었거나 unknown:*(카드 후속 판의 「승인 요청 나감」 표시)
--         또는 status paid 이고 fail_reason 이 unknown:*(승인됐고 toss-confirm 이 예치금·좌석을 처리하는 중 — 2026-11-16 처리 중 표시)
--   결과가 난 주문(paid 표시 없음 · failed · canceled · superseded …)은 지키지 않는다 — 종전대로 5분이면 푼다.
--   12분 = 토스 결제 인증 창(약 10분) + 여유 — **주문 시각**에서 센다. 앱의 결제 대기 시트도 결제창을 연 때(≈ 주문 시각)부터 12분이다.
--   20분 = 홀드 시각에서 센 절대 상한. 결제 팝업은 홀드를 잡고 5분(+ 정리 1분)까지 결제창을 열 수 있으니 「홀드 6분 + 주문 12분 + 1분」을 덮는다 —
--     종전 15분은 결제창을 홀드 3분 뒤에 열면 앱이 「결제를 마무리해 주세요」라고 하는 동안 서버가 먼저 풀었다(적대 리뷰 S1-SPLIT-05).
--     같은 홀드로 다시 결제(새 주문)해도 홀드 시각 + 20분은 넘지 않는다(S1-HK-03 — 앱은 그 남은 시간을 카운트다운으로 보인다).
--
-- 남용 점검
--   · payment_orders 는 회원이 쓸 수 없다(RLS 켬 · 정책은 본인 SELECT 하나 — 2026-11-16 라이브 확인). 주문은 Edge(toss-order · service_role)만 만든다.
--   · 지키는 것은 **주문의 주인 = 홀드의 주인**일 때만 — 라이브 toss-order(v27)는 holdPurchaseId 를 검증 없이 metadata 에 적으므로
--     남의 홀드 id 를 적은 주문으로 남의 홀드를 붙잡는 길은 이 조건이 막는다.
--   · 회원은 자기 홀드를 최대 20분(종전 5분) 붙들 수 있다 — toss-order 를 불러 주문을 만들면. 새 능력은 아니다:
--     홀드는 5분마다 다시 잡을 수 있었고(정원·중복 가드는 그대로), 회원이 자기 홀드 created_at 을 고쳐 오래 붙드는 길도 이미 있다
--     (CLAUDE.md 「티켓 연계」 남긴 것). 상한이 홀드 시각 기준이라 주문을 계속 만들어도 20분을 넘지 않는다.
--   · 결제창을 열었다 그냥 떠난 회원의 좌석은 최대 주문 12분(홀드 20분 상한) 묶인다(종전 5분) — 운영 판단: 결제 중 홀드가 풀리는 쪽이 더 나쁘다.
--     회원이 결제 대기 시트의 「결제 취소하고 좌석 반납」 · 상세 닫기 · 결제 팝업의 「좌석 반납」으로 끝내면 앱이 바로 반납한다(taam_release_seat_hold — 이 예외와 무관).
--     🔧 결제 실패로 돌아온 것(failUrl)은 바로 반납하지 **않는다** — 같은 좌석으로 곧 다시 결제할 수 있게 남긴다(앱의 5분 카운트다운 · 상세 닫기가 반납하고,
--     앱을 그냥 닫으면 위 12분 · 20분에서 서버가 푼다). 종전 이 줄의 「실패 복귀면 앱이 바로 반납한다」는 틀린 설명이었다(적대 리뷰 S1-HK-02).
--
-- 라이브 본문이 저장소 판(sql/seat_hold_5min.sql · md5 cc348e93f5ff07e7f97e2e07f8a711d6 — 2026-11-16 라이브 확인)일 때만 바꾼다.
--   이 파일의 앞 판(15분 · hold_purchase_id 만 — 표시 HOLD_KEEP_20261116 · 라이브에 올라간 적 없음)이 깔린 DB 면 그것도 이 판으로 바꾼다.
--   이미 이 판(HOLD_KEEP_20261116B)이면 ✅ 그대로 · 모르는 판이면 건드리지 않고 ❌.
--   실행 권한·search_path·security definer 는 그대로(create or replace 는 권한을 지킨다).
-- 배포 순서: 이 SQL → Edge(toss-confirm · toss-return) → 앱. SQL 만 먼저 가도 안전하다(옛 Edge 의 주문도 pending 동안 지켜질 뿐).
-- 되돌리기: sql/seat_hold_5min.sql 의 taam_expire_seat_holds() 를 다시 실행.
-- ============================================================================

do $mig$
declare v_src text; v_md5 text;
begin
  select p.prosrc into v_src from pg_proc p where p.oid = to_regprocedure('public.taam_expire_seat_holds()');
  if v_src is null then
    raise warning '[hold keep] taam_expire_seat_holds() 가 없습니다 — 건너뜀';
    return;
  end if;
  if v_src like '%HOLD_KEEP_20261116B%' then
    raise notice '[hold keep] 이미 지킴 판 — 그대로';
    return;
  end if;
  v_md5 := md5(v_src);
  if v_md5 <> 'cc348e93f5ff07e7f97e2e07f8a711d6' and v_src not like '%HOLD_KEEP_20261116 %' then
    raise warning '[hold keep] 라이브 본문이 저장소 판과 다릅니다(md5 %) — 건드리지 않음', v_md5;
    return;
  end if;

  execute $fn$
create or replace function public.taam_expire_seat_holds()
returns json
language plpgsql security definer set search_path = public
as $$
declare
  -- HOLD_KEEP_20261116B — 카드 결제가 진행 중인 홀드는 주문 12분 · 홀드 created_at + 20분까지 지킨다(20261116_card_hold_keep.sql)
  v_released int := 0;
begin
  with rel as (
    update public.tickets t
       set status = 'cancelled'
     where t.status = 'hold'
       and t.purchase_id like 'PAYH-%'
       and t.created_at < now() - interval '5 minutes'
       and not (
             t.created_at > now() - interval '20 minutes'
         and not (coalesce(t.extra_data, '{}'::jsonb) ? 'pkg')
         and exists (
               select 1
                 from public.payment_orders o
                where o.user_id = t.user_id
                  and o.purpose = 'ticket_topup'
                  and (o.metadata->>'hold_purchase_id' = t.purchase_id or o.metadata->'card_dep'->>'hold' = t.purchase_id)
                  and o.created_at > now() - interval '12 minutes'
                  and (   (o.status = 'pending' and (coalesce(o.fail_reason, '') = '' or o.fail_reason like 'unknown:%'))
                       or (o.status = 'paid'    and o.fail_reason like 'unknown:%'))
             )
       )
    returning 1
  )
  select count(*) into v_released from rel;

  return json_build_object('released', v_released, 'at', now());
end;
$$;
$fn$;
  execute $c$comment on function public.taam_expire_seat_holds() is '결제하기 후 5분 내 완료되지 않은 좌석 홀드(PAYH-)를 해제한다. 그 홀드의 티켓 카드 주문이 진행 중(12분 안 · 결과 전)이면 홀드 시각 + 20분까지 지킨다(20261116_card_hold_keep.sql). pg_cron 이 1분마다 호출'$c$;
  raise notice '[hold keep] 교체했습니다';
end $mig$;

-- ── 확인 (한 표) — ❌ 가 한 줄도 없어야 정상 ──
select '① 좌석 홀드 정리 = 카드 결제 중 지킴 판(HOLD_KEEP_20261116B · 주문 12분 · 홀드 20분 · card_dep)' as what,
       case when exists (select 1 from pg_proc where oid = to_regprocedure('public.taam_expire_seat_holds()') and prosrc like '%HOLD_KEEP_20261116B%')
            then '✅' else '❌ 바뀌지 않음 — 라이브 본문이 저장소 판과 다릅니다(알림 메시지 확인)' end as result
union all
select '② 1분 크론 taam_expire_seat_holds 켜짐',
       case when exists (select 1 from cron.job where jobname = 'taam_expire_seat_holds' and active and command like '%taam_expire_seat_holds%')
            then '✅' else '❌ 크론이 없거나 꺼져 있다(sql/seat_hold_5min.sql 2절)' end
union all
select '③ 의존 칸 (payment_orders.metadata · fail_reason · tickets.extra_data jsonb)',
       case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'payment_orders' and column_name = 'metadata' and data_type = 'jsonb')
             and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'payment_orders' and column_name = 'fail_reason')
             and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'tickets' and column_name = 'extra_data' and data_type = 'jsonb')
            then '✅' else '❌' end
union all
select '④ 정보 — 지금 지키는 홀드(5분 넘음 · 카드 결제 진행 중)',
       (select count(*)::text from public.tickets t
         where t.status = 'hold' and t.purchase_id like 'PAYH-%' and t.created_at < now() - interval '5 minutes'
           and t.created_at > now() - interval '20 minutes'
           and exists (select 1 from public.payment_orders o where o.user_id = t.user_id and o.purpose = 'ticket_topup'
                        and (o.metadata->>'hold_purchase_id' = t.purchase_id or o.metadata->'card_dep'->>'hold' = t.purchase_id)
                        and o.created_at > now() - interval '12 minutes'
                        and o.status in ('pending', 'paid')));
