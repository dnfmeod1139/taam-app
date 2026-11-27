CREATE OR REPLACE FUNCTION public.taam_ticket_audience_count(p_ticket_id text)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int := 0;
begin
  if not public.can_manage_ticket_access(p_ticket_id) then
    raise exception '이 티켓의 공개 대상을 볼 권한이 없습니다' using errcode = '42501';
  end if;

  select count(*) into v_n
    from public.profiles p
   where coalesce(p.role, 'member') not in ('super_admin', 'superadmin')
     and public.taam_ticket_visible(p_ticket_id, p.id);

  return coalesce(v_n, 0);
end;
$function$;
