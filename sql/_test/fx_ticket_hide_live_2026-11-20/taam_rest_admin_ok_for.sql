CREATE OR REPLACE FUNCTION public.taam_rest_admin_ok_for(p_uid uuid, p_rest text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p_uid is not null and coalesce(p_rest, '') <> '' and exists (
    select 1 from public.admin_grants g
     where g.user_id = p_uid and g.status = 'approved'
       and (g.rest_id = p_rest or g.venue_id = p_rest))
$function$;
