CREATE OR REPLACE FUNCTION public._taam_tp_seat_check(p_tp text, p_rest text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_rest text; v_st text;
begin
  if not (public._taam_uid_is_super() or public.taam_rest_admin_ok(p_rest)) then return null; end if;
  select tp.rest_id::text, lower(coalesce(tp.status, '')) into v_rest, v_st from public.ticket_products tp where tp.id::text = p_tp;
  if not found or v_rest is distinct from p_rest then return 'bad'; end if;
  return case when v_st = 'pending' then 'pending' else 'ok' end;
end $function$;
