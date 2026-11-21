-- 라이브 원문(2026-11-20 읽기 전용): taam_guard_repurchase (md5 7c0a12f2…) · taam_purchase_confirm_deposit (md5 ffaed7f0…)
CREATE OR REPLACE FUNCTION public.taam_guard_repurchase()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  -- REPURCHASE_V2_20261115
  v_member  boolean := current_user in ('authenticated', 'anon');
  v_days    int;
  v_prev    record;
  v_exempt  boolean := false;
  v_role    text;
  v_tp_date text; v_tp_time text; v_tp_rest text;
  v_new     date;
  v_rest    text;
begin
  -- 서버 경로(Edge service_role · 보안 정의자 함수 · SQL Editor): 회원 결제 행(PAY*)만 본다
  if not v_member then
    if coalesce(new.purchase_id, '') !~ '^PAY' then return new; end if;
    if coalesce(current_setting('taam.repurchase_bypass', true), '') = '1' then return new; end if;
  end if;

  if new.user_id is null then return new; end if;

  -- 운영 행(어드민이 만든 좌석·초대 홀드·초대 확정)
  if coalesce(new.purchase_id, '') like 'MAN-%'
     or coalesce(new.purchase_id, '') like 'INVH-%'
     or coalesce(new.purchase_id, '') like 'INV-%'
     or coalesce(new.extra_data ->> 'manualEntry', '') in ('true','1')
     or coalesce(new.extra_data ->> 'inviteHold',  '') in ('true','1') then
    return new;
  end if;

  if coalesce(new.status, '') in ('cancelled','canceled') then return new; end if;

  -- 회차 — 방문일·매장의 기준
  if new.ticket_product_id is not null then
    select tp.date, tp.time, tp.rest_id::text into v_tp_date, v_tp_time, v_tp_rest
      from public.ticket_products tp where tp.id::text = new.ticket_product_id::text;
  end if;

  -- 회원 결제 행의 방문일이 비어 있으면 회차 날짜·시각으로 채운다(카드 확정 폴백 — 그 뒤 구매의 기준이 되게)
  if coalesce(btrim(new.reservation_date), '') = '' and coalesce(new.purchase_id, '') ~ '^PAY'
     and public._taam_pu_visit_date(v_tp_date) is not null then
    new.reservation_date := to_char(public._taam_pu_visit_date(v_tp_date), 'YYYY.MM.DD');
    if coalesce(btrim(new.visit_time), '') = '' and coalesce(btrim(v_tp_time), '') <> '' then
      new.visit_time := v_tp_time;
    end if;
  end if;

  v_new  := coalesce(public._taam_pu_visit_date(v_tp_date), public._taam_pu_visit_date(new.reservation_date));
  v_rest := coalesce(nullif(v_tp_rest, ''), nullif(new.restaurant_id::text, ''));
  if v_new is null or v_rest is null then return new; end if;   -- 판정할 근거가 없으면 막지 않는다

  -- 면제 — 회원 세션은 그 세션, 서버 경로는 티켓 주인
  if v_member then
    if public._taam_uid_is_super() then return new; end if;
    if exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin') then return new; end if;
  else
    select p.role into v_role from public.profiles p where p.id = new.user_id;
    if coalesce(v_role, '') in ('superadmin', 'super_admin', 'admin') then return new; end if;
  end if;
  select coalesce(p.single_device_exempt, false) into v_exempt from public.profiles p where p.id = new.user_id;
  if coalesce(v_exempt, false) then return new; end if;

  -- 회차별 수동 해제(슈퍼어드민 「재구매 해제」)
  if new.ticket_product_id is not null and public.taam_repurchase_released(new.ticket_product_id::text) then
    return new;
  end if;

  select r.repurchase_day into v_days from public.restaurants r where r.id::text = v_rest;
  if coalesce(v_days, 0) = 0 then return new; end if;

  -- 같은 매장의 살아 있는 예약 — 회차가 있으면 회차의 지금 날짜·매장으로(판매 뒤 회차 날짜를 고쳐도 맞게)
  select k.purchase_id, d.vd
    into v_prev
    from public.tickets k
    left join public.ticket_products tp2 on tp2.id::text = k.ticket_product_id::text
    cross join lateral (select coalesce(public._taam_pu_visit_date(tp2.date), public._taam_pu_visit_date(k.reservation_date)) as vd) d
   where k.user_id = new.user_id
     and coalesce(nullif(tp2.rest_id::text, ''), k.restaurant_id::text) = v_rest
     and coalesce(k.status, '') not in ('cancelled','canceled')
     and coalesce(k.purchase_id, '') not like 'MAN-%'
     and coalesce(k.purchase_id, '') not like 'INVH-%'
     and coalesce(k.extra_data ->> 'manualEntry', '') not in ('true','1')
     and coalesce(k.extra_data ->> 'inviteHold',  '') not in ('true','1')
     and d.vd is not null
     and abs(d.vd - v_new) > 0
     and abs(d.vd - v_new) < v_days
   order by abs(d.vd - v_new)
   limit 1;

  if found then
    raise exception
      'REPURCHASE_BLOCKED: 이 매장은 % 일 재구매 제한이 있습니다 (기존 방문일 %)',
      v_days, to_char(v_prev.vd, 'YYYY.MM.DD')
      using errcode = '42501';
  end if;

  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.taam_purchase_confirm_deposit(p_purchase_id text, p_expect_amount bigint, p_buyer_name text DEFAULT NULL::text, p_buyer_phone text DEFAULT NULL::text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid    uuid := auth.uid();
  v_tk     record;
  v_srv    bigint;
  v_pay    bigint;
  v_mem    bigint;
  v_gen    bigint;
  v_from_m bigint := 0;
  v_from_g bigint := 0;
  v_after  bigint;
  v_rest   text;
begin
  if v_uid is null then
    raise exception '로그인이 필요합니다' using errcode = '42501';
  end if;
  if coalesce(p_expect_amount, -1) < 0 then
    raise exception '결제 금액이 올바르지 않습니다' using errcode = '22023';
  end if;

  -- ── 홀드를 잠그고 읽는다 ──────────────────────────────────────
  --   for update 가 핵심이다. 같은 홀드로 두 번 눌러도 하나만 통과한다.
  select * into v_tk
    from public.tickets
   where purchase_id = p_purchase_id
   for update;

  if not found then
    raise exception 'HOLD_NOT_FOUND: 좌석 확보 기록이 없습니다 (다시 시도해주세요)'
      using errcode = 'P0002';
  end if;

  if v_tk.user_id is distinct from v_uid then
    raise exception '내 예약이 아닙니다' using errcode = '42501';
  end if;

  -- 이미 확정된 것을 또 부르면 조용히 성공으로 돌려준다.
  --   네트워크가 끊겨 앱이 다시 부르는 일이 실제로 있다. 그때 두 번 차감하면 안 된다.
  if coalesce(v_tk.status,'') = 'active' then
    return json_build_object('ok', true, 'already', true,
                             'purchase_id', p_purchase_id, 'price', v_tk.price);
  end if;

  if coalesce(v_tk.status,'') <> 'hold' then
    raise exception 'HOLD_GONE: 좌석 확보가 만료되었습니다 (상태: %)', coalesce(v_tk.status,'없음')
      using errcode = 'P0002';
  end if;

  -- ── 금액을 서버가 다시 센다 ──────────────────────────────────
  v_srv := public.taam_ticket_price_krw(v_tk.ticket_product_id::text, v_tk.party_size);

  if v_srv is null then
    v_pay := p_expect_amount;
    raise notice '[confirm] 금액 검증 건너뜀 (서버 계산 불가) purchase=% pay=%',
      p_purchase_id, v_pay;
  elsif v_srv <> p_expect_amount then
    raise exception 'PRICE_CHANGED: 금액이 바뀌었습니다 (화면 %원 · 현재 %원)',
      p_expect_amount, v_srv
      using errcode = '22023';
  else
    v_pay := v_srv;
  end if;

  -- ── 잔액을 잠그고 확인한다 ───────────────────────────────────
  select coalesce(membership_deposit_balance,0), coalesce(general_deposit_balance,0)
    into v_mem, v_gen
    from public.profiles
   where id = v_uid
   for update;

  if not found then
    raise exception '회원 정보를 찾을 수 없습니다' using errcode = 'P0002';
  end if;

  if v_mem + v_gen < v_pay then
    raise exception 'INSUFFICIENT_DEPOSIT: 예치금이 부족합니다 (잔액 %원 · 필요 %원)',
      v_mem + v_gen, v_pay
      using errcode = '22023';
  end if;

  v_from_m := least(v_mem, v_pay);
  v_from_g := v_pay - v_from_m;
  v_after  := (v_mem - v_from_m) + (v_gen - v_from_g);

  update public.profiles
     set membership_deposit_balance = v_mem - v_from_m,
         general_deposit_balance    = v_gen - v_from_g
   where id = v_uid;

  v_rest := coalesce(v_tk.restaurant_name, '티켓');

  if v_from_m > 0 then
    insert into public.deposit_transactions
      (user_id, deposit_type, change_type, amount, balance_after, description, metadata)
    values (v_uid, 'membership', 'ticket_purchase', -v_from_m,
            (v_mem - v_from_m) + v_gen,
            v_rest || ' 티켓 ' || coalesce(v_tk.party_size,1) || '인 구매 (멤버십 예치금)',
            jsonb_build_object('purchase_id', p_purchase_id,
                               'ticket_id', v_tk.ticket_product_id,
                               'restaurant_id', v_tk.restaurant_id,
                               'restaurant_name', v_rest,
                               'party_size', v_tk.party_size,
                               'payment_method', 'deposit_only',
                               'portion', 'membership',
                               'server_confirmed', true));
  end if;

  if v_from_g > 0 then
    insert into public.deposit_transactions
      (user_id, deposit_type, change_type, amount, balance_after, description, metadata)
    values (v_uid, 'general', 'ticket_purchase', -v_from_g, v_after,
            v_rest || ' 티켓 ' || coalesce(v_tk.party_size,1) || '인 구매 (일반 예치금)',
            jsonb_build_object('purchase_id', p_purchase_id,
                               'ticket_id', v_tk.ticket_product_id,
                               'restaurant_id', v_tk.restaurant_id,
                               'restaurant_name', v_rest,
                               'party_size', v_tk.party_size,
                               'payment_method', 'deposit_only',
                               'portion', 'general',
                               'server_confirmed', true));
  end if;

  update public.tickets
     set status     = 'active',
         price      = v_pay,
         buyer_name = coalesce(nullif(p_buyer_name, ''), buyer_name),
         buyer_phone= coalesce(nullif(p_buyer_phone, ''), buyer_phone),
         extra_data = coalesce(extra_data, '{}'::jsonb)
                      || jsonb_build_object('paidBy', 'deposit',
                                            'server_confirmed', true,
                                            'confirmed_at', now())
   where purchase_id = p_purchase_id;

  return json_build_object(
    'ok', true,
    'purchase_id', p_purchase_id,
    'price', v_pay,
    'from_membership', v_from_m,
    'from_general', v_from_g,
    'balance_after', v_after,
    'price_verified', (v_srv is not null)
  );
end;
$function$
;
