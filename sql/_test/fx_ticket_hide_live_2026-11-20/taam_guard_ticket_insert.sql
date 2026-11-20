CREATE OR REPLACE FUNCTION public.taam_guard_ticket_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare v_adm boolean := false; v_chk text;
begin
  -- TAAM_GUARD_TICKET_INSERT_V2 (2026-10-29): 매장 어드민 판정 = 승인 권한(taam_rest_admin_ok) · profiles.role 글자는 안 본다
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if public._taam_uid_is_super() then
    return new;
  end if;

  if new.user_id is distinct from auth.uid() then
    raise exception '남의 이름으로 예약을 넣을 수 없습니다' using errcode = '42501';
  end if;

  -- 이 행의 매장에 승인된 어드민인가 · 연결 회차가 있으면 그 회차가 **있고** 같은 매장이어야 한다(다른 매장 회차·숨은 회차에 좌석을 잡던 길)
  v_adm := public.taam_rest_admin_ok(new.restaurant_id::text);
  if v_adm and coalesce(new.ticket_product_id::text, '') <> '' then
    v_chk := public._taam_tp_seat_check(new.ticket_product_id::text, new.restaurant_id::text);
    if v_chk = 'bad' then
      raise exception 'TICKET_REST_MISMATCH: 연결 회차가 없거나 다른 매장의 회차입니다' using errcode = '42501';
    end if;
  end if;

  if new.status = 'hold' then
    -- 회원의 홀드는 PAYH- 뿐 · 승인된 매장 어드민은 자기 매장 회차의 초대 홀드(INVH-)도
    if coalesce(new.purchase_id, '') like 'PAYH-%' then return new; end if;
    if v_adm and coalesce(new.purchase_id, '') like 'INVH-%' then return new; end if;
    raise exception 'HOLD_PREFIX: 회원 좌석 홀드는 PAYH- 로만 만들 수 있습니다' using errcode = '42501';
  end if;

  if new.status = 'manual' and v_adm and coalesce(new.purchase_id, '') like 'MAN-%' then
    return new;                               -- 승인된 매장 어드민의 수동 연동 행(MAN-)
  end if;

  raise exception '예약은 서버가 확정합니다 — 직접 넣을 수 없는 상태: %', coalesce(new.status, '(없음)')
    using errcode = '42501';
end;
$function$;
