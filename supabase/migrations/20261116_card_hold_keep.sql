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
--     · 홀드가 만들어진 지 30분이 안 됐다(절대 상한 — 어떤 경우에도 created_at + 30분을 넘겨 지키지 않는다 · C 판 전은 20분)
--     · 패키지 홀드가 아니다(extra_data 에 pkg 가 없다 — 패키지는 자기 주문·묶음 시각 규칙이 따로 있다 · 종전 그대로)
--     · **그 홀드의 주인이 만든** 티켓 부족분 카드 주문(payment_orders · purpose ticket_topup · metadata.hold_purchase_id = 이 홀드
--       또는 metadata.card_dep.hold = 이 홀드 — 카드 후속 판 CARD_FAIL_V2 의 toss-confirm 은 잡을 때 metadata 를 {toss, claim_nonce, card_dep} 로 덮는다)이
--       아직 결과가 안 났다:
--         status pending 이고 fail_reason 이 비었다 — 주문 시각 12분 안
--         status pending 또는 paid 이고 fail_reason 이 unknown:*(승인 요청 나감 'unknown:approving' · 승인됐고 처리 중 'unknown:converting:…') — 표시를 단 때(updated_at) 12분 안
--         status failed 이고 metadata.refused_at 이 있다(크롬에서 토스가 승인을 거절 — 같은 좌석으로 다시 결제) — 거절한 때(updated_at) 12분 안
--   결과가 난 주문(paid 표시 없음 · canceled · superseded …)은 지키지 않는다 — 종전대로 5분이면 푼다.
--   12분 = 토스 결제 인증 창(약 10분) + 여유 — **주문 시각**에서 센다. 앱의 결제 대기 시트도 결제창을 연 때(≈ 주문 시각)부터 12분이다.
--   20분(C 판부터 30분) = 홀드 시각에서 센 절대 상한. 결제 팝업은 홀드를 잡고 5분(+ 정리 1분)까지 결제창을 열 수 있으니 「홀드 6분 + 주문 12분 + 1분」을 덮는다 —
--     종전 15분은 결제창을 홀드 3분 뒤에 열면 앱이 「결제를 마무리해 주세요」라고 하는 동안 서버가 먼저 풀었다(적대 리뷰 S1-SPLIT-05).
--     같은 홀드로 다시 결제(새 주문)해도 홀드 시각 + 상한은 넘지 않는다(S1-HK-03 — 앱은 그 남은 시간을 카운트다운으로 보인다).
--
-- 🔧 2026-11-21 (적대 리뷰 3차) C 판 — 표시 HOLD_KEEP_20261121C
--   · S1R3-HK3-02 토스의 승인 기한(약 10분)은 **결제 인증 뒤부터**다 — 카카오페이 왕복에서 인증은 주문 몇 분 뒤에 일어나는데, 주문 시각 12분만 지키면
--     인증을 늦게 한 결제를 확인하는 중(크롬 「다시 확인」 · 애매한 응답 · 기록 실패 뒤 다시 부름)에 홀드가 풀렸다(매진 회차면 전 회원 취소표 푸시 ·
--     남이 사면 늦은 승인이 좌석 상실로 승인·취소 문자 두 번 — 원래 신고를 5분에서 12분으로 옮긴 것). → 처리 표시(unknown:*)가 있는 주문은
--     **표시를 단 때(updated_at)**부터 12분 지킨다 — toss-confirm 이 결제키를 처음 받은 순간 미결제 주문에 'unknown:approving' 을 달고(updated_at = 그 시각),
--     승인된 주문은 잡을 때 'unknown:converting:…' 을 단다. 표시가 없는 미결제는 종전대로 주문 시각 12분.
--   · S1R3-HK3-01 크롬에서 토스가 승인을 분명히 거절한 주문(failed · metadata.refused_at — toss-confirm 이 단다)도 거절 뒤(updated_at) 12분 지킨다 —
--     크롬·앱 화면이 「같은 좌석으로 다시 결제」를 약속하는데 서버는 5분 넘은 홀드를 다음 분에 풀었고(매진 회차면 취소표 푸시) 앱의 다시 결제도 그 좌석을 스스로 풀었다.
--     앱 안 결제창에서 거절된 것(failUrl — 주문은 pending 그대로)과 같아진다. 금액 불일치(amount_mismatch_client) 등 다른 failed 는 지키지 않는다(표시가 없다).
--   · 절대 상한을 홀드 시각 + 30분으로 — 「홀드 6분 + 인증까지 몇 분 + 승인 기한 12분」을 덮는다(먼저 잘리지 않게). 상한은 그대로 홀드 시각 기준이라
--     주문을 계속 만들어도 30분을 넘지 않는다.
--
-- 🔧 2026-11-21 (출시 검토) D 판 — 표시 HOLD_KEEP_20261121D · 지키는 규칙은 C 판 그대로
--   · S1SRV-R1-02 승인 요청 결과를 모르는 채 12분이 지난 티켓 카드 주문(pending · fail_reason unknown:approving — toss-confirm 이 승인 요청 직전에 단다)을
--     슈퍼어드민에게 **한 번** 알린다(벨 seat_hold_convert_failed · kind approving_unknown · 있으면 taam_admin_push 푸시). 토스는 승인(DONE)했는데 승인 응답이 애매하고
--     조회도 실패해 우리 기록이 pending 으로 남은 결제는 아무도 다시 보지 않았다(회원이 크롬의 「다시 확인」을 안 누르면 — 앱 1.03 은 결제키를 모른다).
--     회원이 같은 회차를 다시 결제하려 하면 toss-order 가 토스에 주문번호로 물어 이어받지만(같은 날 고침), 다시 결제하지 않으면 카드만 청구된 채 남는다.
--     중복은 슈퍼어드민 알림(그 주문번호 · kind approving_unknown)이 이미 있으면 보내지 않는 것으로 막는다(주문 줄은 건드리지 않는다 — updated_at 이 바뀌면 지킴 시계가 다시 돈다).
--     알림이 실패해도 좌석 정리는 그대로(블록 예외 — warning).
--
-- 🔧 2026-11-27 (출시 검토 2차) E 판 — 표시 HOLD_KEEP_20261127E · 지키는 규칙은 C 판 그대로
--   · R2-SRV-02 D 판의 「한 번만」은 슈퍼어드민 알림함 줄로 셌다 — 그 줄은 슈퍼어드민이 「모두 지우기」로 지울 수 있어(notif_delete) 지울 때마다
--     다음 1분 정리가 같은 주문을 다시 알렸다(벨 · 푸시 — 2일 동안). 회원이 같은 모양의 줄을 taam_notify_admins 로 꽂으면 알림이 막히기도 했다.
--     → 서버만 쓰는 표 taam_card_alert_log(주문 · 종류 · PK)에 먼저 적고(on conflict do nothing) **새로 적혔을 때만** 보낸다. 주문 줄은 여전히 건드리지 않는다.
--   · 알림 문구 — 상점관리자에서 승인취소하면 그 뒤 회원이 다시 확인해도 서버가 토스의 지금 상태를 보고 주문을 닫는다(좌석·예치금 그대로 · toss-confirm R2-SRV-01)
--
-- 남용 점검
--   · payment_orders 는 회원이 쓸 수 없다(RLS 켬 · 정책은 본인 SELECT 하나 — 2026-11-16 라이브 확인). 주문은 Edge(toss-order · service_role)만 만든다.
--   · 지키는 것은 **주문의 주인 = 홀드의 주인**일 때만 — 라이브 toss-order(v27)는 holdPurchaseId 를 검증 없이 metadata 에 적으므로
--     남의 홀드 id 를 적은 주문으로 남의 홀드를 붙잡는 길은 이 조건이 막는다.
--   · 회원은 자기 홀드를 최대 30분(종전 5분 · B 판 20분) 붙들 수 있다 — toss-order 를 불러 주문을 만들면. 새 능력은 아니다:
--     홀드는 5분마다 다시 잡을 수 있었고(정원·중복 가드는 그대로), 회원이 자기 홀드 created_at 을 고쳐 오래 붙드는 길도 이미 있다
--     (CLAUDE.md 「티켓 연계」 남긴 것). 상한이 홀드 시각 기준이라 주문을 계속 만들어도 30분을 넘지 않는다.
--   · 결제창을 열었다 그냥 떠난 회원의 좌석은 최대 주문 12분(인증한 결제는 그 때부터 12분 · 홀드 30분 상한) 묶인다(종전 5분) — 운영 판단: 결제 중 홀드가 풀리는 쪽이 더 나쁘다.
--     회원이 결제 대기 시트의 「결제 취소하고 좌석 반납」 · 상세 닫기 · 결제 팝업의 「좌석 반납」으로 끝내면 앱이 바로 반납한다(taam_release_seat_hold — 이 예외와 무관).
--     🔧 결제 실패로 돌아온 것(failUrl)은 바로 반납하지 **않는다** — 같은 좌석으로 곧 다시 결제할 수 있게 남긴다(앱의 5분 카운트다운 · 상세 닫기가 반납하고,
--     앱을 그냥 닫으면 위 12분 · 30분에서 서버가 푼다). 종전 이 줄의 「실패 복귀면 앱이 바로 반납한다」는 틀린 설명이었다(적대 리뷰 S1-HK-02).
--
-- 라이브 본문이 저장소 판(sql/seat_hold_5min.sql · md5 cc348e93f5ff07e7f97e2e07f8a711d6 — 2026-11-16 라이브 확인)일 때만 바꾼다.
--   이 파일의 앞 판들(HOLD_KEEP_20261116 · HOLD_KEEP_20261116B · HOLD_KEEP_20261121C · HOLD_KEEP_20261121D — 라이브에 올라간 적 없음)이 깔린 DB 면 그것도 이 판으로 바꾼다.
--   이미 이 판(HOLD_KEEP_20261127E)이면 ✅ 그대로 · 모르는 판이면 건드리지 않고 ❌.
--   실행 권한·search_path·security definer 는 그대로(create or replace 는 권한을 지킨다).
-- 배포 순서: 이 SQL → Edge(toss-confirm · toss-return) → 앱. SQL 만 먼저 가도 안전하다(옛 Edge 의 주문도 pending 동안 지켜질 뿐).
-- 되돌리기: sql/seat_hold_5min.sql 의 taam_expire_seat_holds() 를 다시 실행.
-- ============================================================================

