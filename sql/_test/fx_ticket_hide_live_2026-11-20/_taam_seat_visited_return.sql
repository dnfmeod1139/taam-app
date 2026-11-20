CREATE OR REPLACE FUNCTION public._taam_seat_visited_return(p_extra jsonb, p_resdate text, p_visit text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
declare m text[]; v_d date; v_at date;
begin
  if coalesce(p_extra -> 'deposit_return' ->> 'type', '') <> 'returned' then return false; end if;
  if coalesce(p_visit, '') = 'attended' then return true; end if;                                     -- 다녀온 기록이 먼저(2차 리뷰 — 방문 뒤 좌석 열기가 다녀온 초대를 취소하던 길)
  if coalesce(p_extra -> 'deposit_return' ->> 'seatOpened', '') = 'true' then return false; end if;   -- 🆕 2026-11-04 슈퍼어드민이 「좌석 열기(예약 취소)」를 골랐다
  m := regexp_match(coalesce(p_resdate, ''), '^(\d{4})[.\-/](\d{1,2})[.\-/](\d{1,2})');
  if m is null then return true; end if;
  begin v_d := make_date(m[1]::int, m[2]::int, m[3]::int); exception when others then return true; end;
  begin v_at := ((nullif(p_extra ->> 'super_admin_processed_at', ''))::timestamptz at time zone 'Asia/Seoul')::date;
  exception when others then v_at := null; end;
  return v_d <= coalesce(v_at, (now() at time zone 'Asia/Seoul')::date);
end $function$;
