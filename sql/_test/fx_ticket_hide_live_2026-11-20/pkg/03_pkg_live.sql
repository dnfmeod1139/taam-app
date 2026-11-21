-- 라이브 pg_get_functiondef 원문(2026-11-21 읽기 전용) — 패키지 홀드 등록 · 카드 확정 · 예치금 확정 · 도우미
--   md5(prosrc): taam_package_start 7d748fda… · taam_package_confirm_card 9d671028… · taam_package_confirm_deposit e939b5c2… ·
--   _taam_pkg_rows 8c886ab6… · _taam_pkg_server_ok 19a792bf… · _taam_pkg_round_closed 2cbedfde…
--   _taam_pkg_confirm(9724918c…) · taam_package_order_prepare(b2653a87…) 는 저장소 20261029_ticket_package.sql 에서 뽑고 md5 를 라이브와 대조한다(build.sh).
CREATE OR REPLACE FUNCTION public._taam_pkg_round_closed(p_tp text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select lower(coalesce(tp.status, '')) in ('pending', 'hidden', 'deleterequest', 'deleted')
                          or (lower(coalesce(tp.status, '')) = 'soldout' and coalesce((to_jsonb(tp)->>'auto_soldout')::boolean, true) = false)
                     from public.ticket_products tp where tp.id::text = p_tp), true)
$function$
;
CREATE OR REPLACE FUNCTION public._taam_pkg_rows(p_group text)
 RETURNS TABLE(purchase_id text, ticket_product_id text, rest_id text, rest_name text, vdate text, vtime text, party_size integer, status text, user_id uuid, price bigint, agency_per bigint, created_at timestamp with time zone, ord integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select t.purchase_id, t.ticket_product_id::text, coalesce(t.restaurant_id::text, tp.rest_id::text), coalesce(t.restaurant_name, tp.rest_name),
         coalesce(tp.date, t.reservation_date::text), coalesce(tp.time, t.visit_time), t.party_size, lower(coalesce(t.status, '')), t.user_id,
         public.taam_ticket_price_krw(t.ticket_product_id::text, greatest(coalesce(t.party_size, 1), 1)), coalesce(tp.agency_fee, 0)::bigint,
         t.created_at, u.i::int
    from public.ticket_package_orders o
    cross join lateral unnest(o.purchase_ids) with ordinality u(pid, i)
    join public.tickets t on t.purchase_id = u.pid
    left join public.ticket_products tp on tp.id::text = t.ticket_product_id::text
   where o.id = p_group
   order by u.i
$function$
;
CREATE OR REPLACE FUNCTION public._taam_pkg_server_ok()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is not null then return false; end if;
  return session_user = 'postgres'
      or coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb->>'role', '') = 'service_role';
