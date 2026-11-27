-- ============================================================================
-- 20261120_ticket_hide.sql — 특정 회원에게 티켓 숨기기 (2026-11-20)
-- ============================================================================
-- 왜
--   「특정 회원에게 티켓이 안 보이게 하는 기능이 있나」 → 기능은 셋 있었지만(티켓별 차단·전용 명단 ticket_access_lists ·
--   이용 제한 member_bans · 공개 대상 조건 ticket_products.audience) 어느 것도 실제로 쓸 수 없었다:
--   명단은 편집 화면이 2026-06 부터 숨겨져 있고, 이용 제한은 회원 앱이 읽지 않으며, 셋 다 **구매를 서버가 막지 않았다**
--   (규칙 함수 taam_ticket_visible 을 부르는 곳은 취소표 수신자·인원수뿐). 운영 결정: 둘 다 만든다 —
--   ① 특정 티켓을 특정 회원에게 숨김(명단)  ② 특정 회원에게 모든 티켓 숨김(이용 제한). 회원 화면에서 사라지고 구매는 서버가 거절한다.
--
-- 무엇 (계약: 한 규칙 · 조용한 숨김 · 관리는 슈퍼어드민만)
--   C. 규칙 한 벌 _taam_ticket_rule_why(회차, 회원, p_with_tier) — NULL = 허용, 아니면 첫 사유 코드.
--        없는 회차 no_ticket → 관리자(슈퍼어드민·그 매장 승인 어드민)는 허용 → ban → block → allow_other
--        → (p_with_tier 일 때만) tier → audience_tier → audience_visit
--      · 숨김(hidden) = p_with_tier=false. 등급(min_tier)은 숨기지 않는다 — 앱이 🔒 로 보여 주고 trg_taam_guard_ticket_tier 가 막는다
--        (라이브 min_tier 단계는 등급 가드와 세 곳이 달라 그대로 숨김에 쓰면 M 전용 회차가 T 회원에게 사라지고 게스트석 구매가 막힌다).
--      · taam_ticket_visible(회차, 회원) 은 p_with_tier=true 포장으로 바꾼다(취소표 수신자·인원수의 뜻 그대로).
--        라이브 본문 md5 6988cb6bb0223851c3be75378812fdd2 일 때만 · 이미 포장이면 그대로 · 모르는 판이면 손대지 않고 ⚠.
--      · 라이브 본문에서 고친 것 셋: (a) 프로필 없는 uid·null uid 가 공개 대상 등급 조건을 통과하던 것(NULL 논리) → 통과 못 함
--        (b) 공개 대상 등급을 원래 등급으로 보던 것 → 실효 등급(taam_user_tier · 만료된 M = T)
--        (c) 방문 조건이 taam_visit_count 의 호출자 검사 때문에 「남의 uid 로」 물으면 예외를 내던 것 → 호출자 검사 없는 안쪽 식(_taam_visit_tier_raw).
--        (d) 🆕 운영 결정(2026-11-20): 슈퍼어드민이 「방문 후 반환」 처리한 예약도 방문 1회로 센다 — 종전엔 visit_status='attended' 이고
--            취소되지 않은 행만 셌는데, 방문 후 반환은 티켓을 cancelled 로 쓰므로 다녀온 손님이 「첫 방문」으로 남았다.
--            판정은 회원이 못 쓰는 보호 칸으로만: extra_data.deposit_return.type='returned' · 조기 반환(early) 아님 ·
--            _taam_seat_visited_return(라이브 · 2026-11-04 · 다녀온 기록 먼저 · 좌석 열기(seatOpened) = 아님 · 처리일(KST) ≥ 방문일) 이 참.
--            방문 전 반환 · 좌석 열기 · 조기 반환 = 0회. 초대 좌석(INV-)도 그 회원 소유 행이면 같다.
--            🆕 수정 5차: **노쇼로 기록된 예약(visit_status='no_show')은 반환을 처리해도 방문이 아니다** — 반환 판정 함수(라이브)는 노쇼를 보지 않아
--            노쇼 + 방문일 뒤 「반환」이 재방문으로 셌다(재방문 전용 회차가 열리고 첫 방문 전용 회차가 막혔다 · 파트너 화면에 방문 1 · 노쇼 1).
--            🆕 수정 6차: **방문 취소(visit_status='cancelled')도 같다** — 안 온 손님이 방문 1회로 셌다(파트너 화면 방문 1 · 취소 0).
--            셈은 _taam_visit_count_raw 한 곳 — 공개 대상 조건(_taam_visit_tier_raw)과 라이브 taam_visit_count(→ taam_visit_tier)가 같은 셈을 쓴다
--            (taam_visit_count 는 아는 판 md5 9536e965… 일 때만 교체 · 호출자 검사는 그대로 · 함수로 부르는 곳은 taam_visit_tier 뿐 — 라이브 확인).
--      · 연계(패키지): 살아 있는 패키지의 한 회차가 숨겨진 회원에게는 그 패키지의 다른 회차도 숨긴다(_taam_ticket_hide_why 'package') —
--        패키지는 통째로만 살 수 있고, 남은 회차를 보여 주면 패키지 카드에 숨긴 회차가 적힌다.
--   E. 구매 가드 trg_taam_guard_ticket_seeable (tickets BEFORE INSERT OR UPDATE OF status) — 새 회원 구매 행이 그 **행 주인**에게 숨긴 회차면 거절:
--      SQLSTATE P0001 · 메시지 TICKET_NOT_AVAILABLE(그 한 단어 — 이유를 안 알린다).
--      회원 구매 행 = purchase_id 가 PAY 로 시작(대소문자 무관 · 회원 세션의 PAYH- 홀드 · Edge 카드 확정 폴백의 PAYH-/PAYC-)
--        + 🆕 수정 1차: 서버(로그인 없음)가 넣는 행 중 extra_data.order_id 가 **그 회원의 티켓 카드 주문**(payment_orders purpose ticket_topup)인 행 —
--          purchase_id 가 무엇이든(카드 확정 폴백은 회원이 toss-order 에 보낸 홀드 id 를 그대로 purchase_id 로 쓴다 — INV-·KSK-·접두어 없음으로 비켜 가던 길).
--      🆕 수정 1차: 회원 구매 행(PAY)이 **홀드에서 확정으로** 바뀔 때(UPDATE)도 본다 — 홀드의 created_at 은 회원이 쓸 수 있어(미래 시각·1분마다 새로)
--        5분 정리가 그 홀드를 안 풀므로, 제한·차단 뒤에도 몇 시간·며칠 뒤 확정할 수 있었다. 예치금 확정은 한 트랜잭션이라 통째로 롤백,
--        카드(toss-confirm·billing-charge)는 UPDATE 실패 → INSERT 폴백도 거절 → 기존 seat_lost(예치금 환원·카드 취소).
--        🆕 수정 2차: 카드 돈이 움직이기 전 두 입구에서도 본다 — 묶음 등록(ticket_package_orders INSERT · taam_package_start)과
--        카드 주문(payment_orders INSERT purpose package_topup · taam_package_order_prepare). 제한 전에 잡아 둔 패키지 홀드도 여기서 막힌다.
--        🆕 수정 5차: 패키지 카드 확정(서버 · taam.pkg_confirm)도 본다 — 종전엔 건너뛰었다(「Edge 가 이 거절을 애매로 읽어 카드 돈이 묶인다」).
--        수정 4차부터 Edge(toss-package-pay)가 TICKET_NOT_AVAILABLE 을 분명한 거절('unavailable')로 읽어 주문을 닫고 카드를 전액 취소하므로
--        그 이유가 사라졌다. 그래서 카드 주문 뒤 결제창이 떠 있는 사이에 건 제한도 확정에서 막힌다(단일 티켓과 같다 — 좌석 없음 · 카드 자동 취소).
--        배포 순서(SQL → Edge 같은 실행)의 틈에 옛 Edge 가 이 거절을 받으면 「확인 대기」(알림)로 두고 정리 크론이 새 Edge 로 다시 확정 → 닫고 취소한다.
--      운영 행(INV-/INVH-/LINK-/MAN-/KSK-)·그 밖의 UPDATE(취소·출석·인원·시간)는 보지 않는다 — 어드민이 그 회원을 위해 하는 일은 명시적 예외다.
--      싼 앞 검사(색인 3번)로 「숨길 까닭」이 하나도 없으면 규칙 함수를 부르지 않는다. 앞 검사가 고장 나면 통과(구매 전체를 세우지 않는다),
--      까닭이 있는데 규칙 함수가 고장 나면 막는다(숨김을 건 회원·회차만 영향).
--   F. 회원 RPC taam_my_hidden_tickets() → {"v":1,"all":bool,"ids":[…]} — 로그인한 본인 것만. 사유·누가·언제는 주지 않는다.
--      승인 대기(pending) 회차는 싣지 않는다(수정 1차 — 그 회차를 못 읽는 회원·파트너에게 id 를 주면 미승인 업로드가 있다는 것이 샌다).
--   G. 관리 RPC(슈퍼어드민 · SQL Editor · service_role — _taam_fee_caller_ok): 이용 제한 설정·해제·목록 · 명단 설정·목록·건수 ·
--      공개 대상 통계 · 회원별 숨긴 티켓 · 회차별 숨김 대상 uid(오픈 알림 제외용) · 한 건 확인.
--      🆕 수정 3차: 승인 대기(pending) 회차의 명단을 ticket_access_lists 에 두지 않는다 — 명단 줄은 옛 함수
--        ticket_ids_with_allowlist() · user_can_see_ticket() · 회원 자기 전용 줄로 로그인 회원 누구에게나 회차 id 를 알려,
--        미승인 업로드가 있다는 것과 올린 시각이 샜다(수정 1차 R5 와 같은 샘). 확인 표 ⑲ 가 남은 줄을 센다.
--      🆕 수정 5차: 그 대신 **대기 명단(ticket_access_staged)** 에 적어 두고 게시 승인 순간(같은 트랜잭션) 명단으로 옮긴다.
--        수정 3차는 명단을 아예 거절해(TICKET_PENDING) 「승인 → 명단」 순서밖에 없었다 — 승인과 명단 사이에 그 회차가 모든 회원에게 열려
--        전용으로 둘 회차를 명단 밖 회원이 사고, 명단을 넣은 뒤에도 그 좌석이 남았다. 대기 명단은 어느 회원 세션·옛 함수도 못 읽는다.
--        승인(pending → 그 밖)이 옮기기에 실패하면 승인도 실패한다(명단 없이 공개되는 것을 막는 것이 목적). 회차를 지우면(거절) 대기 명단도 지운다.
--        통계에 managers(그 회차 관리자 수 — 늘 보인다) · 한 건 확인에 manager 를 더했다(첫 전용 회원 확인창의 수).
--   H. 재구매 해제 알림 대상(taam_repurchase_release_targets)에서 숨긴 회원을 뺀다(본문 md5 7bdbb0c17399441d7c6e1af121e400f5 일 때만 한 줄 덧댐).
--   H-2. 🆕 수정 1차 — 파트너 「예약 · 회원 조회」의 방문 수도 같은 셈(운영자 답 ④ 「같은 수를 보여 주는 곳이 있으면 거기에도 똑같이」):
--      taam_partner_member 의 stats.visits = _taam_visit_count_raw · cancels 는 방문으로 센 줄을 뺀다 ·
--      _taam_pt_row 에 visit_counted(방문으로 센 줄) · taam_partner_reservations 의 「방문」 거름 = 같은 판정, 「취소」 거름은 그 줄을 뺀다.
--      셋 다 아는 판(md5)일 때만 정확히 한 곳씩 바꾼다 — 모르는 판이면 손대지 않고 ⚠ (화면은 종전 셈).
--   I. 표 권한: ticket_access_lists · member_bans 는 **어느 로그인 세션도 직접 못 쓴다**(슈퍼어드민도 RPC 로만) ·
--      회원은 자기 **전용(allow) 줄의 네 칸만** 읽는다(옛 앱의 폴백용) · 차단 줄·사유·메모·누가·언제는 API 로 안 읽힌다 ·
--      변경은 전부 ticket_hide_log 에 누가·언제(트리거가 적는다 — 앱이 보낸 값은 안 믿는다).
--
-- 지키는 것
--   · 아무 제한도 없는 회원이 보는 것·사는 것은 하나도 안 바뀐다(가드는 까닭이 없으면 규칙 함수를 부르지도 않는다).
--   · 이미 가진 좌석(확정·취소·환불·출석)은 그대로 — 홀드 → 확정 말고는 UPDATE 를 보지 않는다.
--     제한 전에 잡은 홀드는 확정되지 않는다(확정 순간 다시 본다 · 수정 1차 — 종전 「5분 안에 확정된다」는 지켜지지 않는 약속이었다).
--     패키지는 묶음 등록 · 카드 주문에서 다시 보고(수정 2차) 카드 확정에서도 본다(수정 5차 — 거절되면 Edge 가 주문을 닫고 카드를 전액 취소).
--   · taam_visit_tier · taam_is_banned · taam_can_manage_ticket_as · can_manage_ticket_access ·
--     taam_ticket_audience_count · user_can_see_ticket · ticket_ids_with_allowlist 본문은 건드리지 않는다.
--     Edge 는 toss-package-pay 의 거절 코드 하나(TICKET_NOT_AVAILABLE → 'unavailable' · 수정 4차)만 — 이 SQL 과 같은 실행에서 SQL 다음에 배포된다.
--     taam_visit_count 는 셈(방문 후 반환 포함)을 _taam_visit_count_raw 로 옮기고, 호출자 검사의 NULL 구멍(비로그인이 auth.uid() null 로
--     검사를 비켜 남의 방문 횟수를 읽던 것 — 라이브부터)을 닫는다(아는 판일 때만). 권한도 거둔다 — 비로그인은 taam_visit_count ·
--     taam_visit_tier · user_can_see_ticket · can_manage_ticket_access 를 못 부른다(앱·Edge 가 부르지 않는다 · 정의자 함수 안에서만).
--   · 배포 순서: 이 SQL → 앱. 옛 앱 + 이 SQL: 숨긴 회차가 옛 화면에 보여도 홀드 INSERT 가 결제 전에 거절된다(돈이 안 움직인다) ·
--     옛 슈퍼어드민 화면의 직접 쓰기(이용 제한 prompt · 숨겨진 명단 모달)는 permission denied 로 드러나게 실패한다.
--
-- 되돌리기(급할 때 · SQL Editor)
--   구매 가드만 끄기:   drop trigger if exists trg_taam_guard_ticket_seeable on public.tickets;
--   옛 정책으로:        sql/ticket_access_lists.sql 의 "tal select/insert/delete" · sql/ticket_audience.sql 의 mb_read/mb_write 를 다시 만들고
--                       grant all on public.ticket_access_lists, public.member_bans to authenticated;
--   옛 규칙 본문으로:   sql/_test/fx_ticket_hide_live_2026-11-20/taam_ticket_visible.sql · taam_repurchase_release_targets.sql · taam_visit_count.sql (라이브 원문)
--                       파트너 조회 셋도 같은 폴더(taam_partner_member.sql · taam_partner_reservations.sql · _taam_pt_row.sql)
-- ============================================================================

-- ── 0. 잠금 — 구매 트랜잭션과 같은 순서(tickets → ticket_products)로 먼저 잡는다 ──────────────────
--   이 파일은 두 표에 트리거를 건다. 구매는 tickets 를 쓴 뒤 그 트리거가 ticket_products 를 쓴다 —
--   반대 순서로 잡으면 진행 중인 구매와 서로 기다린다(교착 → 구매가 실패할 수 있다).
--   오래 기다리게 되면(긴 트랜잭션) 뒤에 줄 선 구매를 세우지 않고 이 파일이 실패한다 — 다시 돌리면 된다.
--   🆕 수정 6차: auth.users 는 잠그지 않는다 — 새 표(ticket_access_staged)에 auth.users FK 를 두지 않는다(두면 파일이 끝날 때까지
--   로그인·OTP·가입이 기다린다). 이 파일 동안 멈추는 것은 tickets · ticket_products 쓰기(구매·업로드)뿐이다.
do $lock$
begin
  perform set_config('lock_timeout', '15s', true);
  lock table public.tickets in share row exclusive mode;
  lock table public.ticket_products in share row exclusive mode;