-- 🆕 E 판 — 알림 중복 막기 표(서버만 쓴다 · RLS 켬 · 정책 없음 · 회원·anon 권한 없음)
create table if not exists public.taam_card_alert_log(
  order_id text not null,
  kind text not null,
  created_at timestamptz not null default now(),
  primary key (order_id, kind)
);
alter table public.taam_card_alert_log enable row level security;
revoke all on table public.taam_card_alert_log from public;
do $rv$ begin
  begin execute 'revoke all on table public.taam_card_alert_log from anon'; exception when undefined_object then null; end;
  begin execute 'revoke all on table public.taam_card_alert_log from authenticated'; exception when undefined_object then null; end;
end $rv$;

do $mig$
declare v_src text; v_md5 text;
begin
  select p.prosrc into v_src from pg_proc p where p.oid = to_regprocedure('public.taam_expire_seat_holds()');
  if v_src is null then
    raise warning '[hold keep] taam_expire_seat_holds() 가 없습니다 — 건너뜀';
    return;
  end if;
  if v_src like '%HOLD_KEEP_20261127E%' then
    raise notice '[hold keep] 이미 지킴 판(E) — 그대로';
    return;
  end if;
  v_md5 := md5(v_src);
  if v_md5 <> 'cc348e93f5ff07e7f97e2e07f8a711d6' and v_src not like '%HOLD_KEEP_20261116 %' and v_src not like '%HOLD_KEEP_20261116B%' and v_src not like '%HOLD_KEEP_20261121C%' and v_src not like '%HOLD_KEEP_20261121D%' then
    raise warning '[hold keep] 라이브 본문이 저장소 판과 다릅니다(md5 %) — 건드리지 않음', v_md5;
    return;
  end if;

  execute $fn$
