CREATE OR REPLACE FUNCTION public.taam_rest_admin_ok(p_rest text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.taam_rest_admin_ok_for(auth.uid(), p_rest)
$function$;
