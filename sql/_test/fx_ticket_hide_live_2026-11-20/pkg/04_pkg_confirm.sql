-- 저장소 supabase/migrations/20261029_ticket_package.sql 에서 뽑은 본문 — md5(prosrc) 9724918c2178943a9773cbbdb2953413 = 라이브(2026-11-21 읽기 전용 대조)
create or replace function public._taam_pkg_confirm(p_group text, p_uid uuid, p_expect bigint, p_dep_want bigint, p_order text, p_card bigint)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  o public.ticket_package_orders%rowtype; v_title text; v_rows jsonb := '[]'::jsonb; r record;
  v_total bigint := 0; v_n int := 0; v_live int := 0; v_mem bigint; v_gen bigint; v_rm bigint; v_rg bigint;
  v_dep_left bigint; v_dep bigint; v_m bigint; v_g bigint; v_card bigint; v_after bigint; v_i int := 0;
begin
  select * into o from public.ticket_package_orders where id = p_group for update;
  if not found then raise exception 'GROUP_NOT_FOUND' using errcode = 'P0002'; end if;
  if o.user_id is distinct from p_uid then raise exception '내 예약이 아닙니다' using errcode = '42501'; end if;
  if o.status = 'paid' then
    -- 같은 결제로 다시 부른 것만 「이미」 — 다른 길(예치금 · 다른 주문)로 이미 낸 묶음에 늦게 온 카드 승인은 거절(Edge 가 그 카드를 취소한다)
    if (p_order is null and o.card_paid = 0) or (p_order is not null and o.order_id = p_order and o.card_paid > 0) then
      return jsonb_build_object('ok', true, 'already', true, 'group_id', o.id, 'total', o.total);
    end if;
    raise exception 'ORDER_SUPERSEDED: 이미 다른 결제로 확정된 패키지입니다' using errcode = 'P0002';
  end if;
  if o.status <> 'hold' then raise exception 'GROUP_CLOSED: 결제를 이어갈 수 없는 주문입니다 (상태 %)', o.status using errcode = 'P0002'; end if;
  select title into v_title from public.ticket_packages where id = o.package_id and status = 'active';
  if not found then raise exception 'PACKAGE_NOT_ACTIVE: 판매가 끝난 패키지입니다' using errcode = 'P0002'; end if;
  if (select count(*) from public.ticket_package_rounds pr where pr.package_id = o.package_id) <> coalesce(array_length(o.purchase_ids, 1), 0) then
    raise exception 'PACKAGE_CHANGED: 패키지 구성이 바뀌었습니다' using errcode = 'P0002';
  end if;
  perform 1 from public.tickets t where t.purchase_id = any(o.purchase_ids) order by t.purchase_id for update;
  for r in select * from public._taam_pkg_rows(p_group) loop
    v_n := v_n + 1;
    if r.status <> 'hold' then raise exception 'HOLD_GONE: 좌석 확보가 만료되었습니다 — 다시 시도해 주세요' using errcode = 'P0002'; end if;
    if r.user_id is distinct from p_uid or r.party_size <> o.pax then raise exception 'HOLDS_MISMATCH' using errcode = '22023'; end if;
    if not exists (select 1 from public.ticket_package_rounds pr where pr.package_id = o.package_id and pr.ticket_product_id = r.ticket_product_id) then
      raise exception 'PACKAGE_CHANGED: 패키지 구성이 바뀌었습니다' using errcode = 'P0002';
    end if;
    if r.price is null or r.price <= 0 then raise exception 'PRICE_NOT_SET' using errcode = '22023'; end if;
    if public._taam_pkg_round_closed(r.ticket_product_id::text) then   -- 결제 사이 어드민이 손으로 잠갔다(앱 밖 판매) — 카드 확정이면 Edge 가 취소
      raise exception 'ROUND_CLOSED: 지금 판매하지 않는 일정이 있습니다' using errcode = '22023';
    end if;
    v_total := v_total + r.price;
  end loop;
  if v_n <> coalesce(array_length(o.purchase_ids, 1), 0) then raise exception 'HOLD_GONE: 좌석 확보를 찾지 못했습니다' using errcode = 'P0002'; end if;
  if p_expect is not null and p_expect <> v_total then
    raise exception 'PRICE_CHANGED: 금액이 바뀌었습니다 (화면 %원 · 현재 %원)', p_expect, v_total using errcode = '22023';
  end if;
  if coalesce(p_dep_want, 0) + coalesce(p_card, 0) <> v_total then
    raise exception 'PRICE_CHANGED: 결제 금액이 맞지 않습니다 (예치금 % + 카드 % ≠ %)', coalesce(p_dep_want, 0), coalesce(p_card, 0), v_total using errcode = '22023';
  end if;

  select coalesce(membership_deposit_balance, 0), coalesce(general_deposit_balance, 0) into v_mem, v_gen
    from public.profiles where id = p_uid for update;
  if not found then raise exception '회원 정보를 찾을 수 없습니다' using errcode = 'P0002'; end if;
  if v_mem + v_gen < coalesce(p_dep_want, 0) then
    raise exception 'INSUFFICIENT_DEPOSIT: 예치금이 부족합니다 (잔액 %원 · 필요 %원)', v_mem + v_gen, p_dep_want using errcode = '22023';
  end if;
  v_rm := least(v_mem, coalesce(p_dep_want, 0)); v_rg := coalesce(p_dep_want, 0) - v_rm;   -- 멤버십 먼저
  update public.profiles set membership_deposit_balance = v_mem - v_rm, general_deposit_balance = v_gen - v_rg where id = p_uid;
  v_after := (v_mem + v_gen) - coalesce(p_dep_want, 0);

  perform set_config('taam.pkg_confirm', p_group, true);
  v_dep_left := coalesce(p_dep_want, 0);
  for r in select * from public._taam_pkg_rows(p_group) loop
    v_i := v_i + 1;
    v_dep := least(r.price, v_dep_left); v_dep_left := v_dep_left - v_dep;
    v_m := least(v_dep, v_rm); v_rm := v_rm - v_m; v_g := v_dep - v_m; v_rg := v_rg - v_g;
    v_card := r.price - v_dep;
    if v_m > 0 then
      insert into public.deposit_transactions(user_id, deposit_type, change_type, amount, balance_after, description, metadata)
      values (p_uid, 'membership', 'ticket_purchase', -v_m, v_after,
              coalesce(r.rest_name, '티켓') || ' 패키지 「' || v_title || '」 ' || o.pax || '인 (멤버십 예치금)',
              jsonb_build_object('purchase_id', r.purchase_id, 'ticket_id', r.ticket_product_id, 'restaurant_id', r.rest_id, 'restaurant_name', r.rest_name,
                                 'party_size', o.pax, 'payment_method', case when p_order is null then 'deposit_only' else 'card+deposit' end,
                                 'portion', 'membership', 'server_confirmed', true, 'package_id', o.package_id, 'package_order', p_group, 'order_id', p_order));
    end if;
    if v_g > 0 then
      insert into public.deposit_transactions(user_id, deposit_type, change_type, amount, balance_after, description, metadata)
      values (p_uid, 'general', 'ticket_purchase', -v_g, v_after,
              coalesce(r.rest_name, '티켓') || ' 패키지 「' || v_title || '」 ' || o.pax || '인 (일반 예치금)',
              jsonb_build_object('purchase_id', r.purchase_id, 'ticket_id', r.ticket_product_id, 'restaurant_id', r.rest_id, 'restaurant_name', r.rest_name,
                                 'party_size', o.pax, 'payment_method', case when p_order is null then 'deposit_only' else 'card+deposit' end,
                                 'portion', 'general', 'server_confirmed', true, 'package_id', o.package_id, 'package_order', p_group, 'order_id', p_order));
    end if;
    update public.tickets
       set status = 'active', price = r.price,
           extra_data = coalesce(extra_data, '{}'::jsonb) - 'seatHold'
                        || jsonb_build_object('pkg', o.package_id,
                                              'pkg_info', jsonb_build_object('gid', p_group, 'title', v_title, 'i', v_i, 'n', v_n),
                                              'server_confirmed', true, 'confirmed_at', now(), 'agencyFee', r.agency_per)
                        || case when p_order is null then jsonb_build_object('paidBy', 'deposit', 'depositUsed', v_dep)
                                else jsonb_build_object('paidBy', case when v_dep > 0 then 'card+deposit' else 'card' end,
                                                        'depositUsed', v_dep, 'cardPaid', v_card)
                                     || case when v_card > 0 then jsonb_build_object('order_id', p_order) else '{}'::jsonb end end
     where purchase_id = r.purchase_id;
    v_rows := v_rows || jsonb_build_object('purchase_id', r.purchase_id, 'ticket_product_id', r.ticket_product_id, 'rest_id', r.rest_id,
                                           'rest_name', r.rest_name, 'date', r.vdate, 'time', r.vtime, 'price', r.price, 'agency_per', r.agency_per,
                                           'dep', v_dep, 'mem', v_m, 'gen', v_g, 'card', v_card);
  end loop;
  perform set_config('taam.pkg_confirm', '', true);
  update public.ticket_package_orders
     set status = 'paid', items = v_rows, total = v_total, deposit_used = coalesce(p_dep_want, 0), card_paid = coalesce(p_card, 0),
         order_id = p_order, paid_at = now(), updated_at = now()   -- 예치금만이면 null — 결제창에 남은 옛 카드 주문이 이 묶음을 「이미 낸」 것으로 잡지 못하게
   where id = p_group;
  return jsonb_build_object('ok', true, 'group_id', p_group, 'total', v_total, 'deposit_used', coalesce(p_dep_want, 0), 'card_paid', coalesce(p_card, 0),
                            'balance_after', v_after, 'rows', v_rows, 'title', v_title);
end $$;
