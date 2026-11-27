CREATE OR REPLACE FUNCTION public.ticket_ids_with_allowlist()
 RETURNS SETOF text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select distinct ticket_id
  from public.ticket_access_lists
  where access_type = 'allow';
$function$;
