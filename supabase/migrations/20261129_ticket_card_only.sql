-- ════════════════════════════════════════════════════════════════════
-- 2026-11-29 선납 카드 결제 티켓 — 예치금을 쓰지 않고 카드로만
--
-- 운영 요청: 「티켓 업로드 때 체크박스 하나 — 체크된 티켓은 예치금 사용 못 하고 바로 카드 결제로.
--            기존 티켓도 티켓 리스트 → 수정에서 체크하면 카드 결제만」.
--
--   ① ticket_products.card_only (기본 false) — 업로드·수정 폼의 「결제 방식 · 선납 카드 결제 티켓」 스위치
--   ② trg_taam_guard_ledger_card_only (deposit_transactions BEFORE INSERT)
--      card_only 회차의 **회원 구매**(ticket_purchase · 음수 · 초대·패키지 아님)를 예치금으로 내는 원장 줄을 거절한다
--      → taam_purchase_confirm_deposit(예치금 전액 확정)은 통째로 롤백 · toss-confirm 의 예치금 차감은 실패 → 카드 자동 취소(deposit_short)
--      회차는 원장 metadata.ticket_id 먼저, 없으면 같은 구매 id 의 좌석 행으로 찾는다.
--      예외: 초대(invite_id · INV-) · 패키지(package_order) · 운영 행(KSK-·LINK-·MAN-·INVH-) — 어드민 판단 채널이다.
--      SQL Editor 우회: set local taam.card_only_bypass = '1'
--   ③ 카드 주문 금액은 Edge toss-order 가 card_only 면 잔액을 0 으로 보고 전액을 카드로 청구한다(deposit_used 0).
--
--   이미 예치금으로 산 티켓·환불·인원 줄임(양수 줄)은 건드리지 않는다 — 새로 빠지는 예치금만 막는다.
-- ════════════════════════════════════════════════════════════════════

alter table public.ticket_products add column if not exists card_only boolean not null default false;

create or replace function public.taam_guard_ledger_card_only()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_md  jsonb := coalesce(new.metadata, '{}'::jsonb);
  v_pid text;
  v_tid text;
  v_co  boolean := false;
begin
  if coalesce(new.change_type, '') <> 'ticket_purchase' or coalesce(new.amount, 0) >= 0 then return new; end if;
  if coalesce(current_setting('taam.card_only_bypass', true), '') = '1' then return new; end if;
  if v_md ? 'invite_id' or v_md ? 'package_order' then return new; end if;   -- 초대 · 패키지 결제
  v_pid := nullif(btrim(coalesce(v_md->>'purchase_id', '')), '');
  if v_pid is not null and v_pid ~ '^(INV|INVH|KSK|LINK|MAN)-' then return new; end if;   -- 초대·운영 행
  v_tid := nullif(btrim(coalesce(v_md->>'ticket_id', '')), '');

  if v_tid is not null then
    select coalesce(tp.card_only, false) into v_co from public.ticket_products tp where tp.id::text = v_tid;
  end if;
  if not coalesce(v_co, false) and v_pid is not null then
    select true into v_co
      from public.tickets t
      join public.ticket_products tp on tp.id::text = t.ticket_product_id::text
     where t.purchase_id = v_pid
       and coalesce(tp.card_only, false)
       and not (coalesce(t.extra_data, '{}'::jsonb) ? 'pkg')
     limit 1;
  end if;

  if coalesce(v_co, false) then
    raise exception 'CARD_ONLY_TICKET: 이 티켓은 카드로만 결제할 수 있습니다 — 예치금을 사용할 수 없습니다'
      using errcode = 'P0001';
  end if;
  return new;
end;
$fn$;

revoke all on function public.taam_guard_ledger_card_only() from public, anon, authenticated;

drop trigger if exists trg_taam_guard_ledger_card_only on public.deposit_transactions;
create trigger trg_taam_guard_ledger_card_only
  before insert on public.deposit_transactions
  for each row execute function public.taam_guard_ledger_card_only();

-- ── 확인 (한 표) — ❌ 가 한 줄도 없어야 정상 ──
select '① ticket_products.card_only 컬럼' as what,
       case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'ticket_products' and column_name = 'card_only')
            then '✅' else '❌' end as result
union all
select '② 가드 trg_taam_guard_ledger_card_only 켜짐',
       case when exists (select 1 from pg_trigger where tgname = 'trg_taam_guard_ledger_card_only' and tgrelid = 'public.deposit_transactions'::regclass and tgenabled = 'O')
            then '✅' else '❌' end
union all
select '③ 카드 전용 회차 수(정보)',
       (select count(*)::text from public.ticket_products where card_only);
