CREATE OR REPLACE FUNCTION public.taam_visit_count(p_user uuid, p_restaurant text)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_n int;
begin
  -- 남의 방문 횟수를 아무나 못 본다.
  if not (
       p_user = auth.uid()
    or public.taam_can_mark_visit(p_restaurant)
  ) then
    raise exception '조회 권한이 없습니다' using errcode = '42501';
  end if;

  select
    -- 🆕 2026.09-01: 취소된 건은 세지 않는다.
    --   방문을 찍은 뒤에 취소·환불되면 status 만 바뀌고 visit_status 는 남는다.
    --   그대로 세면 오지 않은 사람이 단골이 된다.
    (select count(*) from public.tickets t
      where t.user_id = p_user
        and t.restaurant_id = p_restaurant
        and t.visit_status = 'attended'
        and coalesce(t.status, '') not in ('cancelled', 'canceled'))
  + (select count(*) from public.reservation_requests r
      where r.user_id = p_user
        and r.venue_id = p_restaurant
        and r.visit_status = 'attended'
        and coalesce(r.status, '') not in ('cancelled', 'canceled'))
  into v_n;

  return coalesce(v_n, 0);
end;
$function$;
