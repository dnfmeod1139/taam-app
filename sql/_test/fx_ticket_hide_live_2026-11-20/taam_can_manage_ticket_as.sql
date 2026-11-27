CREATE OR REPLACE FUNCTION public.taam_can_manage_ticket_as(p_ticket_id text, p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$select exists (select 1 from public.profiles p where p.id = $2 and p.role in ('super_admin', 'superadmin')) or exists (select 1 from public.ticket_products tp where tp.id::text = $1 and public.taam_rest_admin_ok_for($2, coalesce(tp.rest_id::text, tp.uploader_rest_id::text)))$function$;
