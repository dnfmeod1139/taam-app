CREATE OR REPLACE FUNCTION public.taam_can_mark_visit(p_restaurant_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$select public._taam_uid_is_super() or public.taam_rest_admin_ok($1)$function$;
