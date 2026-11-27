CREATE OR REPLACE FUNCTION public._taam_pt_admin_owned(p_uid uuid, p_pid text, p_ed jsonb)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public._taam_pt_member_row(p_pid, p_ed)
     and exists (select 1 from public.profiles a where a.id = p_uid and coalesce(a.role, 'user') in ('admin', 'superadmin', 'super_admin'))
$function$;