create or replace function public.taam_expire_seat_holds()
returns json
language plpgsql security definer set search_path = public
as $$
declare
  -- HOLD_KEEP_20261127E — 카드 결제가 진행 중인 홀드는 결과가 날 때까지(미결제 주문 12분 · 처리 표시·승인 거절은 그 때부터 12분) · 홀드 created_at + 30분까지 지킨다(20261116_card_hold_keep.sql)
  --   + 승인 요청 결과를 모르는 채 12분이 지난 티켓 카드 주문을 슈퍼어드민에게 한 번 알린다(D 판 · E 판부터 한 번 = taam_card_alert_log)
  v_released int := 0;
  v_alerted int := 0;
  v_sup uuid[];
  v_title text;
  v_body text;
  r record;
begin
  with rel as (
    update public.tickets t
       set status = 'cancelled'
     where t.status = 'hold'
       and t.purchase_id like 'PAYH-%'
       and t.created_at < now() - interval '5 minutes'
       and not (
             t.created_at > now() - interval '30 minutes'
         and not (coalesce(t.extra_data, '{}'::jsonb) ? 'pkg')
         and exists (
               select 1
                 from public.payment_orders o
                where o.user_id = t.user_id
                  and o.purpose = 'ticket_topup'
                  and (o.metadata->>'hold_purchase_id' = t.purchase_id or o.metadata->'card_dep'->>'hold' = t.purchase_id)
                  and (   (o.status = 'pending' and coalesce(o.fail_reason, '') = '' and o.created_at > now() - interval '12 minutes')
                       or (o.status in ('pending', 'paid') and o.fail_reason like 'unknown:%'
                           and coalesce(o.updated_at, o.created_at) > now() - interval '12 minutes')
                       or (o.status = 'failed' and o.metadata ? 'refused_at'
                           and coalesce(o.updated_at, o.created_at) > now() - interval '12 minutes'))
             )
       )
    returning 1
  )
  select count(*) into v_released from rel;

  -- 🆕 D 판 (출시 검토 S1SRV-R1-02) 승인 요청 결과를 모르는 채 12분이 지난 티켓 카드 주문 — 슈퍼어드민에게 한 번(주문 줄은 건드리지 않는다)
  begin
    select coalesce(array_agg(p.id), '{}'::uuid[]) into v_sup from public.profiles p where p.role in ('superadmin', 'super_admin');
    if coalesce(array_length(v_sup, 1), 0) > 0 then
      for r in
        select o.order_id, o.user_id, o.amount, o.currency, o.metadata
          from public.payment_orders o
         where o.purpose = 'ticket_topup'
           and o.status = 'pending'
           and o.fail_reason like 'unknown:approving%'
           and coalesce(o.updated_at, o.created_at) < now() - interval '12 minutes'
           and o.created_at > now() - interval '2 days'
           and not exists (
                 select 1 from public.taam_card_alert_log l
                  where l.order_id = o.order_id and l.kind = 'approving_unknown')
         order by o.created_at
         limit 20
      loop
        -- E 판 — 서버만 쓰는 기록에 먼저 적는다. 새로 적혔을 때만 보낸다(알림함을 지워도 · 겹친 정리가 돌아도 한 번)
        insert into public.taam_card_alert_log(order_id, kind) values (r.order_id, 'approving_unknown')
          on conflict do nothing;
        if not found then
          continue;
        end if;
        v_title := '⚠ 카드 승인 결과 모름 — 토스 확인 필요';
        v_body := coalesce(nullif(r.metadata->>'restaurant_name', ''), '티켓') || ' · 주문 ' || r.order_id || ' · '
          || case when upper(coalesce(r.currency, 'KRW')) = 'KRW' then '₩' else upper(r.currency) || ' ' end
          || to_char(coalesce(r.amount, 0), 'FM999,999,999,990')
          || ' — 회원이 결제를 인증해 승인을 요청했는데 토스의 결과를 확인하지 못한 채 12분이 지났습니다(좌석 지킴도 끝났습니다).'
          || ' 토스 상점관리자에서 이 주문번호의 결제를 확인하세요 — 「완료」인데 이 주문의 티켓이 없으면(티켓 extra_data.order_id 가 이 주문번호) 승인취소하세요.'
          || ' 회원이 같은 회차를 다시 결제하려 하면 서버가 이 결제를 먼저 토스에 확인해 이어받습니다(완료면 좌석 확정 · 또는 좌석 상실 → 자동 취소).'
          || ' 승인취소한 뒤에는 회원이 다시 확인해도 좌석이 붙지 않습니다(서버가 토스의 지금 상태를 보고 주문을 닫습니다 · 예치금은 빠지지 않습니다).';
        insert into public.notifications(user_id, type, title, body, url, payload)
        select s.uid, 'seat_hold_convert_failed', v_title, v_body, '/',
               jsonb_build_object('order_id', r.order_id, 'actor_id', r.user_id, 'via', 'hold_keep_cron', 'kind', 'approving_unknown', 'code', 'approving_unknown')
          from unnest(v_sup) as s(uid);
        v_alerted := v_alerted + 1;
        if to_regprocedure('public.taam_admin_push(text,text,text,text,text)') is not null then
          begin
            perform public.taam_admin_push(v_title, v_body, '/', 'taam-capprv-' || r.order_id, 'admin');
          exception when others then null;   -- 푸시는 부가 — 벨은 이미 들어갔다
          end;
        end if;
      end loop;
    end if;
  exception when others then
    raise warning '[hold keep] 승인 결과 모름 알림 실패(좌석 정리는 그대로): %', sqlerrm;
  end;

  return json_build_object('released', v_released, 'alerted', v_alerted, 'at', now());
