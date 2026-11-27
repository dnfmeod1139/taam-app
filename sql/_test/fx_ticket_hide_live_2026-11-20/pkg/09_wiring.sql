-- t_ticket_hide.sh D-5(수정 2차 · 패키지 카드) 전용 덧 — 라이브 모양의 tickets 트리거 연결(2026-11-20 pg_trigger 이름·이벤트 그대로) ·
--   패키지 확정이 쓰는 칸 · 금액 대역. 이 폴더(pkg/)는 기본 픽스처에 안 들어간다 — D-5 가 따로 만든 DB 에만 올린다.
alter table public.profiles add column if not exists single_device_exempt boolean not null default false;
alter table public.deposit_transactions add column if not exists deposit_type text, add column if not exists balance_after bigint,
  add column if not exists description text;
alter table public.ticket_products add column if not exists agency_fee int;
-- 대역(라이브 원문 아님): 회차 정가 × 인원 — 1인 1,000,000
create or replace function public.taam_ticket_price_krw(p_ticket_id text, p_pax int) returns bigint language sql stable as
$$ select 1000000::bigint * greatest(coalesce(p_pax, 1), 1) $$;

create trigger trg_taam_guard_invite_owner before insert or update of status, user_id on public.tickets
  for each row execute function public.taam_guard_invite_owner();
create trigger trg_taam_guard_invite_paid_seat before insert or update of status on public.tickets
  for each row execute function public.taam_guard_invite_paid_seat();
create trigger trg_taam_guard_ticket_package before insert or update of status, party_size, ticket_product_id on public.tickets
  for each row execute function public.taam_guard_ticket_package();
create trigger trg_taam_guard_ticket_payfacts before update on public.tickets
  for each row execute function public.taam_guard_ticket_payfacts();
create trigger trg_taam_guard_ticket_row before update on public.tickets
  for each row execute function public.taam_guard_ticket_row();
create trigger trg_taam_repurchase_guard before insert on public.tickets
  for each row execute function public.taam_guard_repurchase();
-- 라이브 함수 권한: 묶음 등록·예치금 확정은 회원이 부른다 · 주문·카드 확정은 서버(service_role)
grant execute on function public.taam_purchase_confirm_deposit(text, bigint, text, text) to authenticated;
grant execute on function public.taam_package_start(text, int, text[], bigint), public.taam_package_confirm_deposit(text, bigint) to authenticated;
revoke all on function public.taam_package_order_prepare(text, uuid), public.taam_package_confirm_card(text) from public, anon, authenticated;
grant execute on function public.taam_package_order_prepare(text, uuid), public.taam_package_confirm_card(text) to service_role;
