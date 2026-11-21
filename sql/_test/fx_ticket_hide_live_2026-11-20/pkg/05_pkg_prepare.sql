-- 저장소 supabase/migrations/20261029_ticket_package.sql 에서 뽑은 본문 — md5(prosrc) b2653a875fb4fb8ea8d8fdc4adc017eb = 라이브(2026-11-21 읽기 전용 대조)
create or replace function public.taam_package_order_prepare(p_group text, p_uid uuid)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  o public.ticket_package_orders%rowtype; v_title text; r record; v_total bigint := 0; v_n int := 0;
  v_mem bigint; v_gen bigint; v_dep bigint; v_card bigint; v_oid text;
begin
  if not public._taam_pkg_server_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  select * into o from public.ticket_package_orders where id = p_group for update;
  if not found or o.user_id is distinct from p_uid then raise exception 'GROUP_NOT_FOUND' using errcode = 'P0002'; end if;
  if o.status <> 'hold' then raise exception 'GROUP_CLOSED: 결제를 이어갈 수 없는 주문입니다 (상태 %)', o.status using errcode = 'P0002'; end if;
  -- 주문 만들기마다 좌석 시간을 다시 재므로 끝없이 붙들 수 없게 — 묶음은 20분까지 · 회원마다 시간당 30번(적대 리뷰)
  if o.created_at < now() - interval '20 minutes' then raise exception 'HOLD_GONE: 좌석 확보 시간이 지났습니다' using errcode = 'P0002'; end if;
  if to_regprocedure('public.taam_rate_hit(text, integer, interval)') is not null then   -- 함수가 없는 DB 에서 식을 통째로 못 읽지 않게 따로
    if not public.taam_rate_hit('pkg_prepare:' || p_uid::text, 30, interval '1 hour') then
      raise exception 'RATE_LIMITED: 잠시 뒤 다시 시도해 주세요' using errcode = '42501';
    end if;
  end if;
  select title into v_title from public.ticket_packages where id = o.package_id and status = 'active';
  if not found then raise exception 'PACKAGE_NOT_ACTIVE' using errcode = 'P0002'; end if;
  for r in select * from public._taam_pkg_rows(p_group) loop
    v_n := v_n + 1;
    if r.status <> 'hold' or r.user_id is distinct from p_uid then raise exception 'HOLD_GONE: 좌석 확보가 만료되었습니다' using errcode = 'P0002'; end if;
    if r.price is null or r.price <= 0 then raise exception 'PRICE_NOT_SET' using errcode = '22023'; end if;
    if public._taam_pkg_round_closed(r.ticket_product_id::text) then   -- 결제 사이 어드민이 손으로 잠갔다(앱 밖 판매) — 카드 확정이면 Edge 가 취소
      raise exception 'ROUND_CLOSED: 지금 판매하지 않는 일정이 있습니다' using errcode = '22023';
    end if;
    v_total := v_total + r.price;
  end loop;
  if v_n <> coalesce(array_length(o.purchase_ids, 1), 0) then raise exception 'HOLD_GONE' using errcode = 'P0002'; end if;
  select coalesce(membership_deposit_balance, 0), coalesce(general_deposit_balance, 0) into v_mem, v_gen from public.profiles where id = p_uid;
  v_dep := least(coalesce(v_mem, 0) + coalesce(v_gen, 0), v_total);
  v_card := v_total - v_dep;
  if v_card <= 0 then return jsonb_build_object('ok', true, 'need_payment', false, 'total', v_total); end if;
  if v_card < 100 then   -- 토스 최소 금액 — 예치금을 그만큼 덜 쓴다
    v_card := least(100, v_total); v_dep := v_total - v_card;
  end if;
  v_oid := 'taampkg_' || (extract(epoch from clock_timestamp()) * 1000)::bigint || '_' || (floor(random() * 100000))::int;
  -- 결과를 모르는(unknown:) 옛 주문이 있으면 새로 긁지 않는다 — 덮어 닫으면(superseded) 늦게 완료된 그 청구를 정리 크론이 못 본다(3차 검증)
  if exists (select 1 from public.payment_orders where purpose = 'package_topup' and status = 'pending' and user_id = p_uid
                and metadata->>'group_id' = p_group and coalesce(fail_reason, '') like 'unknown:%') then
    raise exception 'PAYMENT_PENDING: 앞 카드 결제를 확인하는 중입니다 — 잠시 뒤 다시 시도해 주세요' using errcode = '22023';
  end if;
  -- 같은 묶음의 결제 안 된 옛 주문은 닫는다(카드창을 두 번 열어 두 번 결제되지 않게 — 늦게 돌아온 옛 승인은 확정에서 거절되고 Edge 가 취소한다)
  update public.payment_orders set status = 'failed', fail_reason = 'superseded'
   where purpose = 'package_topup' and status = 'pending' and user_id = p_uid and metadata->>'group_id' = p_group;
  insert into public.payment_orders(order_id, user_id, purpose, amount, currency, settle_krw, status, metadata)
  values (v_oid, p_uid, 'package_topup', v_card, 'KRW', v_card, 'pending',
          jsonb_build_object('group_id', p_group, 'package_id', o.package_id, 'title', v_title, 'pax', o.pax, 'total', v_total,
                             'deposit_used', v_dep, 'balance_at_order', coalesce(v_mem, 0) + coalesce(v_gen, 0),
                             'purchase_ids', to_jsonb(o.purchase_ids)));
  update public.ticket_package_orders set order_id = v_oid, expires_at = greatest(expires_at, now() + interval '15 minutes'), updated_at = now() where id = p_group;
  -- 카드창 왕복 동안 좌석을 붙든다 — 5분 만료(created_at 기준)를 지금부터 다시
  update public.tickets set created_at = now() where purchase_id = any(o.purchase_ids) and status = 'hold';
  return jsonb_build_object('ok', true, 'need_payment', true, 'order_id', v_oid, 'amount', v_card, 'total', v_total, 'deposit_used', v_dep,
                            'title', v_title);
end $$;
