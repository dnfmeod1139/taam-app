CREATE OR REPLACE FUNCTION public.taam_guard_ticket_tier()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_need text; v_mine text;
  tp public.ticket_products%rowtype;
  v_allowed boolean; v_sold int;
  v_pax int; v_should int;
begin
  if new.ticket_product_id is null or btrim(new.ticket_product_id::text) = '' then
    return new;
  end if;
  if coalesce(new.purchase_id, '') like 'MAN-%'  then return new; end if;
  if coalesce(new.purchase_id, '') like 'INV-%'  then return new; end if;
  if coalesce(new.purchase_id, '') like 'INVH-%' then return new; end if;
  -- 🆕 2026-09-29 어드민이 만든 좌석 — 정산 결제(KSK-)·링크 초대(LINK-). 회원 등급이 아니라 어드민의 결정이다.
  --   KSK- 는 Edge(service_role) 경로에서 auth.uid() 없이 들어오므로 아래 슈퍼어드민 면제로는 못 걸러진다.
  --   ⚠ 접두어만 보고 면제하면 회원이 자기 홀드에 'KSK-…' 라고 적어 등급 검사를 피한다 (리뷰 지적).
  --     그래서 **증명**이 있을 때만 면제한다: ① _taam_ksk_seat_sync 가 세운 트랜잭션 플래그, 또는
  --     ② extra_data.chargeId 가 가리키는 정산 청구가 실제로 있다 (회원은 kashikiri_charges 를 못 만든다).
  --     증명이 없으면 회원 구매와 똑같이 아래 검사를 받는다.
  if coalesce(new.purchase_id, '') like 'KSK-%' or coalesce(new.purchase_id, '') like 'LINK-%' then
    if coalesce(current_setting('taam.seat_engine_bypass', true), '') = '1'
       or exists (select 1 from public.kashikiri_charges c
                   where c.id::text = coalesce(new.extra_data->>'chargeId', '')
                     and ((new.purchase_id like 'LINK-%' and coalesce(c.link_invite, false))
                       or (new.purchase_id like 'KSK-%' and not coalesce(c.link_invite, false) and c.status = 'paid'))) then
      return new;
    end if;
  end if;
  if coalesce(new.status, '') in ('cancelled','canceled') then return new; end if;

  -- 슈퍼어드민만 면제. 운영·검수에서 모든 티켓을 열어봐야 한다.
  if public._taam_uid_is_super() then return new; end if;

  select * into tp from public.ticket_products where id::text = new.ticket_product_id::text;
  v_need := upper(coalesce(btrim(tp.min_tier), ''));
  v_mine := public.taam_user_tier(new.user_id);

  -- ── 게스트(A) ────────────────────────────────────────────
  if upper(coalesce(v_mine, '')) = 'A' then

    -- ① 🆕 「일반공개」로 지정한 회차 — 회원과 완전히 같다.
    --    금액도 상태도 손대지 않는다. 확정 대기로 돌리지 않는다.
    --    ⚠ 반드시 게스트석 분기보다 **먼저** 본다.
    if public.taam_tier_is_open(v_need) then
      return new;
    end if;

    -- ② 게스트 초대석 (입구는 닫혔지만 규칙은 살아 있다)
    if tp.id is null or not coalesce(tp.guest_open, false) then
      raise exception 'GUEST_BLOCKED: 이 자리는 멤버십 회원만 예약할 수 있습니다'
        using errcode = '42501';
    end if;
    if coalesce(btrim(tp.guest_open_reason), '') = '' then
      raise exception 'GUEST_BLOCKED: 게스트석 안내가 준비되지 않았습니다'
        using errcode = '42501';
    end if;
    select coalesce(r.guest_seat_allowed, false) into v_allowed
      from public.restaurants r where r.id::text = tp.rest_id::text;
    if not coalesce(v_allowed, false) then
      raise exception 'GUEST_BLOCKED: 이 매장은 게스트석을 열지 않습니다'
        using errcode = '42501';
    end if;
    select count(*) into v_sold
      from public.tickets t
      join public.profiles p on p.id = t.user_id
     where t.ticket_product_id::text = new.ticket_product_id::text
       and coalesce(t.status,'') not in ('cancelled','canceled')
       and upper(coalesce(p.membership_tier,'')) = 'A';
    if coalesce(v_sold,0) >= coalesce(tp.guest_seat_qty, 0) then
      raise exception 'GUEST_BLOCKED: 게스트석이 모두 나갔습니다 (%/%)',
        v_sold, coalesce(tp.guest_seat_qty,0) using errcode = '42501';
    end if;

    -- 금액은 서버가 정한다. 앱이 보낸 price 를 믿지 않는다.
    --   ⚠ guest_price 는 1인당. tickets.price 는 총액이다 — 그래서 곱한다.
    v_pax := greatest(1, coalesce(new.party_size, 1));
    v_should := coalesce(tp.guest_price, 0) * v_pax;
    if v_should > 0 then
      if coalesce(new.price, 0) <> v_should then
        new.extra_data := coalesce(new.extra_data, '{}'::jsonb)
          || jsonb_build_object(
               'guest_price_fixed', true,
               'guest_price_app',    coalesce(new.price, 0),
               'guest_price_server', v_should,
               'guest_price_per',    tp.guest_price);
      end if;
      new.price := v_should;
    end if;

    new.status := 'pending_confirm';
    return new;
  end if;

  -- ── 회원 (기존 규칙 그대로) ──────────────────────────────
  if v_need is null or public.taam_tier_rank(v_need) = 0 then
    return new;
  end if;

  -- ⚠ 「일반공개(min_tier=A)」는 하한이 아니라 개방이다. 게스트가 아닌
  --   사람에게는 그대로 열려 있어야 한다. 이 줄을 빼면 등급이 아예 없는
  --   옛 회원이 튕긴다 — 열어 놓고 못 사게 되는 정반대의 결과다.
  if public.taam_tier_is_open(v_need) then
    return new;
  end if;
  if public.taam_tier_rank(v_mine) >= public.taam_tier_rank(v_need) then
    return new;
  end if;

  raise exception
    'TIER_BLOCKED: 이 티켓은 % 등급 이상만 구매할 수 있습니다 (회원 등급 %)',
    v_need, coalesce(v_mine, '없음')
    using errcode = '42501';
end;
$function$;