end $lock$;

-- ── A. 의존 객체 — 하나라도 없으면 아무것도 바꾸지 않는다 ───────────────────────────────────
do $dep$
declare v_miss text[] := '{}'; r text; c record;
begin
  foreach r in array array[
      'auth.uid()', 'public._taam_fee_caller_ok()', 'public._taam_uid_is_super()', 'public.taam_user_tier(uuid)',
      'public.taam_is_banned(uuid)', 'public.taam_can_manage_ticket_as(text,uuid)', 'public.taam_rest_admin_ok_for(uuid,text)',
      'public._taam_seat_visited_return(jsonb,text,text)'] loop
    if to_regprocedure(r) is null then v_miss := v_miss || ('함수 ' || r); end if;
  end loop;
  foreach r in array array[
      'public.ticket_products', 'public.tickets', 'public.profiles', 'public.admin_grants',
      'public.ticket_access_lists', 'public.member_bans', 'public.visit_tier_rules',
      'public.ticket_packages', 'public.ticket_package_rounds', 'public.ticket_package_orders', 'public.reservation_requests', 'public.payment_orders'] loop
    if to_regclass(r) is null then v_miss := v_miss || ('표 ' || r); end if;
  end loop;
  for c in
    select x.t, x.c from (values
      ('profiles','display_name'), ('profiles','phone'), ('profiles','email'), ('profiles','role'), ('profiles','membership_tier'),
      ('profiles','deleted_at'), ('profiles','is_test'),
      ('ticket_products','audience'), ('ticket_products','min_tier'), ('ticket_products','rest_id'), ('ticket_products','uploader_rest_id'),
      ('ticket_products','rest_name'), ('ticket_products','date'), ('ticket_products','time'), ('ticket_products','status'), ('ticket_products','updated_at'),
      ('tickets','purchase_id'), ('tickets','ticket_product_id'), ('tickets','visit_status'), ('tickets','restaurant_id'),
      ('tickets','extra_data'), ('tickets','reservation_date'),
      ('member_bans','until'), ('member_bans','banned_by'), ('ticket_access_lists','added_by'), ('ticket_access_lists','added_at'),
      ('ticket_packages','status'), ('ticket_package_rounds','package_id'), ('admin_grants','status'),
      ('reservation_requests','venue_id'), ('reservation_requests','visit_status'),
      ('payment_orders','order_id'), ('payment_orders','user_id'), ('payment_orders','purpose'), ('payment_orders','metadata'), ('payment_orders','status'),
      ('ticket_package_orders','id'), ('ticket_package_orders','user_id'), ('ticket_package_orders','package_id'),
      ('ticket_package_orders','purchase_ids'), ('ticket_package_orders','status')) as x(t, c)
     where not exists (select 1 from information_schema.columns k
                        where k.table_schema = 'public' and k.table_name = x.t and k.column_name = x.c)
  loop
    v_miss := v_miss || ('칸 ' || c.t || '.' || c.c);
  end loop;
  if cardinality(v_miss) > 0 then
    raise exception '[ticket_hide] 의존 객체가 없습니다 — 아무것도 바꾸지 않았습니다: %', array_to_string(v_miss, ' · ');
  end if;
end $dep$;

-- ── B. 칸 · 제약 · 감사 표 ─────────────────────────────────────────────────────────
alter table public.ticket_access_lists add column if not exists note text;

do $con$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.ticket_access_lists'::regclass and conname = 'tal_note_len') then
    alter table public.ticket_access_lists add constraint tal_note_len check (note is null or char_length(note) <= 200);
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.member_bans'::regclass and conname = 'mb_reason_len') then
    -- 옛 줄에 긴 사유가 있어도 설치가 멈추지 않게: 새 줄부터 검사하고, 옛 줄은 확인만 해 본다
    alter table public.member_bans add constraint mb_reason_len check (reason is null or char_length(reason) <= 200) not valid;
    begin
      alter table public.member_bans validate constraint mb_reason_len;
    exception when check_violation then
      raise warning '[ticket_hide] member_bans 의 옛 줄에 200자 넘는 사유가 있습니다 — 새 줄만 검사합니다';
    end;
  end if;
end $con$;

create table if not exists public.ticket_hide_log (
  id        bigint generated always as identity primary key,
  at        timestamptz not null default now(),
  actor     uuid,            -- 그때의 auth.uid() · null = 서버 / SQL Editor / FK 연쇄 삭제
  action    text not null check (action in ('ban_set','ban_update','ban_clear','list_add','list_update','list_remove','audience_set')),
  user_id   uuid,            -- 대상 회원 (audience_set 은 null) · FK 없음(회원이 지워져도 기록은 남는다)
  ticket_id text,            -- 대상 회차 (ban_* 은 null)
  detail    jsonb not null default '{}'::jsonb
);
create index if not exists idx_thl_user   on public.ticket_hide_log (user_id);
create index if not exists idx_thl_ticket on public.ticket_hide_log (ticket_id);
alter table public.ticket_hide_log enable row level security;

-- 🆕 수정 5차 — 승인 대기(pending) 회차의 명단은 여기 적어 두고 게시 승인 순간(같은 트랜잭션) ticket_access_lists 로 옮긴다(G-4 · 트리거 G-11).
--   회원 세션·옛 함수(ticket_ids_with_allowlist · user_can_see_ticket · tal_read_v2)는 이 표를 못 읽는다 — 정책 없음 · 권한 없음(I).
--   회원 한 명은 한 회차에 한 줄(차단 또는 전용). 규칙·구매 가드는 이 표를 보지 않는다(승인 대기 회차는 회원이 못 보고 못 산다 — round_open 가드).
create table if not exists public.ticket_access_staged (
  ticket_id   text not null,
  user_id     uuid not null,          -- 🆕 수정 6차: FK 없음 — auth.users 를 참조하면 이 표를 만드는 순간 auth.users 에 SHARE ROW EXCLUSIVE 잠금이 걸려
                                      --   이 파일이 끝날 때까지(한 트랜잭션) 로그인·OTP·가입이 기다렸다. 넣을 때(G-4)·옮길 때(G-11) 계정이 있는지 본다.
  access_type text not null check (access_type in ('allow', 'block')),
  note        text check (note is null or char_length(note) <= 200),
  added_by    uuid,                   -- FK 없음 — 옮길 때 그 계정이 없으면 비운다(명단 표의 added_by 는 auth.users FK)
  added_at    timestamptz not null default now(),
  primary key (ticket_id, user_id)
);
alter table public.ticket_access_staged enable row level security;
-- 수정 5차 판(FK 있음)으로 이미 만들어진 표면 그 FK 만 뺀다(있을 때만 — 없으면 auth.users 를 건드리지 않는다)
do $fk$
declare c record;
begin
  for c in select con.conname from pg_constraint con
            where con.conrelid = 'public.ticket_access_staged'::regclass and con.contype = 'f'
              and con.confrelid = 'auth.users'::regclass loop
    execute format('alter table public.ticket_access_staged drop constraint %I', c.conname);
  end loop;
end $fk$;
-- 이미 명단 표에 들어가 있던 승인 대기 회차의 줄(수정 3차 전 · 확인 표 ⑲)은 대기 명단으로 옮긴다 — 옛 함수로 그 회차 id 가 새지 않게.
--   한 회원에게 두 줄(차단+전용)이면 차단이 이긴다(G-4 와 같다). 여러 번 돌려도 같다(옮긴 줄은 명단 표에서 지운다).
do $stage$
declare v_n int := 0;
begin
  insert into public.ticket_access_staged (ticket_id, user_id, access_type, note, added_by, added_at)
  select distinct on (l.ticket_id, l.user_id) l.ticket_id, l.user_id, l.access_type, l.note, l.added_by, l.added_at
    from public.ticket_access_lists l join public.ticket_products tp on tp.id = l.ticket_id
   where lower(coalesce(tp.status, '')) = 'pending'
   order by l.ticket_id, l.user_id, case l.access_type when 'block' then 0 else 1 end
  on conflict (ticket_id, user_id) do nothing;
  delete from public.ticket_access_lists l using public.ticket_products tp
   where tp.id = l.ticket_id and lower(coalesce(tp.status, '')) = 'pending';
  get diagnostics v_n = row_count;
  if v_n > 0 then raise notice '[ticket_hide] 승인 대기 회차의 명단 줄 % 개를 대기 명단으로 옮겼다(게시 승인 때 적용)', v_n; end if;
end $stage$;

-- 「공개 대상 조건이 걸린 회차가 있나」를 표 훑기 없이 답한다(회원 RPC 의 빠른 길 · 구매 가드의 앞 검사)
create index if not exists idx_tp_audience_conditions on public.ticket_products (id) where (audience->>'mode') = 'conditions';

-- ── C. 규칙 ───────────────────────────────────────────────────────────────────

-- 방문 횟수 — 셈 한 곳(호출자 검사 없음 · 정의자 함수 안에서만). 2026-11-20 운영 결정으로 「방문 후 반환」도 1회.
--   ① 방문 완료(visit_status='attended')이고 취소되지 않은 티켓   — 종전 taam_visit_count 와 같은 식
--   ② 방문 후 반환된 티켓 — deposit_return.type='returned' · 조기 반환(early) 아님 · _taam_seat_visited_return 참
--      (그 함수: 다녀온 기록이 먼저 · 좌석 열기 = 아님 · 처리일(KST) ≥ 방문일 · 방문일을 모르면 참) — 판매 현황·초대장 동기화와 같은 기준
--      방문 후 반환은 티켓을 cancelled 로 쓰므로 ① 에 안 걸린다 · 한 행은 한 번만 센다(①·② 를 OR 로)
--      🆕 수정 5차: 노쇼로 기록된 행(visit_status='no_show')은 ② 에서 뺀다 — 반환 판정 함수는 노쇼를 보지 않아(처리일 ≥ 방문일이면 참)
--      노쇼 뒤 「반환」 처리가 방문 1회가 됐다. 화면 안내(「노쇼는 방문이 아닙니다」)와 같게 · 파트너 화면의 방문/노쇼가 한 줄을 둘 다 세던 것
--      🆕 수정 6차: 방문 취소(visit_status='cancelled' — 미리 안 온다고 한 손님)도 같다 — 방문일 뒤 「반환」을 처리해도 방문이 아니다
--   ③ 예약 요청(reservation_requests)의 방문 완료 — 종전 그대로
--   보는 칸은 전부 회원이 못 쓰는 칸이다(visit_status · deposit_return · super_admin_processed_at · reservation_date — 가드가 지킨다).
--   한 줄 판정(①·②)은 _taam_ticket_visited 하나 — 파트너 조회(H-2)의 방문 수·「방문」 거름도 같은 함수를 쓴다(수정 1차).
create or replace function public._taam_ticket_visited(p_status text, p_visit_status text, p_extra jsonb, p_resdate text)
returns boolean language plpgsql stable security definer set search_path = public as $$
begin
  return coalesce(
       (p_visit_status = 'attended' and coalesce(p_status, '') not in ('cancelled', 'canceled'))
    or (jsonb_typeof(p_extra) = 'object'
        and jsonb_typeof(p_extra -> 'deposit_return') = 'object'
        and coalesce(p_extra -> 'deposit_return' ->> 'type', '') = 'returned'
        and coalesce(p_extra -> 'deposit_return' ->> 'early', '') <> 'true'
        and coalesce(p_visit_status, '') not in ('no_show', 'cancelled')
        and coalesce(public._taam_seat_visited_return(p_extra, p_resdate, p_visit_status), false)),
    false);
exception when others then
  return false;
end $$;

create or replace function public._taam_visit_count_raw(p_user uuid, p_restaurant text)
returns int language plpgsql stable security definer set search_path = public as $$
declare v_n int;
begin
  if p_user is null or p_restaurant is null then return 0; end if;
  select
    (select count(*) from public.tickets t
      where t.user_id = p_user
        and t.restaurant_id = p_restaurant
        and public._taam_ticket_visited(t.status, t.visit_status, t.extra_data, t.reservation_date))
  + (select count(*) from public.reservation_requests r
      where r.user_id = p_user
        and r.venue_id = p_restaurant
        and r.visit_status = 'attended'
        and coalesce(r.status, '') not in ('cancelled', 'canceled'))
  into v_n;
  return coalesce(v_n, 0);
end $$;

-- 방문 등급(first · repeat · regular) — 셈(_taam_visit_count_raw) + taam_visit_tier 의 문턱, **호출자 검사 없이**.
--   taam_visit_tier 본문은 건드리지 않는다(셈은 taam_visit_count → _taam_visit_count_raw 로 같다). 원본이 바뀌면 확인 표 ⑨ 가 ⚠ 로 알린다.
create or replace function public._taam_visit_tier_raw(p_user uuid, p_restaurant text)
returns text language plpgsql stable security definer set search_path = public as $$
declare v_n int; v_rep int; v_reg int;
begin
  v_n := coalesce(public._taam_visit_count_raw(p_user, p_restaurant), 0);

  select repeat_min, regular_min into v_rep, v_reg
    from public.visit_tier_rules where restaurant_id = p_restaurant;
  if not found then
    select repeat_min, regular_min into v_rep, v_reg
      from public.visit_tier_rules where restaurant_id = '*';
  end if;
  v_rep := coalesce(v_rep, 1);
  v_reg := coalesce(v_reg, 3);

  if v_n >= v_reg then return 'regular';
  elsif v_n >= v_rep then return 'repeat';
  else return 'first';
  end if;
end $$;

-- 규칙 몸체. NULL = 허용 · 아니면 첫 사유 코드. 어떤 입력(null uid · 프로필 없는 uid · 깨진 audience)에도 예외를 내지 않는다.
create or replace function public._taam_ticket_rule_why(p_ticket_id text, p_user uuid, p_with_tier boolean)
returns text language plpgsql stable security definer set search_path = public as $$
declare
  v_tp public.ticket_products%rowtype;
  v_aud jsonb; v_tiers jsonb; v_visit jsonb; v_rest text;
  v_have int; v_need int; v_eff text;
begin
  -- ① 회차
  if p_ticket_id is null then return 'no_ticket'; end if;
  select * into v_tp from public.ticket_products where id = p_ticket_id;
  if not found then return 'no_ticket'; end if;

  -- ② 관리자(슈퍼어드민 · 그 회차 매장의 승인 어드민) — 제한·명단이 닿지 않는다. auth.uid() 가 아니라 p_user 로 따진다
  if coalesce(public.taam_can_manage_ticket_as(p_ticket_id, p_user), false) then return null; end if;

  -- ③ 이용 제한 (until 은 마지막 제한일 — 그날까지 제한 · 한국 날짜)
  if coalesce(public.taam_is_banned(p_user), false) then return 'ban'; end if;

  -- ④ 차단 명단
  if exists (select 1 from public.ticket_access_lists l
              where l.ticket_id = p_ticket_id and l.user_id = p_user and l.access_type = 'block') then
    return 'block';
  end if;

  -- ⑤ 전용 명단 — 명단이 있으면 그 답으로 끝난다(명단의 회원은 등급·조건 단계를 건너뛴다 · 종전 그대로)
  if exists (select 1 from public.ticket_access_lists l
              where l.ticket_id = p_ticket_id and l.access_type = 'allow') then
    if exists (select 1 from public.ticket_access_lists l
                where l.ticket_id = p_ticket_id and l.user_id = p_user and l.access_type = 'allow') then
      return null;
    end if;
    return 'allow_other';
  end if;

  -- ⑥ 등급 — p_with_tier 일 때만(취소표 수신자·인원수). 라이브 판 그대로: 원래 등급 M=2 · T=1 · 그 밖 0
  if coalesce(p_with_tier, false) and coalesce(v_tp.min_tier, '') <> '' then
    select case upper(coalesce(p.membership_tier, '')) when 'M' then 2 when 'T' then 1 else 0 end
      into v_have from public.profiles p where p.id = p_user;
    v_have := coalesce(v_have, 0);
    v_need := case upper(v_tp.min_tier) when 'M' then 2 when 'T' then 1 else 0 end;
    if v_have < v_need then return 'tier'; end if;
  end if;

  -- ⑦⑧ 공개 대상 조건
  v_aud := v_tp.audience;
  if v_aud is null or jsonb_typeof(v_aud) <> 'object' or coalesce(v_aud->>'mode', 'all') <> 'conditions' then
    return null;
  end if;

  v_tiers := v_aud->'tiers';
  if v_tiers is not null and jsonb_typeof(v_tiers) = 'array' and jsonb_array_length(v_tiers) > 0 then
    v_eff := coalesce(public.taam_user_tier(p_user), '');        -- 실효 등급: 만료된 M = T · 프로필 없음 = ''
    if not coalesce(v_tiers ? v_eff, false) then return 'audience_tier'; end if;
  end if;

  v_visit := v_aud->'visit';
  if v_visit is not null and jsonb_typeof(v_visit) = 'array' and jsonb_array_length(v_visit) > 0 then
    v_rest := coalesce(v_tp.rest_id, v_tp.uploader_rest_id)::text;
    if v_rest is null then return 'audience_visit'; end if;
    if not coalesce(v_visit ? public._taam_visit_tier_raw(p_user, v_rest), false) then return 'audience_visit'; end if;
  end if;

  return null;
