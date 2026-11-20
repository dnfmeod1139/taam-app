CREATE OR REPLACE FUNCTION public.taam_guard_ticket_rest_pin()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tp jsonb; v_super boolean := false; k text;
begin
  if auth.uid() is null then return new; end if;                                   -- 서버 호출
  if coalesce(new.purchase_id, '') not like 'PAY%' then return new; end if;         -- 회원 구매 행만
  begin
    v_super := coalesce(public._taam_uid_is_super(), false);
  exception when others then
    raise warning 'taam_guard_ticket_rest_pin: % — 손대지 않는다', sqlerrm;        -- 판정을 못 하면 아무것도 안 한다(구매를 막지 않는다)
    return new;
  end;
  if v_super then return new; end if;

  -- ① 회차가 있어야 한다
  if coalesce(new.ticket_product_id::text, '') <> '' then
    select to_jsonb(tp) into v_tp from public.ticket_products tp where tp.id::text = new.ticket_product_id::text;
  end if;
  if v_tp is null then
    raise exception 'TICKET_NOT_FOUND: 판매 중인 회차가 아닙니다' using errcode = '42501';
  end if;

  -- ② 매장은 회차의 매장
  if coalesce(v_tp->>'rest_id', '') <> '' then new.restaurant_id := v_tp->>'rest_id'; end if;
  if coalesce(v_tp->>'rest_name', '') <> '' then new.restaurant_name := v_tp->>'rest_name'; end if;

  -- ③ 운영 행 표시는 회원 구매 행에 없다
  if new.extra_data is not null and jsonb_typeof(new.extra_data) = 'object' then
    foreach k in array array['manualEntry', 'inviteHold', 'kashikiri', 'linkInvite', 'memberUid'] loop
      new.extra_data := new.extra_data - k;
    end loop;
  end if;
  return new;
end;
$function$;
