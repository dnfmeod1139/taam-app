CREATE OR REPLACE FUNCTION public.taam_tp_visible(p_status text, p_rest text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(p_status, '') <> 'pending'
      or (auth.uid() is not null and (public.is_super_admin(auth.uid()) or public.taam_rest_admin_ok_for(auth.uid(), p_rest)))
$function$;