end;
$$;
$fn$;
  execute $c$comment on function public.taam_expire_seat_holds() is '결제하기 후 5분 내 완료되지 않은 좌석 홀드(PAYH-)를 해제한다. 그 홀드의 티켓 카드 주문이 진행 중(미결제 12분 · 처리 표시·승인 거절은 그 때부터 12분 · 결과 전)이면 홀드 시각 + 30분까지 지킨다. 승인 요청 결과를 모르는 채 12분이 지난 티켓 카드 주문은 슈퍼어드민에게 한 번 알린다(taam_card_alert_log · 20261116_card_hold_keep.sql E 판). pg_cron 이 1분마다 호출'$c$;
  raise notice '[hold keep] 교체했습니다';
end $mig$;

-- ── 확인 (한 표) — ❌ 가 한 줄도 없어야 정상 ──
select '① 좌석 홀드 정리 = 카드 결제 중 지킴 판(HOLD_KEEP_20261127E · 미결제 12분 · 표시·거절 12분 · 홀드 30분 · card_dep · 승인 결과 모름 알림 한 번)' as what,
       case when exists (select 1 from pg_proc where oid = to_regprocedure('public.taam_expire_seat_holds()') and prosrc like '%HOLD_KEEP_20261127E%')
            then '✅' else '❌ 바뀌지 않음 — 라이브 본문이 저장소 판과 다릅니다(알림 메시지 확인)' end as result
