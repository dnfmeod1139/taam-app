CREATE OR REPLACE FUNCTION public.is_super_admin(uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(
    (select role in ('super_admin', 'superadmin') from public.profiles where id = uid),
    false
  );
$function$;