end $$;

create or replace function public._taam_ticket_rule(p_ticket_id text, p_user uuid, p_with_tier boolean)
returns boolean language sql stable security definer set search_path = public as $$
  select public._taam_ticket_rule_why(p_ticket_id, p_user, p_with_tier) is null
$$;

-- 숨김 사유(등급 단계 없이) + 연계 패키지 확장. NULL = 안 숨김.
--   'package' = 이 회차는 걸리는 것이 없지만, 같은 살아 있는 패키지의 **다른 회차**(실제로 있는 회차)가 이 회원에게 숨겨져 있다.
create or replace function public._taam_ticket_hide_why(p_ticket_id text, p_user uuid)
returns text language plpgsql stable security definer set search_path = public as $$
declare v_why text;
begin
  v_why := public._taam_ticket_rule_why(p_ticket_id, p_user, false);
  if v_why is not null then return v_why; end if;
  if exists (
       select 1
         from public.ticket_package_rounds me
         join public.ticket_packages pk on pk.id = me.package_id and pk.status = 'active'
         join public.ticket_package_rounds sib on sib.package_id = me.package_id and sib.ticket_product_id <> me.ticket_product_id
         join public.ticket_products stp on stp.id = sib.ticket_product_id
        where me.ticket_product_id = p_ticket_id
          and public._taam_ticket_rule_why(sib.ticket_product_id, p_user, false) is not null) then
    return 'package';
  end if;
  return null;
end $$;

-- hidden(R, U) — 모든 화면·가드·알림이 쓰는 한 가지 뜻
create or replace function public._taam_ticket_hidden_for(p_ticket_id text, p_user uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public._taam_ticket_hide_why(p_ticket_id, p_user) is not null
$$;

-- ── D. taam_ticket_visible = 규칙(등급 단계 포함)의 포장 — 아는 판일 때만 ────────────────────────
do $vis$
declare v_oid oid := to_regprocedure('public.taam_ticket_visible(text,uuid)'); v_src text;
begin
  if v_oid is not null then
    select p.prosrc into v_src from pg_proc p where p.oid = v_oid;
    if v_src like '%_taam_ticket_rule(%' then
      raise notice '[ticket_hide] taam_ticket_visible — 이미 포장(그대로)';
      return;
    end if;
    if md5(v_src) <> '6988cb6bb0223851c3be75378812fdd2' then
      raise warning '[ticket_hide] taam_ticket_visible 본문이 아는 판이 아닙니다(md5 %) — 건드리지 않음(취소표·인원수는 그 본문 그대로)', md5(v_src);
      return;
    end if;
  end if;
  execute $fn$
create or replace function public.taam_ticket_visible(p_ticket_id text, p_user uuid)
returns boolean language sql stable security definer set search_path = public as $w$
  -- TICKET_HIDE_20261120: 규칙 한 벌(_taam_ticket_rule_why)의 포장 · 등급 단계 포함(취소표 수신자·인원수의 뜻 그대로)
  select public._taam_ticket_rule(p_ticket_id, p_user, true)
$w$;
$fn$;
  raise notice '[ticket_hide] taam_ticket_visible — 포장으로 교체';
end $vis$;

-- ── D-2. taam_visit_count = 셈 한 곳(_taam_visit_count_raw)을 부른다 — 아는 판(md5 9536e965…)일 때만 ──────────
--   2026-11-20 운영 결정(방문 후 반환 = 방문)을 라이브 방문 횟수에도 똑같이.
--   호출자 검사(수정 1차): 라이브 판은 `not (p_user = auth.uid() or …)` 가 비로그인(auth.uid() null)에서 NULL 이 되어 검사를 건너뛰었다 —
--   공개 키만으로 남의 방문 횟수·등급을 읽었다. 이제 로그인이 없으면 서버(SQL Editor · service_role — _taam_fee_caller_ok)만 통과.
--   함수로 부르는 곳은 taam_visit_tier 하나뿐(라이브 확인 · taam_kashikiri_import_teams · trg_reservation_visit_status 는
--   profiles.taam_visit_count **칸** 이름이 같을 뿐 이 함수를 부르지 않는다). 권한(proacl)은 create or replace 가 그대로 둔다.
do $vc$
declare v_oid oid := to_regprocedure('public.taam_visit_count(uuid,text)'); v_src text;
begin
  if v_oid is null then
    raise warning '[ticket_hide] taam_visit_count(uuid,text) 가 없습니다 — 건너뜀';
    return;
  end if;
  select p.prosrc into v_src from pg_proc p where p.oid = v_oid;
  if v_src like '%_taam_visit_count_raw(%' then
    raise notice '[ticket_hide] taam_visit_count — 이미 방문 후 반환 포함 판(그대로)';
    return;
  end if;
  if md5(v_src) <> '9536e9658140a918ee5d19e519718537' then
    raise warning '[ticket_hide] taam_visit_count 본문이 아는 판이 아닙니다(md5 %) — 건드리지 않음(공개 대상 조건은 방문 후 반환을 센다)', md5(v_src);
    return;
  end if;
  execute $fn$
create or replace function public.taam_visit_count(p_user uuid, p_restaurant text)
returns integer language plpgsql stable security definer set search_path = public as $w$
declare v_uid uuid;
begin
  -- 남의 방문 횟수를 아무나 못 본다. 로그인이 없으면 서버만(비로그인 · 공개 키) — NULL 이 검사를 비켜 가지 않게 coalesce.
  begin v_uid := auth.uid(); exception when others then v_uid := null; end;
  if v_uid is null then
    if not coalesce(public._taam_fee_caller_ok(), false) then
      raise exception '조회 권한이 없습니다' using errcode = '42501';
    end if;
  elsif not coalesce(p_user = v_uid or public.taam_can_mark_visit(p_restaurant), false) then
    raise exception '조회 권한이 없습니다' using errcode = '42501';
  end if;
  -- TICKET_HIDE_20261120: 셈은 한 곳 — 방문 완료(취소 아님) + 방문 후 반환 + 예약 요청 방문 완료
  return public._taam_visit_count_raw(p_user, p_restaurant);
end;
$w$;
$fn$;
  raise notice '[ticket_hide] taam_visit_count — 방문 후 반환 포함 판으로 교체';
end $vc$;

-- ── E. 구매 가드 ────────────────────────────────────────────────────────────────
create or replace function public.taam_guard_ticket_seeable()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_tid text; v_reason boolean := false; v_ok boolean := false; v_member boolean := false; v_uid uuid; v_oid text;
begin
  begin v_uid := auth.uid(); exception when others then v_uid := null; end;
  if TG_OP = 'UPDATE' then
    -- ①-U 회원 구매 행(PAY)이 홀드에서 살아 있는 상태로 바뀌는 확정만. 취소·출석·인원·시간 같은 그 밖의 갱신은 보지 않는다(이미 가진 좌석)
    if lower(coalesce(old.status, '')) <> 'hold' then return new; end if;
    if lower(coalesce(new.status, '')) in ('hold', 'cancelled', 'canceled', 'expired', 'failed') then return new; end if;
    if upper(left(coalesce(new.purchase_id, ''), 3)) <> 'PAY' then return new; end if;
    -- 🆕 수정 5차: 패키지 카드 확정(서버 · 묶음 확정 함수 안 · taam.pkg_confirm)도 여기서 본다 — 종전엔 건너뛰었다
    --   (Edge 가 이 거절을 「애매」로 읽어 카드 돈이 묶인다는 이유). 수정 4차부터 Edge(toss-package-pay)가 TICKET_NOT_AVAILABLE 을
    --   분명한 거절('unavailable')로 읽어 주문을 닫고 카드를 전액 취소하므로, 건너뛰기는 제한 뒤 승인된 카드 결제로 좌석을 주는 길만 남겼다.
    --   패키지 예치금 확정(회원 세션)·단일 티켓 확정과 같이 행 주인으로 판정한다(통째로 롤백). 카드 돈이 움직이기 전의 두 입구(E-2)는 그대로.
  else
    -- ① 새 회원 구매 행 — purchase_id 가 PAY 로 시작(대소문자 무관: PAYH- 홀드 · PAYC- 카드 확정 폴백)
    v_member := upper(left(coalesce(new.purchase_id, ''), 3)) = 'PAY';
    --   + 서버(로그인 없음)가 넣는 행 중 extra_data.order_id 가 **이 행 주인의 티켓 카드 주문**인 행 — purchase_id 가 무엇이든.
    --     카드 확정 폴백(toss-confirm · toss-billing-charge)은 회원이 toss-order 에 보낸 홀드 id 를 그대로 purchase_id 로 쓴다
    --     (INV-zz · KSK-1 · 접두어 없음으로 이 가드와 접두어로 가르는 다른 가드를 비켜 가던 길 · 수정 1차).
    --     주문 표를 못 읽으면 회원 구매로 보지 않는다(앞 검사와 같은 방향 — 구매 전체를 세우지 않는다).
    if not v_member and v_uid is null and new.user_id is not null and jsonb_typeof(new.extra_data) = 'object' then
      v_oid := nullif(btrim(coalesce(new.extra_data->>'order_id', '')), '');
      if v_oid is not null then
        begin
          v_member := exists (select 1 from public.payment_orders o
                               where o.order_id = v_oid and o.purpose = 'ticket_topup' and o.user_id = new.user_id);
        exception when others then
          raise warning '[ticket_hide] 구매 가드 주문 확인 실패 — 통과시킨다: % %', sqlstate, sqlerrm;
          v_member := false;
        end;
      end if;
    end if;
    -- 운영 행(INV-/INVH-/LINK-/MAN-/KSK-)·접두어 없는 옛 행(카드 주문에 묶이지 않은 것)은 보지 않는다
    if not v_member then return new; end if;
    -- ② 죽은 행
    if lower(coalesce(new.status, '')) in ('cancelled', 'canceled', 'expired') then return new; end if;
  end if;
  -- ③ 주인·회차가 없으면 이 가드 몫이 아니다
  v_tid := coalesce(new.ticket_product_id::text, '');
  if new.user_id is null or v_tid = '' then return new; end if;

  -- ④ 싼 앞 검사(색인 3번 · 규칙 함수를 안 부른다) — 이 회원·이 회차에 숨길 까닭이 하나라도 있나.
  --    고장 나면 통과시킨다: 앞 검사 하나 때문에 모든 구매가 서면 안 된다.
  begin
    v_reason := exists (select 1 from public.member_bans b where b.user_id = new.user_id)          -- 줄이 있으면(기한은 규칙이 본다)
             or exists (select 1 from public.ticket_access_lists l
                         where l.ticket_id = v_tid and (l.access_type = 'allow' or l.user_id = new.user_id))
             or exists (select 1 from public.ticket_products tp
                         where tp.id = v_tid and tp.audience->>'mode' = 'conditions');
  exception when others then
    raise warning '[ticket_hide] 구매 가드 앞 검사 실패 — 통과시킨다: % %', sqlstate, sqlerrm;
    return new;
  end;
  if not coalesce(v_reason, false) then return new; end if;

  -- ⑤ 없는 회차는 이 가드가 답하지 않는다(회원 세션은 앞의 rest_pin 이 TICKET_NOT_FOUND · 서버 폴백은 종전 동작)
  if not exists (select 1 from public.ticket_products tp where tp.id = v_tid) then return new; end if;

  -- ⑥ 규칙 — 행 주인(new.user_id)으로 판정. 까닭이 있는데 규칙이 고장 나면 **막는다**(숨김을 건 회원·회차만 영향)
  begin
    v_ok := coalesce(public._taam_ticket_rule(v_tid, new.user_id, false), false);
  exception when others then
    raise warning '[ticket_hide] 구매 가드 규칙 판정 실패 — 막는다: % %', sqlstate, sqlerrm;
    v_ok := false;
  end;

  -- ⑦ 이유를 알리지 않는다 — 메시지는 이 한 단어뿐
  if not v_ok then
    raise exception 'TICKET_NOT_AVAILABLE' using errcode = 'P0001';
  end if;
  return new;
end $$;

-- 이름 순서: …_insert(소유권) · …_package · …_rest_pin(회차 있음) · …_round_open  <  …_seeable  <  …_tier · …_unique · trg_taam_repurchase_guard
--   UPDATE OF status — 홀드 → 확정(수정 1차). 함수가 첫 줄에서 그 밖의 갱신을 돌려보낸다.
drop trigger if exists trg_taam_guard_ticket_seeable on public.tickets;
create trigger trg_taam_guard_ticket_seeable
  before insert or update of status on public.tickets
  for each row execute function public.taam_guard_ticket_seeable();

-- ── E-2. 패키지 — 묶음 등록 · 카드 주문 때 다시 본다 (수정 2차) ─────────────────────────────────
--   제한 **전에** 잡아 둔 패키지 홀드는 created_at 을 회원이 쓸 수 있어 5분 정리에 안 풀리고,
--   묶음 등록(taam_package_start · 회원 세션)·카드 주문(taam_package_order_prepare · Edge)은 숨김을 안 봐서 제한 뒤에도 카드로 살 수 있었다(수정 2차 S1).
--   → 카드 돈이 움직이기 **전**의 두 입구에서 본다: 묶음 줄(ticket_package_orders INSERT) · 카드 주문 줄(payment_orders INSERT · purpose package_topup).
--     라이브 함수 본문은 건드리지 않는다(트리거로 덧댄다). 예치금만으로 끝나는 묶음은 회원 세션의 확정이라 위 가드가 본다.
--   🆕 수정 5차: 카드 주문을 만든 뒤 결제창이 떠 있는 사이에 건 제한은 위 가드가 카드 확정(taam_package_confirm_card)에서 막는다 —
--     Edge 가 그 거절을 분명한 거절로 읽어 주문을 닫고 카드를 전액 취소한다(수정 4차 'unavailable'). 종전엔 그 확정을 건너뛰어 좌석이 붙었다.
--   판정은 위 가드와 같다 — 행 주인 · 묶음의 홀드 회차 + 패키지 회차 · 싼 앞 검사(고장 나면 통과) → 규칙(고장 나면 막는다).
create or replace function public._taam_th_rounds_blocked(p_rounds text[], p_user uuid)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare v_reason boolean := false; v_r text; v_ok boolean;
begin
  if p_user is null or coalesce(cardinality(p_rounds), 0) = 0 then return false; end if;
  begin
    v_reason := exists (select 1 from public.member_bans b where b.user_id = p_user)
             or exists (select 1 from public.ticket_access_lists l
                         where l.ticket_id = any(p_rounds) and (l.access_type = 'allow' or l.user_id = p_user))
             or exists (select 1 from public.ticket_products tp
                         where tp.id = any(p_rounds) and tp.audience->>'mode' = 'conditions');
  exception when others then
    raise warning '[ticket_hide] 패키지 가드 앞 검사 실패 — 통과시킨다: % %', sqlstate, sqlerrm;
    return false;
  end;
  if not coalesce(v_reason, false) then return false; end if;
  foreach v_r in array p_rounds loop
    if coalesce(v_r, '') = '' or not exists (select 1 from public.ticket_products tp where tp.id = v_r) then continue; end if;
    begin
      v_ok := coalesce(public._taam_ticket_rule(v_r, p_user, false), false);
    exception when others then
      raise warning '[ticket_hide] 패키지 가드 규칙 판정 실패 — 막는다: % %', sqlstate, sqlerrm;
      v_ok := false;
    end;
    if not v_ok then return true; end if;
  end loop;
  return false;
end $$;

-- 묶음의 회차 = 홀드들의 회차 ∪ 그 패키지의 회차(어느 쪽이 비어도 다른 쪽으로 판정)
create or replace function public._taam_th_group_rounds(p_pids text[], p_package text)
returns text[] language plpgsql stable security definer set search_path = public as $$
declare v text[];
begin
  select array_agg(distinct x) into v from (
      select t.ticket_product_id::text as x from public.tickets t where t.purchase_id = any(coalesce(p_pids, '{}'::text[]))
      union
      select r.ticket_product_id::text from public.ticket_package_rounds r where p_package is not null and r.package_id::text = p_package) s
   where coalesce(x, '') <> '';
  return coalesce(v, '{}'::text[]);
exception when others then
  raise warning '[ticket_hide] 패키지 가드 회차 읽기 실패 — 통과시킨다: % %', sqlstate, sqlerrm;
  return '{}'::text[];
end $$;

create or replace function public.taam_guard_pkg_group_seeable()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.user_id is null or lower(coalesce(new.status, 'hold')) in ('failed', 'canceled', 'cancelled', 'expired') then return new; end if;
  if public._taam_th_rounds_blocked(public._taam_th_group_rounds(new.purchase_ids, new.package_id::text), new.user_id) then
    raise exception 'TICKET_NOT_AVAILABLE' using errcode = 'P0001';
  end if;
  return new;
end $$;

create or replace function public.taam_guard_pkg_topup_seeable()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_gid text; v_pids text[]; v_pkg text; v_owner uuid;
begin
  if coalesce(new.purpose, '') <> 'package_topup' or lower(coalesce(new.status, 'pending')) in ('failed', 'canceled', 'cancelled') then return new; end if;
  v_gid := nullif(btrim(coalesce(new.metadata->>'group_id', '')), '');
  if v_gid is not null then
    begin
      select o.purchase_ids, o.package_id::text, o.user_id into v_pids, v_pkg, v_owner from public.ticket_package_orders o where o.id = v_gid;
    exception when others then
      raise warning '[ticket_hide] 패키지 카드 주문 가드 묶음 읽기 실패 — 주문 메타로 본다: % %', sqlstate, sqlerrm;
    end;
  end if;
  v_owner := coalesce(new.user_id, v_owner);
  if v_pkg is null then v_pkg := nullif(new.metadata->>'package_id', ''); end if;
  if v_pids is null and jsonb_typeof(new.metadata->'purchase_ids') = 'array' then
    select array_agg(x) into v_pids from jsonb_array_elements_text(new.metadata->'purchase_ids') x;
  end if;
  if public._taam_th_rounds_blocked(public._taam_th_group_rounds(v_pids, v_pkg), v_owner) then
    raise exception 'TICKET_NOT_AVAILABLE' using errcode = 'P0001';
  end if;
  return new;
end $$;

drop trigger if exists trg_taam_guard_pkg_group_seeable on public.ticket_package_orders;
create trigger trg_taam_guard_pkg_group_seeable
  before insert on public.ticket_package_orders
  for each row execute function public.taam_guard_pkg_group_seeable();
drop trigger if exists trg_taam_guard_pkg_topup_seeable on public.payment_orders;
create trigger trg_taam_guard_pkg_topup_seeable
  before insert on public.payment_orders
  for each row when (new.purpose = 'package_topup') execute function public.taam_guard_pkg_topup_seeable();

-- ── F. 회원 RPC — 내게 숨겨진 회차 ─────────────────────────────────────────────────────
create or replace function public.taam_my_hidden_tickets()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  u uuid; v_ban boolean; v_ids text[];
  v_none jsonb := jsonb_build_object('v', 1, 'all', false, 'ids', '[]'::jsonb);
begin
  begin u := auth.uid(); exception when others then u := null; end;
  if u is null then return v_none; end if;
  if exists (select 1 from public.profiles p where p.id = u and p.role in ('super_admin', 'superadmin')) then return v_none; end if;

  v_ban := coalesce(public.taam_is_banned(u), false);          -- 한 번만 센다
  if v_ban and not exists (select 1 from public.admin_grants g where g.user_id = u and g.status = 'approved') then
    return jsonb_build_object('v', 1, 'all', true, 'ids', '[]'::jsonb);
  end if;

  -- 빠른 길: 제한 없음 · 내 명단 줄 없음 · 전용 명단이 하나도 없음 · 조건 회차 없음 → 규칙 함수를 부르지 않는다
  if not v_ban
     and not exists (select 1 from public.ticket_access_lists l where l.user_id = u)
     and not exists (select 1 from public.ticket_access_lists l where l.access_type = 'allow')
     and not exists (select 1 from public.ticket_products tp where tp.audience->>'mode' = 'conditions') then
    return v_none;
  end if;

  -- 후보(숨길 까닭이 있을 수 있는 회차)만 규칙에 넣고, 숨겨진 회차의 살아 있는 패키지 형제를 더한다.
  --   = 승인 대기가 아닌 전 회차에 _taam_ticket_hidden_for 를 돌린 답과 같다(지난 회차 포함 — 날짜로 거르지 않는다).
  --   승인 대기(pending) 회차는 싣지 않는다 — 회원·남의 매장 파트너는 그 회차를 못 읽는다(RLS taam_tp_visible). id 를 주면 미승인 업로드가
  --   있다는 것·언제 올렸는지가 샌다(수정 1차). 회원 화면은 승인 대기 회차를 원래 안 보이므로 답이 잃는 것은 없다.
  with cand as (
    select tp.id
      from public.ticket_products tp
     where lower(coalesce(tp.status, '')) <> 'pending'
       and (v_ban                                                  -- 제한 중인 승인 파트너: 전 회차(자기 매장 것만 통과)
            or tp.audience->>'mode' = 'conditions'
            or exists (select 1 from public.ticket_access_lists l
                        where l.ticket_id = tp.id and (l.access_type = 'allow' or l.user_id = u)))
  ),
  direct as materialized (
    select c.id from cand c where public._taam_ticket_rule_why(c.id, u, false) is not null
  ),
  sib as (
    select s.ticket_product_id as id
      from direct d
      join public.ticket_package_rounds me on me.ticket_product_id = d.id
      join public.ticket_packages pk on pk.id = me.package_id and pk.status = 'active'
      join public.ticket_package_rounds s on s.package_id = me.package_id and s.ticket_product_id <> d.id
      join public.ticket_products stp on stp.id = s.ticket_product_id and lower(coalesce(stp.status, '')) <> 'pending'
  )
  select coalesce(array_agg(x.id order by x.id), '{}'::text[]) into v_ids
    from (select id from direct union select id from sib) x;

  return jsonb_build_object('v', 1, 'all', false, 'ids', to_jsonb(v_ids));
end $$;

-- ── G. 관리 RPC — 슈퍼어드민 · SQL Editor · service_role ──────────────────────────────────

-- 회원 한 줄(이름·연락처) — 관리 RPC 안에서만 쓴다(직접 실행 권한 없음)
create or replace function public._taam_th_member_json(p_user uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object('user_id', p.id, 'display_name', p.display_name, 'phone', p.phone, 'email', p.email,
                               'membership_tier', p.membership_tier, 'deleted', p.deleted_at is not null,
                               'is_test', coalesce(p.is_test, false))
       from public.profiles p where p.id = p_user),
    jsonb_build_object('user_id', p_user, 'display_name', null, 'phone', null, 'email', null,
                       'membership_tier', null, 'deleted', false, 'is_test', false))