exception when others then return false;
end $function$
;
CREATE OR REPLACE FUNCTION public.taam_package_confirm_card(p_order text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare po public.payment_orders%rowtype; v_gid text; v_st text;
begin
  if not public._taam_pkg_server_ok() then raise exception 'FORBIDDEN' using errcode = '42501'; end if;
  select * into po from public.payment_orders where order_id = p_order for update;
  if not found or po.purpose <> 'package_topup' then raise exception 'ORDER_NOT_FOUND' using errcode = 'P0002'; end if;
  if po.status <> 'paid' then raise exception 'ORDER_NOT_PAID' using errcode = 'P0002'; end if;
  v_gid := po.metadata->>'group_id';
  if not exists (select 1 from public.ticket_package_orders o where o.id = v_gid and o.order_id = p_order) then
    raise exception 'ORDER_SUPERSEDED: 이 결제는 지금 주문이 아닙니다' using errcode = 'P0002';
  end if;
  -- 이 결제로 이미 확정된 묶음(결제됨 · 그 뒤 취소됨)은 다시 불러도 「이미」 — 오류로 돌리면 Edge 가 카드를 전액 취소해 환불 규정을 비켜 간다(적대 리뷰)
  select status into v_st from public.ticket_package_orders where id = v_gid;
  if v_st in ('paid', 'cancelled') then
    return jsonb_build_object('ok', true, 'already', true, 'group_id', v_gid, 'status', v_st);
  end if;
  return public._taam_pkg_confirm(v_gid, po.user_id, (po.metadata->>'total')::bigint,
                                  (po.metadata->>'deposit_used')::bigint, p_order, coalesce(po.settle_krw, po.amount));
end $function$
;
CREATE OR REPLACE FUNCTION public.taam_package_confirm_deposit(p_group text, p_expect bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception '로그인이 필요합니다' using errcode = '42501'; end if;
  if p_expect is null or p_expect <= 0 then raise exception '결제 금액이 올바르지 않습니다' using errcode = '22023'; end if;
  return public._taam_pkg_confirm(p_group, auth.uid(), p_expect, p_expect, null, 0);
end $function$
;
CREATE OR REPLACE FUNCTION public.taam_package_start(p_package text, p_pax integer, p_holds text[], p_expect bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid(); v_rounds text[]; v_n int; v_h record; v_total bigint := 0; v_price bigint;
  v_pids text[] := '{}'; v_items jsonb := '[]'::jsonb; v_gid text; v_mem bigint; v_gen bigint; v_seen text[] := '{}';
begin
  if v_uid is null then raise exception '로그인이 필요합니다' using errcode = '42501'; end if;
  if p_pax is null or p_pax < 1 or p_pax > 20 then raise exception 'BAD_PAX' using errcode = '22023'; end if;
  perform 1 from public.ticket_packages where id = p_package and status = 'active';
  if not found then raise exception 'PACKAGE_NOT_ACTIVE: 판매가 끝난 패키지입니다' using errcode = 'P0002'; end if;
  select array_agg(ticket_product_id order by sort) into v_rounds from public.ticket_package_rounds where package_id = p_package;
  v_n := coalesce(array_length(v_rounds, 1), 0);
  if v_n < 2 then raise exception 'PACKAGE_NOT_ACTIVE: 판매가 끝난 패키지입니다' using errcode = 'P0002'; end if;
  if coalesce(array_length(p_holds, 1), 0) <> v_n then raise exception 'HOLDS_MISMATCH: 회차 수와 좌석 확보 수가 다릅니다' using errcode = '22023'; end if;
  if exists (select 1 from unnest(v_rounds) x where public._taam_pkg_round_closed(x)) then
    raise exception 'ROUND_CLOSED: 지금 판매하지 않는 일정이 있습니다' using errcode = '22023';
  end if;

  for v_h in select t.* from public.tickets t where t.purchase_id = any(p_holds) order by t.purchase_id for update loop
    if v_h.user_id is distinct from v_uid then raise exception '내 예약이 아닙니다' using errcode = '42501'; end if;
    if lower(coalesce(v_h.status, '')) <> 'hold' or coalesce(v_h.purchase_id, '') not like 'PAYH-%' then
      raise exception 'HOLD_GONE: 좌석 확보가 만료되었습니다 (상태: %)', coalesce(v_h.status, '') using errcode = 'P0002';
    end if;
    if coalesce(v_h.extra_data->>'pkg', '') <> p_package then raise exception 'HOLDS_MISMATCH: 패키지 좌석이 아닙니다' using errcode = '22023'; end if;
    if coalesce(v_h.party_size, 0) <> p_pax then raise exception 'HOLDS_MISMATCH: 인원이 다릅니다' using errcode = '22023'; end if;
    if not (v_h.ticket_product_id::text = any(v_rounds)) or v_h.ticket_product_id::text = any(v_seen) then
      raise exception 'HOLDS_MISMATCH: 회차가 맞지 않습니다' using errcode = '22023';
    end if;
    v_seen := v_seen || v_h.ticket_product_id::text;
  end loop;
  if coalesce(array_length(v_seen, 1), 0) <> v_n then raise exception 'HOLD_GONE: 좌석 확보를 찾지 못했습니다' using errcode = 'P0002'; end if;

  -- 회차 순서대로 줄을 만든다
  for v_h in select t.purchase_id, t.ticket_product_id::text as tpid, coalesce(t.restaurant_id::text, tp.rest_id::text) as rest_id,
                    coalesce(t.restaurant_name, tp.rest_name) as rest_name, tp.date, tp.time, coalesce(tp.agency_fee, 0) as ag, u.i
               from unnest(v_rounds) with ordinality u(rid, i)
               join public.tickets t on t.ticket_product_id::text = u.rid and t.purchase_id = any(p_holds)
               left join public.ticket_products tp on tp.id::text = u.rid
              order by u.i loop
    v_price := public.taam_ticket_price_krw(v_h.tpid, p_pax);
    if v_price is null or v_price <= 0 then raise exception 'PRICE_NOT_SET: % 의 가격이 없습니다', coalesce(v_h.rest_name, v_h.tpid) using errcode = '22023'; end if;
    v_total := v_total + v_price;
    v_pids := v_pids || v_h.purchase_id;
    v_items := v_items || jsonb_build_object('purchase_id', v_h.purchase_id, 'ticket_product_id', v_h.tpid, 'rest_id', v_h.rest_id,
                                             'rest_name', v_h.rest_name, 'date', v_h.date, 'time', v_h.time, 'price', v_price, 'agency_per', v_h.ag);
  end loop;
  if p_expect is not null and p_expect <> v_total then
    raise exception 'PRICE_CHANGED: 금액이 바뀌었습니다 (화면 %원 · 현재 %원)', p_expect, v_total using errcode = '22023';
  end if;

  -- 이 홀드를 쥔 옛 시도(같은 회원의 hold 묶음)는 버린다
  update public.ticket_package_orders set status = 'failed', fail_reason = 'superseded', updated_at = now()
   where user_id = v_uid and status = 'hold' and purchase_ids && v_pids;

  v_gid := 'PKO-' || to_char(now() at time zone 'Asia/Seoul', 'YYMMDDHH24MISS') || '-' || substr(md5(random()::text || clock_timestamp()::text), 1, 6);
  insert into public.ticket_package_orders(id, package_id, user_id, pax, status, purchase_ids, items, total)
  values (v_gid, p_package, v_uid, p_pax, 'hold', v_pids, v_items, v_total);
  select coalesce(membership_deposit_balance, 0), coalesce(general_deposit_balance, 0) into v_mem, v_gen from public.profiles where id = v_uid;
  return jsonb_build_object('ok', true, 'group_id', v_gid, 'total', v_total, 'balance', coalesce(v_mem, 0) + coalesce(v_gen, 0),
                            'shortfall', greatest(0, v_total - coalesce(v_mem, 0) - coalesce(v_gen, 0)), 'items', v_items);
end $function$
;
