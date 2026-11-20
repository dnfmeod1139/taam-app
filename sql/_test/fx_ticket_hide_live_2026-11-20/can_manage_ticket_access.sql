CREATE OR REPLACE FUNCTION public.can_manage_ticket_access(p_ticket_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.taam_can_manage_ticket_as(p_ticket_id, auth.uid())
$function$;