$$;

-- 열려 있는 앱이 곧 다시 읽게 한다 — 명단·제한 표는 Realtime 에 없어서, 회차의 updated_at 을 건드린다
--   (좌석이 바뀔 때 touch_ticket_product_on_seat_change 가 하는 것과 같다 · 다른 칸은 안 바꾼다). 실패해도 부른 쪽은 그대로 간다.
create or replace function public._taam_th_nudge(p_ticket_id text)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  if p_ticket_id is not null then
    update public.ticket_products set updated_at = now() where id = p_ticket_id;
  else
    update public.ticket_products set updated_at = now()
     where id = (select tp.id from public.ticket_products tp
                  where lower(coalesce(tp.status, '')) not in ('pending', 'deleterequest')
                  order by tp.updated_at desc nulls last, tp.id desc
                  limit 1);
  end if;
exception when others then
  raise warning '[ticket_hide] 화면 새로고침 신호 실패(무시): % %', sqlstate, sqlerrm;
end $$;

-- G-1. 이용 제한 걸기·바꾸기
create or replace function public.taam_member_ban_set(p_user uuid, p_reason text, p_until date default null)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  v_reason text := btrim(coalesce(p_reason, ''));
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_role text; v_actor uuid; v_changed boolean := false; v_warn jsonb := '[]'::jsonb;
  v_row public.member_bans%rowtype;
begin
  if not public._taam_fee_caller_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if v_reason = '' then raise exception 'REASON_REQUIRED: 사유를 적어 주세요' using errcode = 'P0001'; end if;
  if char_length(v_reason) > 200 then raise exception 'REASON_TOO_LONG: 사유는 200자까지입니다' using errcode = 'P0001'; end if;
  if p_until is not null and p_until < v_today then
    raise exception 'BAD_UNTIL: 기한은 오늘(한국 날짜) 이후여야 합니다' using errcode = 'P0001';
  end if;
  select p.role into v_role from public.profiles p where p.id = p_user;
  if not found then raise exception 'USER_NOT_FOUND: 회원을 찾을 수 없습니다' using errcode = 'P0001'; end if;
  if coalesce(v_role, '') in ('super_admin', 'superadmin') then
    raise exception 'CANNOT_TARGET_ADMIN: 슈퍼어드민에게는 걸 수 없습니다' using errcode = 'P0001';
  end if;
  begin v_actor := auth.uid(); exception when others then v_actor := null; end;

  select * into v_row from public.member_bans b where b.user_id = p_user for update;
  if found and v_row.reason is not distinct from v_reason and v_row.until is not distinct from p_until then
    v_changed := false;                                        -- 같은 내용 — 쓰지 않는다(기록도 없다)
  else
    begin
      insert into public.member_bans (user_id, reason, until, banned_at, banned_by)
      values (p_user, v_reason, p_until, now(), v_actor)
      on conflict (user_id) do update
        set reason = excluded.reason, until = excluded.until,      -- until 을 언제나 다시 쓴다(옛 기한이 남지 않게)
            banned_at = excluded.banned_at, banned_by = excluded.banned_by
      returning * into v_row;
    exception when foreign_key_violation then
      raise exception 'USER_NOT_FOUND: 회원을 찾을 수 없습니다' using errcode = 'P0001';
    end;
    v_changed := true;
    perform public._taam_th_nudge(null);
  end if;

  if exists (select 1 from public.admin_grants g where g.user_id = p_user and g.status = 'approved') then
    v_warn := v_warn || to_jsonb('partner'::text);              -- 승인 파트너: 자기 매장 회차는 그대로 보인다
  end if;
  return jsonb_build_object('ok', true, 'changed', v_changed,
    'ban', jsonb_build_object('user_id', v_row.user_id, 'reason', v_row.reason, 'until', v_row.until,
                              'banned_at', v_row.banned_at, 'banned_by', v_row.banned_by,
                              'active', (v_row.until is null or v_row.until >= v_today)),
    'warn', v_warn);
end $$;

-- G-2. 이용 제한 해제
create or replace function public.taam_member_ban_clear(p_user uuid)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare v_n int := 0;
begin
  if not public._taam_fee_caller_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  delete from public.member_bans b where b.user_id = p_user;
  get diagnostics v_n = row_count;
  if v_n > 0 then perform public._taam_th_nudge(null); end if;
  return jsonb_build_object('ok', true, 'removed', v_n);
end $$;

-- G-3. 이용 제한 목록(지난 것 포함 · 최근 순)
create or replace function public.taam_member_bans_list()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_today date := (now() at time zone 'Asia/Seoul')::date; v_rows jsonb;
begin
  if not public._taam_fee_caller_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  select coalesce(jsonb_agg(
           public._taam_th_member_json(b.user_id) || jsonb_build_object(
             'reason', b.reason, 'until', b.until, 'active', (b.until is null or b.until >= v_today),
             'banned_at', b.banned_at, 'banned_by', b.banned_by,
             'banned_by_name', (select p.display_name from public.profiles p where p.id = b.banned_by))
           order by b.banned_at desc, b.user_id), '[]'::jsonb)
    into v_rows
    from public.member_bans b;
  return jsonb_build_object('today', to_char(v_today, 'YYYY-MM-DD'), 'rows', v_rows);
end $$;

-- G-4. 명단 설정 — p_type 'block'(이 회원에게 숨김) · 'allow'(이 회원에게만 공개) · 'none'(명단에서 뺌)
--   🆕 수정 5차: 승인 대기(pending) 회차면 대기 명단(ticket_access_staged)에 적는다 — 게시 승인 순간 같은 트랜잭션에서 명단으로 옮겨진다(G-11).
--     (수정 3차는 TICKET_PENDING 으로 거절했다 — 「승인 → 명단」 사이에 회차가 모든 회원에게 열렸다.) 응답 staged = 대기 명단에 적었다.
--     승인과 엇갈리지 않게 그 회차 줄을 공유 잠금으로 잡고 상태를 다시 본다(승인이 먼저면 명단에 · 이 호출이 먼저면 승인이 기다렸다가 옮긴다).
create or replace function public.taam_ticket_access_set(p_ticket_id text, p_user uuid, p_type text, p_note text default null)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  v_type text := lower(btrim(coalesce(p_type, '')));
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_role text; v_actor uuid; v_prev text := 'none'; v_n int := 0; v_ch int := 0;
  v_block int := 0; v_allow int := 0; v_warn jsonb := '[]'::jsonb; v_pending boolean := false;
