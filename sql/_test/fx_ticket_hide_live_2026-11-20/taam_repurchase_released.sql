CREATE OR REPLACE FUNCTION public.taam_repurchase_released(p_ticket_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select tp.repurchase_open from public.ticket_products tp where tp.id::text = p_ticket_id), false)
$function$;