union all
select '② 1분 크론 taam_expire_seat_holds 켜짐',
       case when exists (select 1 from cron.job where jobname = 'taam_expire_seat_holds' and active and command like '%taam_expire_seat_holds%')
            then '✅' else '❌ 크론이 없거나 꺼져 있다(sql/seat_hold_5min.sql 2절)' end
union all
select '③ 의존 칸 (payment_orders.metadata · fail_reason · updated_at · tickets.extra_data jsonb)',
       case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'payment_orders' and column_name = 'metadata' and data_type = 'jsonb')
             and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'payment_orders' and column_name = 'fail_reason')
             and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'payment_orders' and column_name = 'updated_at')
             and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'tickets' and column_name = 'extra_data' and data_type = 'jsonb')
            then '✅' else '❌' end
union all
select '③-2 payment_orders.updated_at 을 고치는 트리거(trg_touch_payment_orders — 표시를 단 때를 센다)',
       case when exists (select 1 from pg_trigger where tgname = 'trg_touch_payment_orders' and tgrelid = to_regclass('public.payment_orders') and not tgisinternal and tgenabled <> 'D')
            then '✅' else '⚠ 없음 — 표시를 단 때 대신 마지막으로 바뀐 때를 센다(updated_at 이 비면 주문 시각)' end
union all
select '③-3 알림 중복 막기 표 taam_card_alert_log(RLS 켬 · 회원·anon 권한 없음)',
       case when to_regclass('public.taam_card_alert_log') is not null
             and (select relrowsecurity from pg_class where oid = to_regclass('public.taam_card_alert_log'))
             and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name = 'taam_card_alert_log' and grantee in ('anon', 'authenticated', 'PUBLIC'))
            then '✅' else '❌' end
union all
select '④ 정보 — 지금 지키는 홀드(5분 넘음 · 카드 결제 진행 중)',
       (select count(*)::text from public.tickets t
         where t.status = 'hold' and t.purchase_id like 'PAYH-%' and t.created_at < now() - interval '5 minutes'
           and t.created_at > now() - interval '30 minutes'
           and exists (select 1 from public.payment_orders o where o.user_id = t.user_id and o.purpose = 'ticket_topup'
                        and (o.metadata->>'hold_purchase_id' = t.purchase_id or o.metadata->'card_dep'->>'hold' = t.purchase_id)
                        and coalesce(o.updated_at, o.created_at) > now() - interval '12 minutes'
                        and o.status in ('pending', 'paid', 'failed')))
union all
select '⑤ 정보 — 승인 요청 결과를 모르는 채 12분이 지난 티켓 카드 주문(E 판이 슈퍼어드민에게 한 번 알린다 · 2일 안)',
       (select count(*)::text from public.payment_orders o
         where o.purpose = 'ticket_topup' and o.status = 'pending' and o.fail_reason like 'unknown:approving%'
           and coalesce(o.updated_at, o.created_at) < now() - interval '12 minutes' and o.created_at > now() - interval '2 days');