begin
  if not public._taam_fee_caller_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if v_type not in ('block', 'allow', 'none') then
    raise exception 'BAD_TYPE: block · allow · none 중 하나여야 합니다' using errcode = 'P0001';
  end if;
  if v_type <> 'none' then
    if v_note is not null and char_length(v_note) > 200 then
      raise exception 'NOTE_TOO_LONG: 메모는 200자까지입니다' using errcode = 'P0001';
    end if;
    if p_ticket_id is null or not exists (select 1 from public.ticket_products tp where tp.id = p_ticket_id) then
      raise exception 'TICKET_NOT_FOUND: 회차를 찾을 수 없습니다' using errcode = 'P0001';
    end if;
    select p.role into v_role from public.profiles p where p.id = p_user;
    if not found then raise exception 'USER_NOT_FOUND: 회원을 찾을 수 없습니다' using errcode = 'P0001'; end if;
    if coalesce(v_role, '') in ('super_admin', 'superadmin') then
      raise exception 'CANNOT_TARGET_ADMIN: 슈퍼어드민에게는 걸 수 없습니다' using errcode = 'P0001';
    end if;
  end if;
  begin v_actor := auth.uid(); exception when others then v_actor := null; end;

  if p_ticket_id is not null and p_user is not null then
    -- 승인 대기 회차인가 — 승인(UPDATE status)과 엇갈리지 않게 회차 줄을 공유 잠금으로 잡은 뒤 다시 본다
    if exists (select 1 from public.ticket_products tp where tp.id = p_ticket_id and lower(coalesce(tp.status, '')) = 'pending') then
      perform 1 from public.ticket_products tp where tp.id = p_ticket_id for share;
      v_pending := exists (select 1 from public.ticket_products tp where tp.id = p_ticket_id and lower(coalesce(tp.status, '')) = 'pending');
    end if;

    -- 같은 (회차, 회원)을 동시에 고치는 두 호출을 줄 세운다
    perform pg_advisory_xact_lock(hashtextextended('taam_tal|' || p_ticket_id || '|' || p_user::text, 0));

    select l.access_type into v_prev from public.ticket_access_lists l
     where l.ticket_id = p_ticket_id and l.user_id = p_user
     order by case l.access_type when 'block' then 0 else 1 end       -- 옛 두 줄(차단+전용)이면 차단이 이긴다
     limit 1;
    if v_prev is null then
      select s.access_type into v_prev from public.ticket_access_staged s where s.ticket_id = p_ticket_id and s.user_id = p_user;
    end if;
    v_prev := coalesce(v_prev, 'none');

    if v_type = 'none' then
      delete from public.ticket_access_lists l where l.ticket_id = p_ticket_id and l.user_id = p_user;
      get diagnostics v_n = row_count; v_ch := v_ch + v_n;
      delete from public.ticket_access_staged s where s.ticket_id = p_ticket_id and s.user_id = p_user;   -- 대기 명단도(남은 것 정리 포함)
      get diagnostics v_n = row_count; v_ch := v_ch + v_n;
    elsif v_pending then
      -- 승인 대기 회차 — 명단 표의 옛 줄(수정 3차 전)은 지우고 대기 명단에 한 줄로. 같은 종류면 메모만(누가·언제 그대로)
      delete from public.ticket_access_lists l where l.ticket_id = p_ticket_id and l.user_id = p_user;
      get diagnostics v_n = row_count; v_ch := v_ch + v_n;
      if not exists (select 1 from auth.users u where u.id = p_user) then   -- 🆕 수정 6차: FK 대신(위 표 주석)
        raise exception 'USER_NOT_FOUND: 회원을 찾을 수 없습니다' using errcode = 'P0001';
      end if;
      begin
        insert into public.ticket_access_staged as s (ticket_id, user_id, access_type, note, added_by, added_at)
        values (p_ticket_id, p_user, v_type, v_note, v_actor, now())
        on conflict (ticket_id, user_id) do update
          set access_type = excluded.access_type, note = excluded.note,
              added_by = case when s.access_type = excluded.access_type then s.added_by else excluded.added_by end,
              added_at = case when s.access_type = excluded.access_type then s.added_at else excluded.added_at end
          where s.access_type is distinct from excluded.access_type or s.note is distinct from excluded.note;
      exception when foreign_key_violation then
        raise exception 'USER_NOT_FOUND: 회원을 찾을 수 없습니다' using errcode = 'P0001';
      end;
      get diagnostics v_n = row_count; v_ch := v_ch + v_n;
    else
      delete from public.ticket_access_staged s where s.ticket_id = p_ticket_id and s.user_id = p_user;   -- 승인된 회차에 남은 대기 줄(있으면) 정리
      delete from public.ticket_access_lists l
       where l.ticket_id = p_ticket_id and l.user_id = p_user and l.access_type <> v_type;
      get diagnostics v_n = row_count; v_ch := v_ch + v_n;
      if exists (select 1 from public.ticket_access_lists l
                  where l.ticket_id = p_ticket_id and l.user_id = p_user and l.access_type = v_type) then
        update public.ticket_access_lists l set note = v_note                     -- 같은 종류가 있으면 메모만
         where l.ticket_id = p_ticket_id and l.user_id = p_user and l.access_type = v_type
           and l.note is distinct from v_note;
        get diagnostics v_n = row_count; v_ch := v_ch + v_n;
      else
        begin
          insert into public.ticket_access_lists (ticket_id, user_id, access_type, added_by, added_at, note)
          values (p_ticket_id, p_user, v_type, v_actor, now(), v_note);
        exception when foreign_key_violation then
          raise exception 'USER_NOT_FOUND: 회원을 찾을 수 없습니다' using errcode = 'P0001';
        end;
        v_ch := v_ch + 1;
      end if;
    end if;
    -- 화면 새로고침 신호 — 승인 대기 회차는 회원이 못 본다(승인 화면의 「바뀌었습니다」 검사도 건드리지 않게 건너뛴다)
    if v_ch > 0 and not v_pending then perform public._taam_th_nudge(p_ticket_id); end if;

    if coalesce(public.taam_can_manage_ticket_as(p_ticket_id, p_user), false) then v_warn := v_warn || to_jsonb('manager'::text); end if;
    if coalesce(public.taam_is_banned(p_user), false) then v_warn := v_warn || to_jsonb('banned'::text); end if;
    if exists (select 1 from public.ticket_package_rounds r
                 join public.ticket_packages pk on pk.id = r.package_id and pk.status = 'active'
                where r.ticket_product_id = p_ticket_id) then
      v_warn := v_warn || to_jsonb('package'::text);
    end if;
  end if;

  select count(*) filter (where x.t = 'block'), count(*) filter (where x.t = 'allow')
    into v_block, v_allow
    from (select l.access_type as t from public.ticket_access_lists l where l.ticket_id = p_ticket_id
          union all
          select s.access_type from public.ticket_access_staged s where s.ticket_id = p_ticket_id) x;

  return jsonb_build_object('ok', true, 'ticket_id', p_ticket_id, 'user_id', p_user, 'type', v_type, 'prev', v_prev,
                            'changed', v_ch > 0, 'staged', v_pending,
                            'counts', jsonb_build_object('block', coalesce(v_block, 0), 'allow', coalesce(v_allow, 0)),
                            'warn', v_warn);
end $$;

