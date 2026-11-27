CREATE OR REPLACE FUNCTION public.taam_guard_ticket_hidden_round()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_dead text[] := array['cancelled', 'canceled', 'expired', 'refunded', 'failed'];
begin
  if lower(coalesce(new.status, '')) = any(v_dead) then return new; end if;
  -- 이 갱신이 새로 「숨김 회차의 살아 있는 좌석」을 만드는 경우만 — 회차를 옮기거나 · 죽은 행을 되살릴 때
  if tg_op = 'UPDATE' and new.ticket_product_id is not distinct from old.ticket_product_id
     and not (lower(coalesce(old.status, '')) = any(v_dead)) then return new; end if;
  -- 회원 구매 행(PAY*)은 누가 넣든 · 운영 좌석(초대·수동·결제 링크·정산)은 로그인 호출(슈퍼어드민 포함)만 막는다 — 서버(Edge·SQL Editor)는 그대로
  if coalesce(new.purchase_id, '') !~ '^PAY' and auth.uid() is null then return new; end if;
  if exists (select 1 from public.ticket_products tp where tp.id::text = new.ticket_product_id::text and lower(coalesce(tp.status, '')) = 'hidden') then
    raise exception 'TICKET_NOT_OPEN: 지금 판매하지 않는 일정입니다(숨김 — 패키지 연계 대기) — 📦 티켓 패키지에서 연계하거나 「연계 없이 공개」 뒤에'
      using errcode = '42501';
  end if;
  return new;
end $function$;
