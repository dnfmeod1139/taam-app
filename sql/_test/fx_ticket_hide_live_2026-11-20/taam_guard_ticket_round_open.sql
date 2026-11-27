CREATE OR REPLACE FUNCTION public.taam_guard_ticket_round_open()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_pay boolean;
begin
  if coalesce(new.ticket_product_id::text, '') = '' then return new; end if;
  if lower(coalesce(new.status, '')) in ('cancelled', 'canceled', 'expired') then return new; end if;
  -- UPDATE 는 회차를 옮기거나 죽은 행을 되살릴 때만 본다(그 밖의 갱신 — 출석·메모·취소 — 은 그대로)
  if TG_OP = 'UPDATE' and new.ticket_product_id::text is not distinct from old.ticket_product_id::text
     and lower(coalesce(old.status, '')) not in ('cancelled', 'canceled', 'expired') then return new; end if;
  -- 회원 결제 행(PAYH-·PAYC-)은 **누가 넣든** 막는다 — 서버(카드 확정 폴백 INSERT · auth.uid() null)로 숨은 회차를 사던 길(4차 리뷰)
  v_pay := coalesce(new.purchase_id, '') like 'PAY%';
  if not v_pay then
    if auth.uid() is null then return new; end if;   -- 서버의 운영 행(KSK- 정산 동기화 · LINK- 결제 확정)은 그대로
    if public.is_super_admin(auth.uid()) and not (coalesce(new.purchase_id, '') like 'MAN-%' or coalesce(new.purchase_id, '') like 'INVH-%') then return new; end if;
  end if;
  if exists (select 1 from public.ticket_products tp where tp.id::text = new.ticket_product_id::text and lower(coalesce(tp.status, '')) = 'pending') then
    raise exception 'TICKET_NOT_APPROVED: 승인 대기 회차에는 좌석을 넣을 수 없습니다' using errcode = '42501';
  end if;
  return new;
end $function$;