-- G-5. 한 회차의 명단
--   🆕 수정 5차: 대기 명단(승인 대기 회차 · ticket_access_staged)의 줄도 싣는다 — 줄마다 staged(true = 게시 승인 때 적용) ·
--     pending(이 회차가 승인 대기) · staging(이 서버가 승인 대기 회차의 명단을 받는다 — 앱이 「넣기」를 보여 줄지 정한다).
create or replace function public.taam_ticket_access_list(p_ticket_id text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_tp public.ticket_products%rowtype; v_pkg jsonb; v_block jsonb; v_allow jsonb;
begin
  if not public._taam_fee_caller_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  select * into v_tp from public.ticket_products tp where tp.id = p_ticket_id;
  if not found then raise exception 'TICKET_NOT_FOUND: 회차를 찾을 수 없습니다' using errcode = 'P0001'; end if;

  select jsonb_build_object('id', pk.id, 'title', pk.title,
           'round_ids', (select coalesce(jsonb_agg(r2.ticket_product_id order by r2.sort, r2.ticket_product_id), '[]'::jsonb)
                           from public.ticket_package_rounds r2 where r2.package_id = pk.id))
    into v_pkg
    from public.ticket_package_rounds r
    join public.ticket_packages pk on pk.id = r.package_id and pk.status = 'active'
   where r.ticket_product_id = p_ticket_id
   limit 1;

  with l as (
    select x.user_id, x.access_type, x.note, x.added_at, x.added_by, false as staged
      from public.ticket_access_lists x where x.ticket_id = p_ticket_id
    union all
    select y.user_id, y.access_type, y.note, y.added_at, y.added_by, true
      from public.ticket_access_staged y where y.ticket_id = p_ticket_id
  )
  select coalesce(jsonb_agg(
           public._taam_th_member_json(l.user_id) || jsonb_build_object(
             'banned', coalesce(public.taam_is_banned(l.user_id), false),
             'manager', coalesce(public.taam_can_manage_ticket_as(p_ticket_id, l.user_id), false),
             'note', l.note, 'added_at', l.added_at, 'added_by', l.added_by, 'staged', l.staged,
             'added_by_name', (select p.display_name from public.profiles p where p.id = l.added_by))
           order by l.added_at desc, l.user_id) filter (where l.access_type = 'block'), '[]'::jsonb),
         coalesce(jsonb_agg(
           public._taam_th_member_json(l.user_id) || jsonb_build_object(
             'banned', coalesce(public.taam_is_banned(l.user_id), false),
             'manager', coalesce(public.taam_can_manage_ticket_as(p_ticket_id, l.user_id), false),
             'note', l.note, 'added_at', l.added_at, 'added_by', l.added_by, 'staged', l.staged,
             'added_by_name', (select p.display_name from public.profiles p where p.id = l.added_by))
           order by l.added_at desc, l.user_id) filter (where l.access_type = 'allow'), '[]'::jsonb)
    into v_block, v_allow
    from l;

  return jsonb_build_object('ticket_id', v_tp.id, 'rest_name', v_tp.rest_name, 'date', v_tp.date, 'time', v_tp.time,
                            'min_tier', coalesce(v_tp.min_tier, ''), 'audience', v_tp.audience, 'package', v_pkg,
                            'pending', lower(coalesce(v_tp.status, '')) = 'pending', 'staging', true,
                            'block', coalesce(v_block, '[]'::jsonb), 'allow', coalesce(v_allow, '[]'::jsonb));
end $$;

-- G-6. 회차별 명단 건수(+ 활성 이용 제한 수) — 티켓 줄 배지
create or replace function public.taam_ticket_access_counts(p_ticket_ids text[] default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_counts jsonb; v_bans int; v_today date := (now() at time zone 'Asia/Seoul')::date;
begin
  if not public._taam_fee_caller_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if p_ticket_ids is not null and cardinality(p_ticket_ids) > 500 then
    raise exception 'TOO_MANY: 한 번에 500개까지입니다' using errcode = 'P0001';
  end if;
  select coalesce(jsonb_object_agg(s.ticket_id, jsonb_build_object('block', s.b, 'allow', s.a)), '{}'::jsonb)
    into v_counts
    from (select l.ticket_id,
                 count(*) filter (where l.access_type = 'block') as b,
                 count(*) filter (where l.access_type = 'allow') as a
            from (select x.ticket_id, x.access_type from public.ticket_access_lists x
                  union all                                         -- 🆕 수정 5차: 대기 명단(승인 대기 회차)도 센다
                  select y.ticket_id, y.access_type from public.ticket_access_staged y) l
           where p_ticket_ids is null or l.ticket_id = any(p_ticket_ids)
           group by l.ticket_id) s;
  select count(*) into v_bans from public.member_bans b where b.until is null or b.until >= v_today;
  return jsonb_build_object('counts', v_counts, 'bans_active', coalesce(v_bans, 0));
end $$;

-- G-7. 한 회차가 몇 명에게 보이고 몇 명에게 숨겨지나(사유별) — 탈퇴·슈퍼어드민·테스트 계정 제외
--   🆕 수정 3차: managers = 그 중 이 회차의 관리자(그 매장 승인 파트너) 수 — 규칙 단계 ② 라 어떤 명단·조건에도 늘 보인다.
--     「첫 전용 회원을 넣으면 몇 명에게서 숨겨지나」 = visible − managers − (고른 회원이 지금 보이고 이 셈에 드는 회원이면 1).
create or replace function public.taam_ticket_audience_stats(p_ticket_id text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_all int; v_hid int; v_ban int; v_block int; v_allow int; v_at int; v_av int; v_pkg int; v_mgr int;
begin
  if not public._taam_fee_caller_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if p_ticket_id is null or not exists (select 1 from public.ticket_products tp where tp.id = p_ticket_id) then
    raise exception 'TICKET_NOT_FOUND: 회차를 찾을 수 없습니다' using errcode = 'P0001';
  end if;
  with s as materialized (
    select public._taam_ticket_hide_why(p_ticket_id, p.id) as w,
           coalesce(public.taam_can_manage_ticket_as(p_ticket_id, p.id), false) as mgr
      from public.profiles p
     where p.deleted_at is null
       and coalesce(p.role, '') not in ('super_admin', 'superadmin')
       and coalesce(p.is_test, false) = false
  )
  select count(*), count(*) filter (where w is not null),
         count(*) filter (where w = 'ban'), count(*) filter (where w = 'block'), count(*) filter (where w = 'allow_other'),
         count(*) filter (where w = 'audience_tier'), count(*) filter (where w = 'audience_visit'), count(*) filter (where w = 'package'),
         count(*) filter (where mgr and w is null)
    into v_all, v_hid, v_ban, v_block, v_allow, v_at, v_av, v_pkg, v_mgr
    from s;
  return jsonb_build_object('ticket_id', p_ticket_id, 'members', v_all, 'visible', v_all - v_hid, 'hidden', v_hid, 'managers', coalesce(v_mgr, 0),
    'why', jsonb_build_object('ban', v_ban, 'block', v_block, 'allow_other', v_allow,
                              'audience_tier', v_at, 'audience_visit', v_av, 'package', v_pkg));
end $$;

-- G-8. 한 회원에게 숨겨진 티켓 — 이용 제한 상태 · 앞으로의 숨긴 회차(사유) · 그 회원의 명단 줄 전부
create or replace function public.taam_member_hidden_tickets(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_today date := (now() at time zone 'Asia/Seoul')::date;
  v_from text := to_char((now() at time zone 'Asia/Seoul')::date - 1, 'YYYY.MM.DD');
  v_role text; v_partner boolean; v_ban public.member_bans%rowtype; v_has_ban boolean; v_active boolean := false;
  v_all boolean; v_rounds jsonb := '[]'::jsonb; v_lists jsonb;
begin
  if not public._taam_fee_caller_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  select p.role into v_role from public.profiles p where p.id = p_user;
  if not found then raise exception 'USER_NOT_FOUND: 회원을 찾을 수 없습니다' using errcode = 'P0001'; end if;
  v_partner := exists (select 1 from public.admin_grants g where g.user_id = p_user and g.status = 'approved');

  select * into v_ban from public.member_bans b where b.user_id = p_user;
  v_has_ban := found;
  if v_has_ban then v_active := (v_ban.until is null or v_ban.until >= v_today); end if;
  v_all := v_active and not v_partner and coalesce(v_role, '') not in ('super_admin', 'superadmin');

  if not v_all then
    with s as materialized (
      select tp.id, tp.rest_name, tp.date, tp.time, tp.status, public._taam_ticket_hide_why(tp.id, p_user) as w
        from public.ticket_products tp
       where coalesce(tp.date, '') >= v_from                      -- 'YYYY.MM.DD' 글자 비교(어제부터)
    )
    select coalesce(jsonb_agg(jsonb_build_object(
               'ticket_id', s.id, 'rest_name', s.rest_name, 'date', s.date, 'time', s.time, 'status', s.status, 'why', s.w,
               'note', (select l.note from public.ticket_access_lists l
                         where l.ticket_id = s.id and l.user_id = p_user
                         order by case l.access_type when 'block' then 0 else 1 end limit 1))
             order by s.date, s.time, s.id), '[]'::jsonb)
      into v_rounds
      from s where s.w is not null;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
             'ticket_id', l.ticket_id, 'type', l.access_type, 'note', l.note, 'added_at', l.added_at,
             'added_by_name', (select p.display_name from public.profiles p where p.id = l.added_by),
             'rest_name', tp.rest_name, 'date', tp.date, 'time', tp.time, 'staged', l.staged,
             'past', (tp.id is null or coalesce(tp.date, '') < v_from))
           order by l.added_at desc, l.ticket_id, l.access_type), '[]'::jsonb)
    into v_lists
    from (select x.ticket_id, x.user_id, x.access_type, x.note, x.added_at, x.added_by, false as staged
            from public.ticket_access_lists x where x.user_id = p_user
          union all                                                 -- 🆕 수정 5차: 대기 명단(승인 대기 회차 · 게시 승인 때 적용)도
          select y.ticket_id, y.user_id, y.access_type, y.note, y.added_at, y.added_by, true
            from public.ticket_access_staged y where y.user_id = p_user) l
    left join public.ticket_products tp on tp.id = l.ticket_id;

  return jsonb_build_object(
    'user', public._taam_th_member_json(p_user) || jsonb_build_object('role', v_role, 'partner', v_partner),
    'ban', case when v_has_ban then jsonb_build_object(
                  'reason', v_ban.reason, 'until', v_ban.until, 'active', v_active,
                  'banned_at', v_ban.banned_at, 'banned_by', v_ban.banned_by,
                  'banned_by_name', (select p.display_name from public.profiles p where p.id = v_ban.banned_by))
                else null end,
    'all', v_all, 'rounds', v_rounds, 'lists', v_lists);
end $$;

-- G-9. 회차마다 숨겨진 회원 uid — 오픈 알림 등에서 뺄 대상. 표가 아니라 jsonb 한 덩어리(PostgREST 는 표를 1000줄에서 자른다).
--   "tickets" = 요청한 id 중 실제로 있는(판정한) 회차 수. 숨겨진 회원이 없는 회차·없는 id 는 hidden 에 싣지 않는다.
create or replace function public.taam_ticket_hidden_uids(p_ticket_ids text[])
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_hidden jsonb; v_n int;
begin
  if not public._taam_fee_caller_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  if p_ticket_ids is not null and cardinality(p_ticket_ids) > 200 then
    raise exception 'TOO_MANY: 한 번에 200개까지입니다' using errcode = 'P0001';
  end if;
  with req as (
    select distinct tp.id from unnest(coalesce(p_ticket_ids, '{}'::text[])) as x(id)
      join public.ticket_products tp on tp.id = x.id
  ),
  grp as (                                                     -- 회차와 그 「가족」(자기 + 살아 있는 패키지의 형제)
    select r.id as rid, r.id as fid from req r
    union
    select r.id, s.ticket_product_id
      from req r
      join public.ticket_package_rounds me on me.ticket_product_id = r.id
      join public.ticket_packages pk on pk.id = me.package_id and pk.status = 'active'
      join public.ticket_package_rounds s on s.package_id = me.package_id
  ),
  fam as (
    select g.rid, g.fid,
           coalesce(tp.audience->>'mode' = 'conditions', false) as cond,
           exists (select 1 from public.ticket_access_lists l where l.ticket_id = g.fid and l.access_type = 'allow') as has_allow
      from grp g join public.ticket_products tp on tp.id = g.fid
  ),
  mem as (
    select p.id as uid, exists (select 1 from public.member_bans b where b.user_id = p.id) as has_ban
      from public.profiles p
     where p.deleted_at is null and coalesce(p.role, '') not in ('super_admin', 'superadmin')
  ),
  pairs as materialized (                                      -- 숨길 까닭이 있을 수 있는 (회차, 회원)만 규칙에 넣는다
    select distinct f.rid, m.uid
      from fam f cross join mem m
     where m.has_ban or f.cond or f.has_allow
        or exists (select 1 from public.ticket_access_lists l where l.ticket_id = f.fid and l.user_id = m.uid)
  ),
  hid as (
    select q.rid, jsonb_agg(q.uid order by q.uid) as uids
      from pairs q
     where public._taam_ticket_hidden_for(q.rid, q.uid)
     group by q.rid
  )
  select coalesce((select jsonb_object_agg(h.rid, h.uids) from hid h), '{}'::jsonb), (select count(*) from req)
    into v_hidden, v_n;
  return jsonb_build_object('v', 1, 'hidden', v_hidden, 'tickets', coalesce(v_n, 0));
end $$;

-- G-10. 한 건 확인(구매 규정 예외 화면의 경고 줄)
create or replace function public.taam_ticket_hidden_check(p_ticket_id text, p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_why text;
begin
  if not public._taam_fee_caller_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  v_why := public._taam_ticket_hide_why(p_ticket_id, p_user);
  -- 🆕 수정 3차: manager — 이 회차의 관리자(규칙 단계 ②)라 명단·조건과 무관하게 늘 보인다(첫 전용 회원 확인창이 수를 셀 때 뺀다)
  return jsonb_build_object('hidden', v_why is not null, 'why', v_why,
                            'manager', coalesce(public.taam_can_manage_ticket_as(p_ticket_id, p_user), false));
end $$;

-- ── 감사 기록 — 누가·언제는 서버가 적는다 ──────────────────────────────────────────────
--   INSERT/UPDATE(제한·명단): 기록을 못 남기면 그 변경도 실패한다(기록 없는 제한이 더 나쁘다).
--   DELETE(탈퇴·계정 삭제의 연쇄 삭제 포함) · 회차의 공개 대상 변경: 기록 실패는 삼킨다(계정 삭제·티켓 저장을 막지 않는다).
create or replace function public.taam_ticket_hide_log_fn()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_action text; v_user uuid; v_ticket text; v_detail jsonb;
begin
  begin v_actor := auth.uid(); exception when others then v_actor := null; end;
  if TG_TABLE_NAME = 'member_bans' then
    if TG_OP = 'INSERT' then
      v_action := 'ban_set'; v_user := new.user_id;
      v_detail := jsonb_build_object('reason', new.reason, 'until', new.until);
    elsif TG_OP = 'UPDATE' then
      v_action := 'ban_update'; v_user := new.user_id;
      v_detail := jsonb_build_object('old', jsonb_build_object('reason', old.reason, 'until', old.until),
                                     'new', jsonb_build_object('reason', new.reason, 'until', new.until));
    else
      v_action := 'ban_clear'; v_user := old.user_id;
      v_detail := jsonb_build_object('reason', old.reason, 'until', old.until, 'banned_at', old.banned_at, 'banned_by', old.banned_by);
    end if;
  elsif TG_TABLE_NAME in ('ticket_access_lists', 'ticket_access_staged') then
    -- 🆕 수정 5차: 대기 명단(승인 대기 회차)도 같은 기록 — detail.staged = true. 게시 승인이 대기 줄을 명단으로 옮길 때(G-11 · apply)의
    --   대기 줄 지우기는 적지 않는다(이어서 명단 표의 list_add 가 적힌다) · 회차를 지워 대기 줄이 사라지면 reason 'round_deleted'.
    if TG_TABLE_NAME = 'ticket_access_staged' and TG_OP = 'DELETE'
       and coalesce(current_setting('taam.th_staged_op', true), '') = 'apply' then
      return null;
    end if;
    if TG_OP = 'INSERT' then
      v_action := 'list_add'; v_user := new.user_id; v_ticket := new.ticket_id;
      v_detail := jsonb_build_object('type', new.access_type, 'note', new.note);
    elsif TG_OP = 'UPDATE' then
      v_action := case when old.access_type is distinct from new.access_type then 'list_add' else 'list_update' end;
      v_user := new.user_id; v_ticket := new.ticket_id;
      v_detail := jsonb_build_object('type', new.access_type, 'old_note', old.note, 'new_note', new.note)
               || case when old.access_type is distinct from new.access_type then jsonb_build_object('old_type', old.access_type) else '{}'::jsonb end;
    else
      v_action := 'list_remove'; v_user := old.user_id; v_ticket := old.ticket_id;
      v_detail := jsonb_build_object('type', old.access_type, 'note', old.note, 'added_by', old.added_by, 'added_at', old.added_at);
    end if;
    if TG_TABLE_NAME = 'ticket_access_staged' then
      v_detail := v_detail || jsonb_build_object('staged', true)
               || case when TG_OP = 'DELETE' and coalesce(current_setting('taam.th_staged_op', true), '') = 'drop'
                       then jsonb_build_object('reason', 'round_deleted') else '{}'::jsonb end;
    end if;
  elsif TG_TABLE_NAME = 'ticket_products' then
    v_action := 'audience_set'; v_ticket := new.id::text;
    v_detail := jsonb_build_object('old', old.audience, 'new', new.audience);
  else
    return null;
  end if;
  insert into public.ticket_hide_log (actor, action, user_id, ticket_id, detail)
  values (v_actor, v_action, v_user, v_ticket, coalesce(v_detail, '{}'::jsonb));
  return null;
exception when others then
  if TG_OP = 'DELETE' or TG_TABLE_NAME = 'ticket_products' then
    raise warning '[ticket_hide] 감사 기록 실패(변경은 그대로 진행): % %', sqlstate, sqlerrm;
    return null;
  end if;
  raise;
end $$;

drop trigger if exists trg_taam_member_bans_log on public.member_bans;
create trigger trg_taam_member_bans_log
  after insert or update or delete on public.member_bans
  for each row execute function public.taam_ticket_hide_log_fn();

drop trigger if exists trg_taam_tal_log on public.ticket_access_lists;
create trigger trg_taam_tal_log
  after insert or update or delete on public.ticket_access_lists
  for each row execute function public.taam_ticket_hide_log_fn();

drop trigger if exists trg_taam_tas_log on public.ticket_access_staged;
create trigger trg_taam_tas_log
  after insert or update or delete on public.ticket_access_staged
  for each row execute function public.taam_ticket_hide_log_fn();

drop trigger if exists trg_taam_tp_audience_log on public.ticket_products;
create trigger trg_taam_tp_audience_log
  after update of audience on public.ticket_products
  for each row when (old.audience is distinct from new.audience)
  execute function public.taam_ticket_hide_log_fn();

-- ── G-11. 🆕 수정 5차 — 게시 승인 순간 대기 명단을 명단으로 옮긴다(같은 트랜잭션) · 회차를 지우면(거절) 대기 명단도 지운다 ─────────
--   승인(pending → 그 밖)은 앱의 「게시 승인」(조건부 UPDATE)·SQL Editor 어느 길이든 이 트리거를 지난다. 옮기기에 실패하면 승인도 실패한다 —
--   명단 없이 공개되는 것(승인과 명단 사이의 틈)을 막는 것이 이 표의 목적이다. 대기 줄이 없으면 아무것도 하지 않는다.
--   같은 회원의 명단 표 줄(옛 것)은 대기 줄로 바꾼다(한 회원 = 한 줄 · G-4 와 같다). 대기 줄을 적은 어드민 계정이 그 사이 지워졌으면 added_by 를 비운다(FK).
create or replace function public.taam_tp_staged_access_fn()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if TG_OP = 'DELETE' then
    perform set_config('taam.th_staged_op', 'drop', true);
    delete from public.ticket_access_staged s where s.ticket_id = old.id::text;
    perform set_config('taam.th_staged_op', '', true);
    return null;
  end if;
  if not exists (select 1 from public.ticket_access_staged s where s.ticket_id = new.id::text) then return null; end if;
  delete from public.ticket_access_lists l using public.ticket_access_staged s
   where s.ticket_id = new.id::text and l.ticket_id = s.ticket_id and l.user_id = s.user_id;
  -- 🆕 수정 6차: 대기 줄의 회원 계정이 그 사이 지워졌으면 옮기지 않는다(대기 표에 FK 가 없다 · 명단 표는 auth.users FK) — 아래에서 같이 지운다
  insert into public.ticket_access_lists (ticket_id, user_id, access_type, added_by, added_at, note)
  select s.ticket_id, s.user_id, s.access_type,
         case when s.added_by is not null and exists (select 1 from auth.users u where u.id = s.added_by) then s.added_by end,
         s.added_at, s.note
    from public.ticket_access_staged s
   where s.ticket_id = new.id::text
     and exists (select 1 from auth.users u where u.id = s.user_id);
  perform set_config('taam.th_staged_op', 'apply', true);
  delete from public.ticket_access_staged s where s.ticket_id = new.id::text;
  perform set_config('taam.th_staged_op', '', true);
  return null;
end $$;

drop trigger if exists trg_taam_tp_staged_access on public.ticket_products;
create trigger trg_taam_tp_staged_access
  after update on public.ticket_products
  for each row when (lower(coalesce(old.status, '')) = 'pending' and lower(coalesce(new.status, '')) <> 'pending')
  execute function public.taam_tp_staged_access_fn();
drop trigger if exists trg_taam_tp_staged_access_del on public.ticket_products;
create trigger trg_taam_tp_staged_access_del
  after delete on public.ticket_products
  for each row execute function public.taam_tp_staged_access_fn();

-- ── H. 재구매 해제 알림 대상에서 숨긴 회원을 뺀다 — 아는 판(md5 7bdbb0c1…)일 때만 한 줄 덧댄다 ─────────
--   슈퍼어드민의 수동 푸시와 매일 10:00 크론(taam_notify_repurchase_released)이 둘 다 이 함수를 쓴다.
do $rep$
declare
  v_oid oid := to_regprocedure('public.taam_repurchase_release_targets(text)');
  v_src text; v_def text; v_new text;
  v_anchor text := 'and abs(k.reservation_date::date - tk.tdate) < r.repurchase_day' || E'\n';
  v_add text := '      and not public._taam_ticket_hidden_for(tk.tid, k.user_id)  -- TICKET_HIDE_20261120: 숨긴 회차는 알리지 않는다' || E'\n';
begin
  if v_oid is null then
    raise warning '[ticket_hide] taam_repurchase_release_targets(text) 가 없습니다 — 건너뜀';
    return;
  end if;
  select p.prosrc into v_src from pg_proc p where p.oid = v_oid;
  if v_src like '%TICKET_HIDE_20261120%' then
    raise notice '[ticket_hide] taam_repurchase_release_targets — 이미 덧댐(그대로)';
    return;
  end if;
  if md5(v_src) <> '7bdbb0c17399441d7c6e1af121e400f5' then
    raise warning '[ticket_hide] taam_repurchase_release_targets 본문이 아는 판이 아닙니다(md5 %) — 건드리지 않음', md5(v_src);
    return;
  end if;
  v_def := pg_get_functiondef(v_oid);
  if (length(v_def) - length(replace(v_def, v_anchor, ''))) <> length(v_anchor) then
    raise warning '[ticket_hide] taam_repurchase_release_targets 에서 덧댈 자리를 정확히 한 곳 찾지 못했습니다 — 건드리지 않음';
    return;
  end if;
  v_new := replace(v_def, v_anchor, v_anchor || v_add);
  execute v_new;
  raise notice '[ticket_hide] taam_repurchase_release_targets — 덧댐';
end $rep$;

-- ── H-2. 파트너 「예약 · 회원 조회」의 방문 수 = 같은 셈 — 아는 판(md5)일 때만 정확히 한 곳씩 (수정 1차) ─────────────
--   운영자 답 ④(2026-11-20): 방문 후 반환 = 방문 1회 — 「앱이 같은 수를 보여 주는 곳이 있으면 거기에도 똑같이」.
--   회원 팝업의 「방문 N」(taam_partner_member stats.visits)은 attended 또는 status used 를 세고 방문 후 반환(취소로 남는다)을 안 셌다 —
--   공개 대상 방문 조건이 숨기고 막는 근거와 어드민이 보는 수가 달랐다. 이제 같은 한 줄 판정(_taam_ticket_visited · 셈은 _taam_visit_count_raw).
--   방문 후 반환 줄은 「취소」 수·거름에서 빠지고 「방문」으로 간다(한 줄이 둘에 세지지 않게) · 줄에는 visit_counted 표시(앱 배지).
create or replace function pg_temp._th_patch(p_sig text, p_md5 text, p_old text[], p_new text[])
returns text language plpgsql as $$
declare v_oid oid := to_regprocedure(p_sig); v_src text; v_def text; i int; v_n int;
begin
  if v_oid is null then return 'missing'; end if;
  select p.prosrc into v_src from pg_proc p where p.oid = v_oid;
  if v_src like '%TICKET_HIDE_20261120%' then return 'already'; end if;
  if md5(v_src) <> p_md5 then return 'unknown:' || md5(v_src); end if;
  v_def := pg_get_functiondef(v_oid);
  for i in 1 .. cardinality(p_old) loop
    v_n := (length(v_def) - length(replace(v_def, p_old[i], ''))) / length(p_old[i]);
    if v_n <> 1 then return 'anchor' || i || ':' || v_n; end if;
    v_def := replace(v_def, p_old[i], p_new[i]);
  end loop;
  execute v_def;
  return 'patched';
end $$;

do $pt$
declare r text; v_vis text := 'public._taam_ticket_visited(t.status, t.visit_status, t.extra_data, t.reservation_date)';
begin
  r := pg_temp._th_patch('public._taam_pt_row(public.tickets,text)', '815d9149895579ef5f4badd641b7dae8',
    array['''used_at'', t.used_at, ''visit_marked_at'', t.visit_marked_at,' || E'\n'],
    array['''used_at'', t.used_at, ''visit_marked_at'', t.visit_marked_at,' || E'\n'
          || '    ''visit_counted'', case when ' || v_vis || ' then true end,   -- TICKET_HIDE_20261120: 방문으로 센 줄(방문 후 반환 포함 · 공개 대상 조건과 같은 판정)' || E'\n']);
  raise notice '[ticket_hide] 파트너 조회 _taam_pt_row — %', r;

  r := pg_temp._th_patch('public.taam_partner_member(text,uuid)', '4c309568b3007bd399b45fb84b313d2a',
    array['''visits'', (select count(*) from public.tickets t where t.user_id = p_uid and t.restaurant_id::text = p_rest and (t.visit_status = ''attended'' or lower(coalesce(t.status, '''')) = ''used'')),',
          '''cancels'', (select count(*) from public.tickets t where t.user_id = p_uid and t.restaurant_id::text = p_rest and lower(coalesce(t.status, '''')) in (''cancelled'', ''canceled'')),'],
    array['''visits'', public._taam_visit_count_raw(p_uid, p_rest),   -- TICKET_HIDE_20261120: 공개 대상 방문 조건과 같은 셈(방문 후 반환 = 방문)',
          '''cancels'', (select count(*) from public.tickets t where t.user_id = p_uid and t.restaurant_id::text = p_rest and lower(coalesce(t.status, '''')) in (''cancelled'', ''canceled'')'
          || E'\n' || '                    and not ' || v_vis || '),']);
  raise notice '[ticket_hide] 파트너 조회 taam_partner_member — %', r;

  r := pg_temp._th_patch('public.taam_partner_reservations(text,date,date,text,text)', '1f4572318dfb5a6278985c41480d3a5e',
    array['(p_status = ''cancelled'' and lower(coalesce(t.status, '''')) in (''cancelled'', ''canceled'')) or',
          '(p_status = ''visited'' and (t.visit_status = ''attended'' or lower(coalesce(t.status, '''')) = ''used'')))'],
    array['(p_status = ''cancelled'' and lower(coalesce(t.status, '''')) in (''cancelled'', ''canceled'')'
          || E'\n' || '               and not ' || v_vis || ') or   -- TICKET_HIDE_20261120: 방문 후 반환은 「방문」',
          '(p_status = ''visited'' and ' || v_vis || '))']);
  raise notice '[ticket_hide] 파트너 조회 taam_partner_reservations — %', r;

  -- 🆕 수정 2차: 대관 게스트 시트(셰프에게 가는 「御店 N回目 / 初訪問」)의 방문 횟수도 같은 셈 — 「구매자 불러오기」가 옛 식(attended · 취소 제외)을
  --   본문에 따로 적어 두어 방문 후 반환 손님이 初訪問 으로 나갔다. 셈 한 곳(_taam_visit_count_raw)을 부르게 한 곳만 바꾼다(라이브 md5 d86ee6b4…).
  r := pg_temp._th_patch('public.taam_kashikiri_import_teams(uuid)', 'd86ee6b4ec8ac7ccd5d308d2e60e6c65',
    array[$a$    -- 그 매장 방문 횟수 — taam_visit_count 를 부르지 않는다.
    --   그 함수는 호출자 권한을 따로 보므로 여기서 예외가 날 수 있다.
    --   같은 규칙을 그대로 센다 (attended · 취소 제외).
    select count(*) into v_visits
      from public.tickets t2
     where t2.user_id = r.user_id
       and t2.restaurant_id = e.venue_id
       and t2.visit_status = 'attended'
       and coalesce(t2.status, '') not in ('cancelled', 'canceled');$a$],
    array[$b$    -- 그 매장 방문 횟수 — TICKET_HIDE_20261120: 셈 한 곳(_taam_visit_count_raw · 호출자 검사 없음)을 부른다.
    --   공개 대상 방문 조건 · taam_visit_count · 파트너 조회와 같은 수(방문 완료 + 방문 후 반환 + 예약 요청의 방문 완료).
    v_visits := public._taam_visit_count_raw(r.user_id, e.venue_id::text);$b$]);
  raise notice '[ticket_hide] 대관 게스트 시트 taam_kashikiri_import_teams — %', r;
end $pt$;
drop function pg_temp._th_patch(text, text, text[], text[]);

-- ── I. 정책 · 권한 ──────────────────────────────────────────────────────────────

-- 명단: 로그인 세션은 읽기만 — 슈퍼어드민은 전부, 회원은 자기 전용(allow) 줄만(옛 앱이 「내게 열린 전용 회차」를 이것으로 안다).
drop policy if exists "tal select" on public.ticket_access_lists;
drop policy if exists "tal insert" on public.ticket_access_lists;
drop policy if exists "tal delete" on public.ticket_access_lists;
drop policy if exists tal_read_v2 on public.ticket_access_lists;
create policy tal_read_v2 on public.ticket_access_lists
  for select to authenticated
  using (public._taam_uid_is_super() or (user_id = auth.uid() and access_type = 'allow'));
alter table public.ticket_access_lists enable row level security;
revoke all on public.ticket_access_lists from public, anon, authenticated;
grant select (id, ticket_id, user_id, access_type) on public.ticket_access_lists to authenticated;   -- note·added_by·added_at 은 API 로 안 읽힌다
grant all on public.ticket_access_lists to service_role;

-- 이용 제한: 슈퍼어드민만 읽는다(회원은 자기 줄도 못 읽는다 — 사유·누가). 쓰기는 RPC 로만.
drop policy if exists mb_read on public.member_bans;
drop policy if exists mb_write on public.member_bans;
drop policy if exists mb_read_super on public.member_bans;
create policy mb_read_super on public.member_bans
  for select to authenticated
  using (public._taam_uid_is_super());
alter table public.member_bans enable row level security;
revoke all on public.member_bans from public, anon;
revoke insert, update, delete, truncate, references, trigger on public.member_bans from authenticated;
grant select on public.member_bans to authenticated;
grant all on public.member_bans to service_role;

-- 🆕 수정 5차 — 대기 명단(승인 대기 회차): 어느 로그인·비로그인 세션도 못 읽고 못 쓴다(정책 없음). 관리 RPC(정의자)만 다룬다.
--   회원·파트너가 그 회차 id 를 알게 되는 길을 만들지 않는 것이 이 표를 따로 둔 이유다(옛 함수는 ticket_access_lists 만 읽는다).
revoke all on public.ticket_access_staged from public, anon, authenticated;
grant all on public.ticket_access_staged to service_role;

-- 감사 표: 슈퍼어드민만 읽는다. 쓰는 것은 트리거뿐.
drop policy if exists thl_read_super on public.ticket_hide_log;
create policy thl_read_super on public.ticket_hide_log
  for select to authenticated
  using (public._taam_uid_is_super());
revoke all on public.ticket_hide_log from public, anon, authenticated;
grant select on public.ticket_hide_log to authenticated;
grant all on public.ticket_hide_log to service_role;
revoke all on sequence public.ticket_hide_log_id_seq from public, anon, authenticated;

-- 함수 권한 — Supabase 는 새 함수에 anon·authenticated 실행 권한을 기본으로 준다. 전부 명시해서 거둔다.
-- (1) 규칙·도우미·트리거 함수: 어느 로그인 세션도 직접 못 부른다(남의 uid 로 묻는 길). 정의자 함수 안에서만 돈다.
revoke all on function
  public._taam_ticket_visited(text, text, jsonb, text),
  public._taam_visit_count_raw(uuid, text),
  public._taam_visit_tier_raw(uuid, text),
  public._taam_ticket_rule_why(text, uuid, boolean),
  public._taam_ticket_rule(text, uuid, boolean),
  public._taam_ticket_hide_why(text, uuid),
  public._taam_ticket_hidden_for(text, uuid),
  public._taam_th_member_json(uuid),
  public._taam_th_nudge(text),
  public.taam_guard_ticket_seeable(),
  public._taam_th_rounds_blocked(text[], uuid),
  public._taam_th_group_rounds(text[], text),
  public.taam_guard_pkg_group_seeable(),
  public.taam_guard_pkg_topup_seeable(),
  public.taam_ticket_hide_log_fn(),
  public.taam_tp_staged_access_fn(),
  public.taam_ticket_visible(text, uuid),
  public.taam_is_banned(uuid),
  public.taam_can_manage_ticket_as(text, uuid)
from public, anon, authenticated;
grant execute on function
  public._taam_ticket_visited(text, text, jsonb, text),
  public._taam_visit_count_raw(uuid, text),
  public._taam_visit_tier_raw(uuid, text),
  public._taam_ticket_rule_why(text, uuid, boolean),
  public._taam_ticket_rule(text, uuid, boolean),
  public._taam_ticket_hide_why(text, uuid),
  public._taam_ticket_hidden_for(text, uuid),
  public._taam_th_member_json(uuid),
  public._taam_th_nudge(text),
  public._taam_th_rounds_blocked(text[], uuid),
  public._taam_th_group_rounds(text[], text),
  public.taam_ticket_visible(text, uuid),
  public.taam_is_banned(uuid),
  public.taam_can_manage_ticket_as(text, uuid)
to service_role;

-- (2) 회원 RPC: 비로그인도 부를 수 있다(언제나 「없음」)
revoke all on function public.taam_my_hidden_tickets() from public;
grant execute on function public.taam_my_hidden_tickets() to anon, authenticated, service_role;

-- (3) 관리 RPC: 비로그인은 못 부르고, 로그인 세션은 부를 수 있지만 슈퍼어드민이 아니면 FORBIDDEN
revoke all on function
  public.taam_member_ban_set(uuid, text, date),
  public.taam_member_ban_clear(uuid),
  public.taam_member_bans_list(),
  public.taam_ticket_access_set(text, uuid, text, text),
  public.taam_ticket_access_list(text),
  public.taam_ticket_access_counts(text[]),
  public.taam_ticket_audience_stats(text),
  public.taam_member_hidden_tickets(uuid),
  public.taam_ticket_hidden_uids(text[]),
  public.taam_ticket_hidden_check(text, uuid)
from public, anon;
grant execute on function
  public.taam_member_ban_set(uuid, text, date),
  public.taam_member_ban_clear(uuid),
  public.taam_member_bans_list(),
  public.taam_ticket_access_set(text, uuid, text, text),
  public.taam_ticket_access_list(text),
  public.taam_ticket_access_counts(text[]),
  public.taam_ticket_audience_stats(text),
  public.taam_member_hidden_tickets(uuid),
  public.taam_ticket_hidden_uids(text[]),
  public.taam_ticket_hidden_check(text, uuid)
to authenticated, service_role;

-- (4) 전용 명단이 걸린 회차 id 목록 — 비로그인에게는 주지 않는다(옛 앱의 로그인 회원 폴백용으로만 남긴다)
--     🆕 수정 1차: 같은 사실을 회차 하나씩 돌려주던 user_can_see_ticket(비로그인에겐 「전용 명단이 있으면 false」) ·
--     can_manage_ticket_access 도 비로그인에게서 거둔다. 앱·Edge 는 부르지 않는다 — 정의자 함수(인원수)·로그인 세션의 정책식만.
--     방문 횟수·등급(taam_visit_count · taam_visit_tier)도 — 호출자 검사의 NULL 구멍으로 공개 키만으로 남의 방문 기록을 읽었다.
do $acl$
declare r text;
begin
  foreach r in array array['public.ticket_ids_with_allowlist()', 'public.user_can_see_ticket(text)', 'public.can_manage_ticket_access(text)',
                           'public.taam_visit_count(uuid,text)', 'public.taam_visit_tier(uuid,text)'] loop
    if to_regprocedure(r) is not null then
      execute format('revoke all on function %s from public, anon', to_regprocedure(r)::regprocedure);
      execute format('grant execute on function %s to authenticated, service_role', to_regprocedure(r)::regprocedure);
    end if;
  end loop;
end $acl$;

-- ── J. 확인 (한 표) — ❌ 가 한 줄도 없어야 정상 · ⚠ 는 알림(설치는 된 것) · 건수만(이름·번호 없음) ──────────
with fn_rule(sig) as (values
    ('public._taam_ticket_visited(text,text,jsonb,text)'), ('public._taam_visit_count_raw(uuid,text)'),
    ('public._taam_visit_tier_raw(uuid,text)'), ('public._taam_ticket_rule_why(text,uuid,boolean)'), ('public._taam_ticket_rule(text,uuid,boolean)'),
    ('public._taam_ticket_hide_why(text,uuid)'), ('public._taam_ticket_hidden_for(text,uuid)')),
fn_closed(sig) as (values
    ('public._taam_ticket_visited(text,text,jsonb,text)'), ('public._taam_visit_count_raw(uuid,text)'),
    ('public._taam_visit_tier_raw(uuid,text)'), ('public._taam_ticket_rule_why(text,uuid,boolean)'), ('public._taam_ticket_rule(text,uuid,boolean)'),
    ('public._taam_ticket_hide_why(text,uuid)'), ('public._taam_ticket_hidden_for(text,uuid)'),
    ('public._taam_th_member_json(uuid)'), ('public._taam_th_nudge(text)'),
    ('public.taam_ticket_visible(text,uuid)'), ('public.taam_is_banned(uuid)'), ('public.taam_can_manage_ticket_as(text,uuid)'),
    ('public.taam_guard_ticket_seeable()'), ('public.taam_ticket_hide_log_fn()'),
    ('public._taam_th_rounds_blocked(text[],uuid)'), ('public._taam_th_group_rounds(text[],text)'),
    ('public.taam_guard_pkg_group_seeable()'), ('public.taam_guard_pkg_topup_seeable()'),
    ('public.taam_tp_staged_access_fn()')),
fn_admin(sig) as (values
    ('public.taam_member_ban_set(uuid,text,date)'), ('public.taam_member_ban_clear(uuid)'), ('public.taam_member_bans_list()'),
    ('public.taam_ticket_access_set(text,uuid,text,text)'), ('public.taam_ticket_access_list(text)'), ('public.taam_ticket_access_counts(text[])'),
    ('public.taam_ticket_audience_stats(text)'), ('public.taam_member_hidden_tickets(uuid)'),
    ('public.taam_ticket_hidden_uids(text[])'), ('public.taam_ticket_hidden_check(text,uuid)')),
bad_rule as (
  select string_agg(f.sig, ', ') as v from fn_rule f
   where not exists (select 1 from pg_proc p where p.oid = to_regprocedure(f.sig) and p.prosecdef
                        and exists (select 1 from unnest(p.proconfig) c where c in ('search_path=public', 'search_path="public"')))),
bad_closed as (
  select string_agg(f.sig, ', ') as v from fn_closed f
   where to_regprocedure(f.sig) is null
      or has_function_privilege('authenticated', to_regprocedure(f.sig), 'execute')
      or has_function_privilege('anon', to_regprocedure(f.sig), 'execute')),
bad_anon as (
  select string_agg(f.sig, ', ') as v from (values ('public.ticket_ids_with_allowlist()'), ('public.user_can_see_ticket(text)'),
      ('public.can_manage_ticket_access(text)'), ('public.taam_visit_count(uuid,text)'), ('public.taam_visit_tier(uuid,text)')) f(sig)
   where to_regprocedure(f.sig) is not null
     and (has_function_privilege('anon', to_regprocedure(f.sig), 'execute')
          or not has_function_privilege('authenticated', to_regprocedure(f.sig), 'execute'))),
bad_admin as (
  select string_agg(f.sig, ', ') as v from fn_admin f
   where to_regprocedure(f.sig) is null
      or has_function_privilege('anon', to_regprocedure(f.sig), 'execute')
      or not has_function_privilege('authenticated', to_regprocedure(f.sig), 'execute')),
pol as (
  select c.relname::text as t, coalesce(string_agg(p.polname::text, ',' order by p.polname), '') as names
    from pg_class c left join pg_policy p on p.polrelid = c.oid
   where c.oid in ('public.ticket_access_lists'::regclass, 'public.member_bans'::regclass, 'public.ticket_hide_log'::regclass)
   group by c.relname),
trg as (
  select t.tgname::text as n, t.tgenabled::text as en, t.tgtype
    from pg_trigger t where not t.tgisinternal and t.tgname in
      ('trg_taam_guard_ticket_seeable', 'trg_taam_member_bans_log', 'trg_taam_tal_log', 'trg_taam_tp_audience_log'))
select '① 규칙 함수 7개(보안 정의자 · search_path=public)' as what,
       case when (select v from bad_rule) is null then '✅' else '❌ ' || (select v from bad_rule) end as result
union all
select '② taam_ticket_visible = 규칙의 포장(등급 단계 포함)',
       case when exists (select 1 from pg_proc where oid = to_regprocedure('public.taam_ticket_visible(text,uuid)') and prosrc like '%_taam_ticket_rule(%')
            then '✅'
            else '⚠ 모르는 판이라 손대지 않음(md5 ' || coalesce((select md5(prosrc) from pg_proc where oid = to_regprocedure('public.taam_ticket_visible(text,uuid)')), '없음')
                 || ') — 취소표·인원수는 그 본문 그대로 · 숨김·구매 가드는 새 규칙으로 동작' end
union all
select '③ 구매 가드 trg_taam_guard_ticket_seeable (tickets BEFORE INSERT OR UPDATE OF status · 켜짐 · …round_open < 이름 < …tier)',
       case when exists (select 1 from pg_trigger t
                          where t.tgname = 'trg_taam_guard_ticket_seeable' and t.tgrelid = 'public.tickets'::regclass and not t.tgisinternal
                            and t.tgenabled = 'O' and (t.tgtype & 1) <> 0 and (t.tgtype & 2) <> 0 and (t.tgtype & 4) <> 0
                            and (t.tgtype & 8) = 0 and (t.tgtype & 16) <> 0
                            and t.tgattr::text = (select a.attnum::text from pg_attribute a where a.attrelid = 'public.tickets'::regclass and a.attname = 'status')
                            and t.tgfoid = to_regprocedure('public.taam_guard_ticket_seeable()'))
             and 'trg_taam_guard_ticket_round_open' < 'trg_taam_guard_ticket_seeable' collate "C"
             and 'trg_taam_guard_ticket_seeable' < 'trg_taam_guard_ticket_tier' collate "C"
            then '✅' else '❌' end
union all
select '③-b 패키지 입구 가드 — 묶음 등록(ticket_package_orders BEFORE INSERT) · 카드 주문(payment_orders BEFORE INSERT · package_topup) · 켜짐 (수정 2차)',
       case when exists (select 1 from pg_trigger t
                          where t.tgname = 'trg_taam_guard_pkg_group_seeable' and t.tgrelid = 'public.ticket_package_orders'::regclass and not t.tgisinternal
                            and t.tgenabled = 'O' and (t.tgtype & 1) <> 0 and (t.tgtype & 2) <> 0 and (t.tgtype & 4) <> 0
                            and t.tgfoid = to_regprocedure('public.taam_guard_pkg_group_seeable()'))
             and exists (select 1 from pg_trigger t
                          where t.tgname = 'trg_taam_guard_pkg_topup_seeable' and t.tgrelid = 'public.payment_orders'::regclass and not t.tgisinternal
                            and t.tgenabled = 'O' and (t.tgtype & 1) <> 0 and (t.tgtype & 2) <> 0 and (t.tgtype & 4) <> 0
                            and t.tgfoid = to_regprocedure('public.taam_guard_pkg_topup_seeable()'))
            then '✅' else '❌' end
union all
select '④-a 규칙·도우미·트리거 함수 · taam_ticket_visible · taam_is_banned · taam_can_manage_ticket_as — 로그인·비로그인 세션은 직접 실행 불가',
       case when (select v from bad_closed) is null then '✅' else '❌ ' || (select v from bad_closed) end
union all
select '④-b 관리 RPC 10개 — 비로그인 실행 불가 · 로그인 세션 실행 가능(안에서 슈퍼어드민 검사)',
       case when (select v from bad_admin) is null then '✅' else '❌ ' || (select v from bad_admin) end
union all
select '④-c 회원 RPC taam_my_hidden_tickets — 비로그인·로그인 실행 가능',
       case when to_regprocedure('public.taam_my_hidden_tickets()') is not null
             and has_function_privilege('anon', 'public.taam_my_hidden_tickets()', 'execute')
             and has_function_privilege('authenticated', 'public.taam_my_hidden_tickets()', 'execute') then '✅' else '❌' end
union all
select '④-d ticket_ids_with_allowlist · user_can_see_ticket · can_manage_ticket_access · taam_visit_count · taam_visit_tier — 비로그인 불가 · 로그인 가능',
       case when to_regprocedure('public.ticket_ids_with_allowlist()') is null then '⚠ ticket_ids_with_allowlist 없음(옛 앱 폴백이 쓰던 것)'
            when (select v from bad_anon) is null then '✅' else '❌ ' || (select v from bad_anon) end
union all
select '⑤ 정책 — ticket_access_lists: tal_read_v2 하나 · member_bans: mb_read_super 하나 · ticket_hide_log: thl_read_super 하나 (RLS 켬)',
       case when (select names from pol where t = 'ticket_access_lists') = 'tal_read_v2'
             and (select names from pol where t = 'member_bans') = 'mb_read_super'
             and (select names from pol where t = 'ticket_hide_log') = 'thl_read_super'
             and (select bool_and(c.relrowsecurity) from pg_class c
                   where c.oid in ('public.ticket_access_lists'::regclass, 'public.member_bans'::regclass, 'public.ticket_hide_log'::regclass))
            then '✅'
            else '❌ ' || (select string_agg(t || '=[' || names || ']', ' ') from pol) end
union all
select '⑥ 표 권한 — 비로그인은 세 표 전부 불가 · 로그인 세션은 쓰기 불가 · 명단의 note 칸은 못 읽고 ticket_id 칸은 읽음',
       case when not exists (
                 select 1 from (values ('public.ticket_access_lists'), ('public.member_bans'), ('public.ticket_hide_log')) t(n),
                               (values ('select'), ('insert'), ('update'), ('delete'), ('truncate')) pr(p)
                  where has_table_privilege('anon', t.n, pr.p))
             and not has_any_column_privilege('anon', 'public.ticket_access_lists', 'select')
             and not exists (
                 select 1 from (values ('public.ticket_access_lists'), ('public.member_bans'), ('public.ticket_hide_log')) t(n),
                               (values ('insert'), ('update'), ('delete'), ('truncate')) pr(p)
                  where has_table_privilege('authenticated', t.n, pr.p))
             and not has_any_column_privilege('authenticated', 'public.ticket_access_lists', 'insert')
             and not has_any_column_privilege('authenticated', 'public.ticket_access_lists', 'update')
             and not has_any_column_privilege('authenticated', 'public.member_bans', 'insert')
             and not has_any_column_privilege('authenticated', 'public.member_bans', 'update')
             and not has_column_privilege('authenticated', 'public.ticket_access_lists', 'note', 'select')
             and not has_column_privilege('authenticated', 'public.ticket_access_lists', 'added_by', 'select')
             and has_column_privilege('authenticated', 'public.ticket_access_lists', 'ticket_id', 'select')
             and has_column_privilege('authenticated', 'public.ticket_access_lists', 'access_type', 'select')
             and has_table_privilege('authenticated', 'public.member_bans', 'select')
            then '✅' else '❌' end
union all
select '⑦ 명단 note 칸 · 감사 표 ticket_hide_log · 기록 트리거 셋(켜짐)',
       case when exists (select 1 from information_schema.columns
                          where table_schema = 'public' and table_name = 'ticket_access_lists' and column_name = 'note')
             and to_regclass('public.ticket_hide_log') is not null
             and (select count(*) from trg where n in ('trg_taam_member_bans_log', 'trg_taam_tal_log', 'trg_taam_tp_audience_log') and en = 'O') = 3
            then '✅' else '❌' end
union all
select '⑧ 재구매 해제 알림 대상에서 숨긴 회원 제외(taam_repurchase_release_targets)',
       case when exists (select 1 from pg_proc where oid = to_regprocedure('public.taam_repurchase_release_targets(text)') and prosrc like '%TICKET_HIDE_20261120%')
            then '✅'
            when to_regprocedure('public.taam_repurchase_release_targets(text)') is null then '⚠ 함수 없음 — 건너뜀'
            else '⚠ 모르는 판이라 손대지 않음(md5 ' || (select md5(prosrc) from pg_proc where oid = to_regprocedure('public.taam_repurchase_release_targets(text)'))
                 || ') — 재구매 해제 알림은 숨긴 회원에게도 갈 수 있다' end
union all
select '⑨ 방문 판정 — taam_visit_count 가 셈 한 곳(_taam_visit_count_raw · 방문 후 반환 포함)을 부르고 taam_visit_tier 문턱은 _taam_visit_tier_raw 를 옮겨 온 판',
       case when coalesce((select prosrc from pg_proc where oid = to_regprocedure('public.taam_visit_count(uuid,text)')), '') like '%_taam_visit_count_raw(%'
             and (select md5(prosrc) from pg_proc where oid = to_regprocedure('public.taam_visit_tier(uuid,text)')) = 'e0fc20e39dbf392b2fc5c91301435beb'
            then '✅'
            when coalesce((select prosrc from pg_proc where oid = to_regprocedure('public.taam_visit_count(uuid,text)')), '') not like '%_taam_visit_count_raw(%'
            then '⚠ taam_visit_count 가 모르는 판이라 손대지 않음 — 공개 대상 조건만 방문 후 반환을 센다(라이브 방문 횟수와 다를 수 있다)'
            else '⚠ 방문 등급 문턱 원본(taam_visit_tier)이 바뀌었다 — _taam_visit_tier_raw 를 맞출 것' end
union all
select '⑩ 자체 점검 — 이 세션(서버)의 taam_my_hidden_tickets() 는 「없음」',
       case when public.taam_my_hidden_tickets() = jsonb_build_object('v', 1, 'all', false, 'ids', '[]'::jsonb) then '✅' else '❌' end
union all
select '⑪ 의존 함수 본문(정보) — taam_is_banned · taam_can_manage_ticket_as 가 이 파일을 쓸 때의 판',
       case when (select md5(prosrc) from pg_proc where oid = to_regprocedure('public.taam_is_banned(uuid)')) = 'bf97307cc81a0adb1ac66d98e6e105a1'
             and (select md5(prosrc) from pg_proc where oid = to_regprocedure('public.taam_can_manage_ticket_as(text,uuid)')) = '32d0620ad75d39d018350e4332c396a5'
            then '✅' else '⚠ 본문이 바뀌었다 — 규칙의 「관리자」·「이용 제한」 판정이 그 본문을 따른다(확인)' end
union all
select '⑰ 파트너 「예약 · 회원 조회」 방문 수 = 같은 셈(taam_partner_member · _taam_pt_row · taam_partner_reservations)',
       case when (select count(*) from pg_proc p
                   where p.oid in (to_regprocedure('public.taam_partner_member(text,uuid)'), to_regprocedure('public._taam_pt_row(public.tickets,text)'),
                                   to_regprocedure('public.taam_partner_reservations(text,date,date,text,text)'))
                     and p.prosrc like '%TICKET_HIDE_20261120%') = 3
            then '✅'
            else '⚠ 아는 판이 아니라 손대지 않은 것이 있다 — 그 화면의 방문 수는 종전 셈(방문 후 반환 = 취소): '
                 || coalesce((select string_agg(x.n, ', ') from (values ('taam_partner_member', 'public.taam_partner_member(text,uuid)'),
                                ('_taam_pt_row', 'public._taam_pt_row(public.tickets,text)'),
                                ('taam_partner_reservations', 'public.taam_partner_reservations(text,date,date,text,text)')) x(n, sig)
                              where not exists (select 1 from pg_proc p where p.oid = to_regprocedure(x.sig) and p.prosrc like '%TICKET_HIDE_20261120%')), '') end
union all
select '⑱ 대관 게스트 시트 방문 횟수 = 같은 셈(taam_kashikiri_import_teams · 수정 2차)',
       case when to_regprocedure('public.taam_kashikiri_import_teams(uuid)') is null then '⚠ 함수 없음 — 건너뜀'
            when (select prosrc from pg_proc where oid = to_regprocedure('public.taam_kashikiri_import_teams(uuid)')) like '%TICKET_HIDE_20261120%' then '✅'
            else '⚠ 모르는 판이라 손대지 않음(md5 ' || (select md5(prosrc) from pg_proc where oid = to_regprocedure('public.taam_kashikiri_import_teams(uuid)'))
                 || ') — 게스트 시트의 방문 횟수는 종전 셈(방문 후 반환 = 初訪問)' end
union all
select '⑫ 차단 줄 수(정보)', (select count(*)::text from public.ticket_access_lists where access_type = 'block')
union all
select '⑬ 전용 줄 수(정보)', (select count(*)::text from public.ticket_access_lists where access_type = 'allow')
union all
select '⑭ 활성 이용 제한 수(정보)',
       (select count(*)::text from public.member_bans where until is null or until >= (now() at time zone 'Asia/Seoul')::date)
union all
select '⑮ 공개 대상 조건이 걸린 회차 수(정보)', (select count(*)::text from public.ticket_products where audience->>'mode' = 'conditions')
union all
select '⑯ 살아 있는 패키지 수(정보)', (select count(*)::text from public.ticket_packages where status = 'active')
union all
select '⑲ 승인 대기 회차에 걸린 명단 표의 줄 수(정보 · 0 이어야: 있으면 옛 함수 ticket_ids_with_allowlist 로 미승인 회차 id 가 로그인 회원에게 보인다 — 이 파일이 대기 명단으로 옮긴다)',
       (select case when count(*) = 0 then '0'
                    else '⚠ ' || count(*) || '줄 — 그 회차를 승인하거나 명단을 빼세요(taam_ticket_access_set … ''none'')' end
          from public.ticket_access_lists l join public.ticket_products tp on tp.id = l.ticket_id
         where lower(coalesce(tp.status, '')) = 'pending')
union all
select '⑳ 대기 명단(승인 대기 회차의 명단 · 수정 5차) — 표 · RLS 켬 · 정책 없음 · 로그인·비로그인 권한 없음 · 승인 때 옮기는 트리거·지울 때 지우는 트리거·기록 트리거(켜짐)',
       case when to_regclass('public.ticket_access_staged') is not null
             and (select c.relrowsecurity from pg_class c where c.oid = 'public.ticket_access_staged'::regclass)
             and not exists (select 1 from pg_policy where polrelid = 'public.ticket_access_staged'::regclass)
             and not exists (select 1 from (values ('anon'), ('authenticated')) r(n), (values ('select'), ('insert'), ('update'), ('delete'), ('truncate')) pr(p)
                              where has_table_privilege(r.n, 'public.ticket_access_staged', pr.p))
             and (select count(*) from pg_trigger t
                   where not t.tgisinternal and t.tgenabled = 'O'
                     and ((t.tgname = 'trg_taam_tp_staged_access' and t.tgrelid = 'public.ticket_products'::regclass and (t.tgtype & 16) <> 0 and (t.tgtype & 2) = 0)
                       or (t.tgname = 'trg_taam_tp_staged_access_del' and t.tgrelid = 'public.ticket_products'::regclass and (t.tgtype & 8) <> 0 and (t.tgtype & 2) = 0)
                       or (t.tgname = 'trg_taam_tas_log' and t.tgrelid = 'public.ticket_access_staged'::regclass))) = 3
            then '✅' else '❌' end
union all
select '㉑ 대기 명단 줄 수(정보 · 게시 승인 때 명단으로 옮겨진다)', (select count(*)::text from public.ticket_access_staged);
